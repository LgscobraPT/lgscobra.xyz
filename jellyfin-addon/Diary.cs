using System.Collections.Concurrent;
using System.Text.RegularExpressions;
using MediaBrowser.Controller.Library;

namespace Lgscobra.People;

/// <summary>One film or episode as a person's history has it.</summary>
public sealed record WatchedTitle(
    Guid Id,
    bool IsEpisode,
    string Name,
    long RunTimeTicks,
    bool Finished,
    long PositionTicks,
    DateTime? At,
    int? Year,
    IReadOnlyList<string> Genres,
    Guid? SeriesId,
    string? SeriesName,
    int? Season,
    int? Number)
{
    public long WatchedTicks => Finished ? RunTimeTicks : PositionTicks;

    /// <summary>
    /// The same for two copies of one title, which are two items here with
    /// one watch state.
    /// </summary>
    public object CopyKey => IsEpisode
        ? SeriesName is null || Season is null || Number is null
            ? Id
            : (Diary.Fold(SeriesName), Season, Number, Diary.Fold(Name))
        : (Diary.Fold(Name), Year);
}

/// <summary>
/// Everything a person has watched. The rules are those of the app's year in
/// review (lib/media/year_review.dart), so that both say the same hours.
/// </summary>
public sealed partial class Diary
{
    private static readonly TimeSpan Together = TimeSpan.FromSeconds(10);
    private const int FewestTogether = 3;

    public Diary(IEnumerable<WatchedTitle> titles)
    {
        Titles = Tidy(titles);
        Keys = Titles.Where(t => t.Finished && !t.IsEpisode).GroupBy(t => t.CopyKey).ToDictionary(g => g.Key, g => g.First());
        SeriesKeys = Titles
            .Where(t => t.Finished && t.IsEpisode && t.SeriesId is not null && t.SeriesName is not null)
            .GroupBy(t => Fold(t.SeriesName!))
            .ToDictionary(g => g.Key, g => g.First().SeriesId!.Value);
    }

    /// <summary>The same without what was taken off the page.</summary>
    public Diary Without(IReadOnlyDictionary<Guid, DateTime> removed) =>
        removed.Count == 0 ? this : new Diary(Titles.Where(t => !IsRemoved(removed, t.Id, t.SeriesId, t.At)));

    /// <summary>Watching a title again, after it was taken off, puts it back.</summary>
    public static bool IsRemoved(IReadOnlyDictionary<Guid, DateTime> removed, Guid id, Guid? seriesId, DateTime? at)
    {
        bool Off(Guid key) => removed.TryGetValue(key, out var since) && !(at > since);
        return Off(id) || (seriesId is { } series && Off(series));
    }

    /// <summary>Latest first; those without a date at the end.</summary>
    public IReadOnlyList<WatchedTitle> Titles { get; }

    public IReadOnlyDictionary<object, WatchedTitle> Keys { get; }

    public IReadOnlyDictionary<string, Guid> SeriesKeys { get; }

    public static string Fold(string title) => NotLetters().Replace(title.ToLowerInvariant(), string.Empty);

    [GeneratedRegex(@"[^\p{L}\p{N}]+")]
    private static partial Regex NotLetters();

    private static List<WatchedTitle> Tidy(IEnumerable<WatchedTitle> titles)
    {
        var copies = new Dictionary<object, WatchedTitle>();
        foreach (var title in titles)
        {
            if (title.WatchedTicks <= 0 && !title.Finished)
            {
                continue;
            }

            if (!copies.TryGetValue(title.CopyKey, out var known) || IsBetter(title, known))
            {
                copies[title.CopyKey] = title;
            }
        }

        var dated = copies.Values.Where(t => t.At is not null).OrderBy(t => t.At).ToList();
        var tidy = new List<WatchedTitle>(copies.Count);
        // Titles marked as watched in one go carry the date of the marking.
        for (var start = 0; start < dated.Count;)
        {
            var end = start + 1;
            while (end < dated.Count && dated[end].At!.Value - dated[end - 1].At!.Value < Together)
            {
                end++;
            }

            var marked = end - start >= FewestTogether;
            for (var i = start; i < end; i++)
            {
                tidy.Add(marked ? dated[i] with { At = null } : dated[i]);
            }

            start = end;
        }

        tidy.Reverse();
        tidy = [.. tidy.Where(t => t.At is not null), .. tidy.Where(t => t.At is null)];
        tidy.AddRange(copies.Values.Where(t => t.At is null));
        return tidy;
    }

