using System.Globalization;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using Jellyfin.Data;
using Jellyfin.Data.Enums;
using Jellyfin.Database.Implementations.Entities;
using Jellyfin.Database.Implementations.Enums;
using MediaBrowser.Common.Extensions;
using MediaBrowser.Controller;
using MediaBrowser.Controller.Dto;
using MediaBrowser.Controller.Entities;
using MediaBrowser.Controller.Entities.TV;
using MediaBrowser.Controller.Library;
using MediaBrowser.Controller.Session;

namespace Lgscobra.People;

/// <summary>Puts people and their profiles together from what the server knows.</summary>
public sealed class PeopleReader(
    IUserManager users,
    ISessionManager sessions,
    ILibraryManager library,
    IUserDataManager userData,
    IDisplayPreferencesManager preferences,
    Presence presence,
    DiaryCache diaries)
{
    /// <summary>The app's own rows among an account's preferences.</summary>
    private const string Client = "lgscobra.xyz";
    private const string PhotoPrefix = "data:image/png;base64,";

    private const int MostSeries = 12;
    private const int MostRecent = 24;
    private const int MostFavorites = 24;
    private const int MostShared = 24;
    private const int MostGenres = 5;
    private const int ItemsAtOnce = 500;

    private static readonly TimeSpan OnlineFor = TimeSpan.FromMinutes(3);
    private static readonly BaseItemKind[] Watchable = [BaseItemKind.Movie, BaseItemKind.Episode];

    public IReadOnlyList<Person> List(PersonKey viewer) =>
        [.. users.GetUsers()
            .Where(user => !user.HasPermission(PermissionKind.IsDisabled))
            .SelectMany(user => On(user).Select(entry => Describe(user, entry, viewer)))];

    /// <summary>Null when there is no such person.</summary>
    public ProfileAnswer? Read(PersonKey key, PersonKey viewer)
    {
        if (Find(key) is not var (user, entry))
        {
            return null;
        }

        var person = Describe(user, entry, viewer);
        if (person.Private && !person.Me)
        {
            return new ProfileAnswer(person, null, null, null, null, null, null, null, null, null);
        }

        var diary = DiaryOf(user, key);
        var now = DateTime.UtcNow;
        var titles = diary.Titles;
        return new ProfileAnswer(
            person,
            new Totals(
                titles.Sum(t => t.WatchedTicks),
                titles.Where(t => t.At > now.AddDays(-7)).Sum(t => t.WatchedTicks),
                titles.Count(t => t.Finished && !t.IsEpisode),
                titles.Count(t => t.Finished && t.IsEpisode),
                diary.SeriesKeys.Count),
            Months(titles, now),
            Series(user, titles),
            Recent(titles),
            key.IsAccount ? Favorites(user) : [],
            Genres(titles),
            person.Me ? null : SharedWith(diary, viewer),
            titles.Where(t => t.At is not null).Select(t => t.At).LastOrDefault(),
            Badges(Row(user.Id, $"badges-{key.Profile}").GetValueOrDefault("badges"), person.Me ? null : viewer));
    }

    /// <summary>
    /// The badges as the app keeps them, id to [when, title]. A title goes to
    /// <paramref name="viewer"/> only if their account has it too.
    /// </summary>
    private string? Badges(string? text, PersonKey? viewer)
    {
        if (string.IsNullOrEmpty(text) || viewer is not { } asker || users.GetUserById(asker.User) is not { } user)
        {
            return text;
        }

        try
        {
            if (JsonNode.Parse(text) is not JsonObject badges)
            {
                return null;
            }

            foreach (var (_, badge) in badges)
            {
                if (badge is JsonArray { Count: > 1 } parts && !HasTitled(user, parts[1]?.ToString()))
                {
                    while (parts.Count > 1)
                    {
                        parts.RemoveAt(1);
                    }
                }
            }

            return badges.ToJsonString();
        }
        catch (JsonException)
        {
            return null;
        }
    }

    private bool HasTitled(User user, string? title) =>
        !string.IsNullOrWhiteSpace(title) && library.GetItemIds(new InternalItemsQuery(user)
        {
            Name = title,
            IncludeItemTypes = [BaseItemKind.Movie, BaseItemKind.Series, BaseItemKind.Episode],
            Recursive = true,
            Limit = 1,
        }).Count > 0;

    public byte[]? Photo(PersonKey key) =>
        Find(key) is var (_, entry) && entry.Avatar is { } avatar && avatar.StartsWith(PhotoPrefix, StringComparison.Ordinal)
            ? DecodePhoto(avatar)
            : null;

    /// <summary>The profile a request speaks for: one of the account's own.</summary>
    public PersonKey Speaker(User user, string? profile) =>
        profile is not null && On(user).Any(entry => entry.Profile == profile)
            ? new PersonKey(user.Id, profile)
            : new PersonKey(user.Id, PersonKey.Main);

    private static byte[]? DecodePhoto(string avatar)
    {
        try
        {
            return Convert.FromBase64String(avatar[PhotoPrefix.Length..]);
        }
        catch (FormatException)
        {
            return null;
        }
    }

    private (User User, Entry Entry)? Find(PersonKey key)
    {
        var user = users.GetUserById(key.User);
        if (user is null || user.HasPermission(PermissionKind.IsDisabled))
        {
            return null;
        }

        var entry = On(user).FirstOrDefault(e => e.Profile == key.Profile);
        return entry is null ? null : (user, entry);
    }

    /// <summary>The people on an account: itself, then the extra profiles.</summary>
    private List<Entry> On(User user)
    {
        var main = new Entry(PersonKey.Main, user.Username, null);
        var extras = new List<Entry>();
        if (Row(user.Id, "viewer-profiles").GetValueOrDefault("profiles") is { Length: > 0 } text)
        {
            try
            {
                using var json = JsonDocument.Parse(text);
                foreach (var profile in json.RootElement.EnumerateObject())
                {
                    if (!PersonKey.IsProfile(profile.Name) || Flag(profile.Value, "deleted"))
                    {
                        continue;
                    }

                    var name = Text(profile.Value, "name");
                    var avatar = Text(profile.Value, "avatar");
                    if (profile.Name == PersonKey.Main)
                    {
                        main = new Entry(PersonKey.Main, string.IsNullOrWhiteSpace(name) ? user.Username : name, avatar);
                    }
                    else if (!string.IsNullOrWhiteSpace(name))
                    {
                        extras.Add(new Entry(profile.Name, name, avatar));
                    }
                }
            }
            catch (Exception e) when (e is JsonException or InvalidOperationException)
            {
                // The app writes this; without it there is still the account.
            }
        }

        return [main, .. extras.OrderBy(e => e.Name, StringComparer.OrdinalIgnoreCase)];
    }

    private Person Describe(User user, Entry entry, PersonKey viewer)
    {
        var key = new PersonKey(user.Id, entry.Profile);
        var me = key == viewer;
        var isPrivate = Row(user.Id, $"privacy-{entry.Profile}").GetValueOrDefault("public") == "false";
        var photo = entry.Avatar?.StartsWith(PhotoPrefix, StringComparison.Ordinal) ?? false;
        var person = new Person(
            key.ToString(),
            entry.Name,
            key.IsAccount ? null : user.Username,
            photo ? null : entry.Avatar,
            photo ? Convert.ToHexString(SHA256.HashData(Encoding.ASCII.GetBytes(entry.Avatar!)), 0, 8) : null,
            key.IsAccount && user.ProfileImage is { } image
                ? image.LastModified.Ticks.ToString("x", CultureInfo.InvariantCulture)
                : null,
            isPrivate,
            me,
            false,
            null,
            null,
            null);
        if (isPrivate && !me)
        {
            return person;
        }

        var (online, now, seen) = Doing(user, entry.Profile);
        var latest = Latest(user, key);
        // An account's own date says nothing about who used it.
        if (key.IsAccount && !HasExtras(user))
        {
            seen = Later(seen, user.LastActivityDate);
        }

        return person with { Online = online, Now = now, Latest = latest, LastSeen = Later(seen, latest?.At) };
    }

    private bool HasExtras(User user) => On(user).Count > 1;

    private static DateTime? Later(DateTime? a, DateTime? b) => a is null ? b : b is null || a > b ? a : b;

    private (bool Online, NowWatching? Now, DateTime? Seen) Doing(User user, string profile)
    {
        var online = false;
        NowWatching? now = null;
        DateTime? seen = null;
        foreach (var session in sessions.Sessions.Where(s => s.UserId == user.Id).OrderByDescending(s => s.LastActivityDate))
        {
            var note = presence.Of(user.Id, session.DeviceId);
            if ((note?.Profile ?? PersonKey.Main) != profile)
            {
                continue;
            }

            seen = Later(seen, session.LastActivityDate);
            var playing = Playing(session, note);
            // A paused title gives way to one that plays on another device.
            if (playing is not null && (now is null || (now.Paused && !playing.Paused)))
            {
                now = playing;
            }

            online |= playing is not null
                || DateTime.UtcNow - session.LastActivityDate < OnlineFor
                || (session.SessionControllers.Count > 0 && session.IsActive);
        }

        return (online, now, seen);
    }

    private NowWatching? Playing(SessionInfo session, Presence.Note? note)
    {
        if (note is { IsPlaying: true })
        {
            var item = library.GetItemById(note.ItemId!.Value);
            return item is null
                ? null
                : new NowWatching(
                    Id(item.Id), item.GetBaseItemKind().ToString(), note.PositionTicks, item.RunTimeTicks ?? 0, note.Paused);
        }

        return session.NowPlayingItem is { } playing
            ? new NowWatching(
                Id(playing.Id),
                playing.Type.ToString(),
                session.PlayState?.PositionTicks ?? 0,
                playing.RunTimeTicks ?? 0,
                session.PlayState?.IsPaused ?? false)
            : null;
    }

    private LastWatched? Latest(User user, PersonKey key) => diaries.Latest(key, () =>
    {
        if (!key.IsAccount)
        {
            return History(key)
                .Where(e => e.Played || e.PositionMs > 0)
                .OrderByDescending(e => e.At)
                .Select(e => new LastWatched(Id(e.ItemId), e.Played && e.PositionMs == 0, e.At))
                .FirstOrDefault();
        }

        var item = library.GetItemList(Query(user, query =>
        {
            query.OrderBy = [(ItemSortBy.DatePlayed, SortOrder.Descending)];
            query.Limit = 1;
        })).FirstOrDefault();
        return item is not null && userData.GetUserData(user, item) is { LastPlayedDate: { } at } data
            && (data.Played || data.PlaybackPositionTicks > 0)
            ? new LastWatched(Id(item.Id), data.Played && data.PlaybackPositionTicks == 0, Utc(at))
            : null;
    });

    private Diary DiaryOf(User user, PersonKey key) =>
        diaries.Get(key, () => new Diary(key.IsAccount ? AccountTitles(user) : ExtraTitles(key)));

    private IEnumerable<WatchedTitle> AccountTitles(User user)
    {
        var genres = new Dictionary<Guid, IReadOnlyList<string>>();
        var played = library.GetItemList(Query(user, query => query.IsPlayed = true));
        var started = library.GetItemList(Query(user, query => query.IsResumable = true));
        foreach (var item in played.Concat(started).DistinctBy(item => item.Id))
        {
            if (userData.GetUserData(user, item) is { } data)
            {
                yield return Title(item, genres, data.Played, data.PlaybackPositionTicks, data.LastPlayedDate);
            }
        }
    }

    private IEnumerable<WatchedTitle> ExtraTitles(PersonKey key)
    {
        var genres = new Dictionary<Guid, IReadOnlyList<string>>();
        var entries = History(key).Where(e => e.Played || e.PositionMs > 0).ToDictionary(e => e.ItemId);
        foreach (var ids in entries.Keys.Chunk(ItemsAtOnce))
        {
            foreach (var item in library.GetItemList(Query(null, query => query.ItemIds = ids)))
            {
                var entry = entries[item.Id];
                yield return Title(item, genres, entry.Played, TimeSpan.FromMilliseconds(entry.PositionMs).Ticks, entry.At);
            }
        }
    }

    private WatchedTitle Title(
        BaseItem item,
        Dictionary<Guid, IReadOnlyList<string>> genres,
        bool finished,
        long position,
        DateTime? at)
    {
        var episode = item as Episode;
        Guid? seriesId = episode is null || episode.SeriesId == Guid.Empty ? null : episode.SeriesId;
        IReadOnlyList<string> own = item.Genres;
        // Episodes rarely name a genre of their own.
        if (own.Count == 0 && seriesId is { } id && !genres.TryGetValue(id, out own!))
        {
            genres[id] = own = library.GetItemById(id)?.Genres ?? [];
        }

        return new WatchedTitle(
            item.Id,
            episode is not null,
            item.Name ?? string.Empty,
            item.RunTimeTicks ?? 0,
            finished,
            position,
            at is { } date ? Utc(date) : null,
            item.ProductionYear,
            own,
            seriesId,
            episode?.SeriesName,
            item.ParentIndexNumber,
            item.IndexNumber);
    }

    private static List<MonthTotal> Months(IReadOnlyList<WatchedTitle> titles, DateTime now)
    {
        var totals = titles
            .Where(t => t.At is not null)
            .GroupBy(t => t.At!.Value.ToLocalTime() is var at ? (at.Year, at.Month) : default)
            .ToDictionary(g => g.Key, g => g.Sum(t => t.WatchedTicks));
        var first = new DateTime(now.ToLocalTime().Year, now.ToLocalTime().Month, 1).AddMonths(-11);
        return
        [
            .. Enumerable.Range(0, 12)
                .Select(first.AddMonths)
                .Select(m => new MonthTotal(m.Year, m.Month, totals.GetValueOrDefault((m.Year, m.Month)))),
        ];
    }

    /// <summary>The series they were at last, and how far into each they are.</summary>
    private List<SeriesPlace> Series(User user, IReadOnlyList<WatchedTitle> titles) =>
    [
        .. titles
            .Where(t => t.IsEpisode && t.SeriesId is not null)
            .GroupBy(t => t.SeriesId!.Value)
            .OrderByDescending(g => g.First().At ?? DateTime.MinValue)
            .Take(MostSeries)
            .Select(g =>
            {
                // Without dates, the furthest episode is where they are.
                var at = g.First().At is not null
                    ? g.First()
                    : g.OrderByDescending(t => (t.Season, t.Number)).First();
                var all = library.GetItemIds(new InternalItemsQuery(user)
                {
                    AncestorIds = [g.Key],
                    IncludeItemTypes = [BaseItemKind.Episode],
                    ParentIndexNumberNotEquals = 0,
                    IsVirtualItem = false,
                    Recursive = true,
                }).Count;
                var seen = g.Count(t => t.Finished && t.Season != 0);
                return new SeriesPlace(
                    Id(g.Key),
                    Id(at.Id),
                    at.Season,
                    at.Number,
                    at.Finished && at.PositionTicks == 0,
                    at.RunTimeTicks > 0 && at.PositionTicks > 0
                        ? Math.Clamp((double)at.PositionTicks / at.RunTimeTicks, 0, 1)
                        : at.Finished ? 1 : 0,
                    Math.Min(seen, all),
                    all,
                    at.At);
            }),
    ];

    /// <summary>Films and series by when they were last watched, each once.</summary>
    private static List<LastWatched> Recent(IReadOnlyList<WatchedTitle> titles) =>
    [
        .. titles
            .Where(t => t.At is not null)
            .DistinctBy(t => t.SeriesId ?? t.Id)
            .Take(MostRecent)
            .Select(t => new LastWatched(Id(t.Id), t.Finished && t.PositionTicks == 0, t.At!.Value)),
    ];

    private List<string> Favorites(User user) =>
    [
        .. library.GetItemList(Query(user, query =>
        {
            query.IncludeItemTypes = [BaseItemKind.Movie, BaseItemKind.Series];
            query.IsFavorite = true;
            query.OrderBy = [(ItemSortBy.CommunityRating, SortOrder.Descending)];
            query.Limit = MostFavorites;
        })).Select(item => Id(item.Id)),
    ];

    private static List<GenreTotal> Genres(IReadOnlyList<WatchedTitle> titles) =>
    [
        .. titles
            .SelectMany(t => t.Genres.Distinct().Select(genre => (genre, t.WatchedTicks)))
            .GroupBy(pair => pair.genre)
            .Select(g => new GenreTotal(g.Key, g.Sum(pair => pair.WatchedTicks)))
            .Where(g => g.WatchedTicks > 0)
            .OrderByDescending(g => g.WatchedTicks)
            .Take(MostGenres),
    ];

    private Shared? SharedWith(Diary theirs, PersonKey viewer)
    {
        if (users.GetUserById(viewer.User) is not { } user)
        {
            return null;
        }

        var mine = DiaryOf(user, viewer);
        var films = theirs.Keys.Where(pair => mine.Keys.ContainsKey(pair.Key)).Select(pair => pair.Value).ToList();
        var series = theirs.SeriesKeys.Where(pair => mine.SeriesKeys.ContainsKey(pair.Key)).Select(pair => pair.Value).ToList();
        return new Shared(
            films.Count,
            series.Count,
            [.. series.Concat(films.Select(film => film.Id)).Take(MostShared).Select(Id)]);
    }

    private static InternalItemsQuery Query(User? user, Action<InternalItemsQuery> narrow)
    {
        var query = user is null ? new InternalItemsQuery() : new InternalItemsQuery(user);
        query.IncludeItemTypes = Watchable;
        query.Recursive = true;
        query.EnableTotalRecordCount = false;
        query.DtoOptions = new DtoOptions(false) { EnableImages = false, EnableUserData = true };
        narrow(query);
        return query;
    }

    private Dictionary<string, string?> Row(Guid user, string id) =>
        preferences.ListCustomItemDisplayPreferences(user, id.GetMD5(), Client);

    /// <summary>An extra profile's history: item id to position in ms, played, date.</summary>
    private List<HistoryEntry> History(PersonKey key)
    {
        var entries = new List<HistoryEntry>();
        if (Row(key.User, $"history-{key.Profile}").GetValueOrDefault("history") is not { Length: > 0 } text)
        {
            return entries;
        }

        try
        {
            using var json = JsonDocument.Parse(text);
            foreach (var entry in json.RootElement.EnumerateObject())
            {
                if (Guid.TryParse(entry.Name, out var id)
                    && entry.Value is { ValueKind: JsonValueKind.Array } value
                    && value.GetArrayLength() >= 3
                    && value[0].TryGetInt64(out var position)
                    && value[2].TryGetInt64(out var at))
                {
                    entries.Add(new HistoryEntry(
                        id,
                        position,
                        value[1].ValueKind == JsonValueKind.True || (value[1].TryGetInt32(out var played) && played == 1),
                        DateTimeOffset.FromUnixTimeMilliseconds(at).UtcDateTime));
                }
            }
        }
        catch (Exception e) when (e is JsonException or InvalidOperationException or ArgumentOutOfRangeException)
        {
            // Unreadable, so there is nothing to show.
        }

        return entries;
    }

    private static string Id(Guid id) => id.ToString("N");

    private static DateTime Utc(DateTime date) =>
        date.Kind == DateTimeKind.Unspecified ? DateTime.SpecifyKind(date, DateTimeKind.Utc) : date.ToUniversalTime();

    private static string? Text(JsonElement json, string name) =>
        json.ValueKind == JsonValueKind.Object && json.TryGetProperty(name, out var value) && value.ValueKind == JsonValueKind.String
            ? value.GetString()
            : null;

    private static bool Flag(JsonElement json, string name) =>
        json.ValueKind == JsonValueKind.Object && json.TryGetProperty(name, out var value) && value.ValueKind == JsonValueKind.True;

    private sealed record Entry(string Profile, string Name, string? Avatar);

    private readonly record struct HistoryEntry(Guid ItemId, long PositionMs, bool Played, DateTime At);
}