    private static bool IsBetter(WatchedTitle a, WatchedTitle b) =>
        a.Finished != b.Finished ? a.Finished : b.At is null ? a.At is not null : a.At is not null && a.At > b.At;
}

/// <summary>One of the titles a person was at last.</summary>
public sealed record LatestTitle(Guid Id, Guid? SeriesId, bool Finished, DateTime At);

/// <summary>
/// Diaries read a moment ago. Reading one goes through a whole history, and
/// people open the same profiles over and over.
/// </summary>
public sealed class DiaryCache : IDisposable
{
    /// <summary>The server says when an account's history changes.</summary>
    private static readonly TimeSpan AccountFor = TimeSpan.FromMinutes(30);

    /// <summary>It does not for extra profiles, whose history is the app's.</summary>
    private static readonly TimeSpan ExtraFor = TimeSpan.FromMinutes(1);

    private readonly ConcurrentDictionary<string, (Lazy<Diary> Diary, DateTime Until)> _diaries = new();
    private readonly ConcurrentDictionary<string, (IReadOnlyList<LatestTitle> Latest, DateTime Until)> _latest = new();
    private readonly IUserDataManager _userData;
    private readonly Glances _glances;

    public DiaryCache(IUserDataManager userData, Glances glances)
    {
        _userData = userData;
        _glances = glances;
        _userData.UserDataSaved += OnSaved;
        _glances.Changed += Forget;
    }

    public void Dispose()
    {
        _userData.UserDataSaved -= OnSaved;
        _glances.Changed -= Forget;
    }

    private void Forget(PersonKey key)
    {
        _latest.TryRemove(key.ToString(), out _);
        _diaries.TryRemove(key.ToString(), out _);
    }

    public Diary Get(PersonKey key, Func<Diary> read)
    {
        var id = key.ToString();
        var now = DateTime.UtcNow;
        if (_diaries.TryGetValue(id, out var known) && known.Until > now)
        {
            return known.Diary.Value;
        }

        // Several people asking at once wait for one reading.
        var fresh = new Lazy<Diary>(read);
        _diaries[id] = (fresh, now + (key.IsAccount ? AccountFor : ExtraFor));
        try
        {
            return fresh.Value;
        }
        catch
        {
            _diaries.TryRemove(id, out _);
            throw;
        }
    }

    public IReadOnlyList<LatestTitle> Latest(PersonKey key, Func<IReadOnlyList<LatestTitle>> read)
    {
        var id = key.ToString();
        var now = DateTime.UtcNow;
        if (_latest.TryGetValue(id, out var known) && known.Until > now)
        {
            return known.Latest;
        }

        var latest = read();
        _latest[id] = (latest, now + (key.IsAccount ? AccountFor : ExtraFor));
        return latest;
    }

    private void OnSaved(object? sender, UserDataSaveEventArgs e)
    {
        var id = new PersonKey(e.UserId, PersonKey.Main).ToString();
        _latest.TryRemove(id, out _);
        // Progress is saved every few seconds; hours only change when it ends.
        if (e.SaveReason != MediaBrowser.Model.Entities.UserDataSaveReason.PlaybackProgress)
        {
            _diaries.TryRemove(id, out _);
        }
    }
}

/// <summary>A person: an account, or an extra profile the app keeps on one.</summary>
public readonly record struct PersonKey(Guid User, string Profile)
{
    public const string Main = "main";
    private const string ExtraPrefix = "viewer-";

    public bool IsAccount => Profile == Main;

    public static bool IsProfile(string? profile) =>
        profile == Main || (profile is { Length: < 80 } && profile.StartsWith(ExtraPrefix, StringComparison.Ordinal));

    public static PersonKey? Parse(string id)
    {
        var dot = id.IndexOf('.', StringComparison.Ordinal);
        if (!Guid.TryParse(dot < 0 ? id : id[..dot], out var user))
        {
            return null;
        }

        var profile = dot < 0 ? Main : id[(dot + 1)..];
        return IsProfile(profile) ? new PersonKey(user, profile) : null;
    }

    public override string ToString() => IsAccount ? User.ToString("N") : $"{User:N}.{Profile}";
}
