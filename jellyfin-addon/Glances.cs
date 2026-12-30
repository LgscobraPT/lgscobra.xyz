using System.Text.Json;
using Jellyfin.Data.Enums;
using MediaBrowser.Common.Configuration;
using MediaBrowser.Controller.Dto;
using MediaBrowser.Controller.Entities;
using MediaBrowser.Controller.Library;
using MediaBrowser.Controller.Session;
using MediaBrowser.Model.Entities;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;

namespace Lgscobra.People;

/// <summary>Where a title stands in someone's history.</summary>
public sealed record Standing(bool Finished, long PositionTicks, DateTime? At)
{
    public static readonly Standing Never = new(false, 0, null);
}

/// <summary>
/// Titles that were opened and hardly watched. The server moves a title's date
/// to now as soon as it starts, and takes "watched" away from it, so a film
/// opened by mistake would lead a person's page or drop out of it. This listens
/// to what plays, and keeps how such a title stood before until it is watched
/// for real. Neither the history nor anything else on the server is changed.
/// </summary>
public sealed class Glances : IHostedService
{
    /// <summary>What counts as watching: this long, or this share of something short.</summary>
    private static readonly long LongEnough = TimeSpan.FromMinutes(5).Ticks;
    private const double ShareEnough = 0.1;

    /// <summary>Near the end, this much of what was left.</summary>
    private const double RestEnough = 0.5;

    /// <summary>Faster than anyone plays: the person went elsewhere in the title.</summary>
    private const double FastestSpeed = 3.2;

    /// <summary>The clocks of the server's parts, and reports on their way.</summary>
    private static readonly TimeSpan Slack = TimeSpan.FromMinutes(2);

    /// <summary>A device this quiet has gone without saying so.</summary>
    private static readonly TimeSpan QuietFor = TimeSpan.FromMinutes(10);

    private const int MostPerPerson = 200;

    private readonly ILibraryManager _library;
    private readonly IUserDataManager _userData;
    private readonly ISessionManager _sessions;
    private readonly IUserManager _users;
    private readonly ILogger<Glances> _logger;
    private readonly string _file;
    private readonly Lock _gate = new();
    private readonly Dictionary<string, Dictionary<Guid, Glance>> _glances = [];
    private readonly Dictionary<(string Device, string Person), Sitting> _sittings = [];

    /// <summary>How each account's titles stood before they were opened.</summary>
    private readonly Dictionary<Guid, Dictionary<Guid, Standing>?> _known = [];

    public Glances(
        ILibraryManager library,
        IUserDataManager userData,
        ISessionManager sessions,
        IUserManager users,
        IApplicationPaths paths,
        ILogger<Glances> logger)
    {
        _library = library;
        _userData = userData;
        _sessions = sessions;
        _users = users;
        _logger = logger;
        _file = Path.Combine(paths.PluginConfigurationsPath, "Lgscobra.People.opened.json");
        Load();
    }

    /// <summary>What counts for a person has changed.</summary>
    public event Action<PersonKey>? Changed;

    public Task StartAsync(CancellationToken cancellationToken)
    {
        _sessions.SessionStarted += OnSession;
        _sessions.SessionActivity += OnSession;
        _sessions.PlaybackStart += OnPlaying;
        _sessions.PlaybackProgress += OnPlaying;
        _sessions.PlaybackStopped += OnStopped;
        _userData.UserDataSaved += OnSaved;
        return Task.CompletedTask;
    }

    public Task StopAsync(CancellationToken cancellationToken)
    {
        _sessions.SessionStarted -= OnSession;
        _sessions.SessionActivity -= OnSession;
        _sessions.PlaybackStart -= OnPlaying;
        _sessions.PlaybackProgress -= OnPlaying;
        _sessions.PlaybackStopped -= OnStopped;
        _userData.UserDataSaved -= OnSaved;
        lock (_gate)
        {
            Save();
        }

        return Task.CompletedTask;
    }

    /// <summary>How long is watching, for a title entered at <paramref name="from"/>.</summary>
    public static long Enough(long runTime, long from = 0) => runTime <= 0
        ? LongEnough
        : Math.Min(LongEnough, (long)Math.Min(runTime * ShareEnough, Math.Max(0, runTime - from) * RestEnough));

    /// <summary>
    /// How a title really stands for a person, given what the history says.
    /// Null when they never watched any of it to speak of.
    /// </summary>
    public Standing? Judge(PersonKey person, Guid item, long runTime, Standing said)
    {
        lock (_gate)
        {
            if (_glances.GetValueOrDefault(person.ToString())?.GetValueOrDefault(item) is { } glance && glance.Covers(said.At))
            {
                said = glance.Before is { } before
                    // Read while it was open already: the date is not to be trusted.
                    ? glance.Covers(before.At) ? before with { At = null } : before
                    : said with { At = null };
            }
        }

        return said.Finished || said.PositionTicks >= Enough(runTime) ? said : null;
    }

    /// <summary>
    /// Titles that were only opened, among them those the server now says were
    /// never watched.
    /// </summary>
    public IReadOnlyList<Guid> OpenedBy(PersonKey person)
    {
        lock (_gate)
        {
            return [.. _glances.GetValueOrDefault(person.ToString())?.Keys ?? Enumerable.Empty<Guid>()];
        }
    }

    /// <summary>A device says what a person plays there.</summary>
    /// <param name="before">How it stood; asked only when it was just opened.</param>
    public void Report(PersonKey person, string device, Guid item, long runTime, long position, bool paused, Func<Standing?> before)
    {
        var changed = false;
        lock (_gate)
        {
            var now = DateTime.UtcNow;
            var place = (device, person.ToString());
            if (!_sittings.TryGetValue(place, out var sitting) || sitting.Item != item || now - sitting.At > QuietFor)
            {
                Forget(now);
                _sittings[place] = sitting = new Sitting(item, Enough(runTime, position), position, now);
                Open(person, item, now, before);
                changed = true;
            }

            var counted = sitting.Counts;
            sitting.Move(position, now, paused);
            if (_glances.GetValueOrDefault(person.ToString())?.GetValueOrDefault(item) is { } glance)
            {
                glance.Until = now;
                if (sitting.Counts)
                {
                    Close(person, item);
                    changed = true;
                }
            }

            changed |= sitting.Counts && !counted;
        }

        if (changed)
        {
            Changed?.Invoke(person);
        }
    }

    /// <summary>A device says that a person stopped.</summary>
    public void Stop(PersonKey person, string device)
    {
        lock (_gate)
        {
            if (_sittings.Remove((device, person.ToString()), out var sitting) && !sitting.Counts)
            {
                Save();
            }
        }
    }

    private void Open(PersonKey person, Guid item, DateTime now, Func<Standing?> before)
    {
        var name = person.ToString();
        if (!_glances.TryGetValue(name, out var own))
        {
            _glances[name] = own = [];
        }

        // Opened again before it was ever watched: it stands as it did at first.
        if (own.TryGetValue(item, out var known))
        {
            known.Until = now;
        }
        else
        {
            own[item] = new Glance { From = now, Until = now, Before = before() };
            foreach (var old in own.OrderByDescending(pair => pair.Value.Until).Skip(MostPerPerson).ToList())
            {
                own.Remove(old.Key);
            }
        }

        Save();
    }

    private void Close(PersonKey person, Guid item)
    {
        var name = person.ToString();
        if (_glances.TryGetValue(name, out var own) && own.Remove(item))
        {
            if (own.Count == 0)
            {
                _glances.Remove(name);
            }

            Save();
        }
    }

    private void Forget(DateTime now)
    {
        foreach (var gone in _sittings.Where(pair => now - pair.Value.At > QuietFor).Select(pair => pair.Key).ToList())
        {
            _sittings.Remove(gone);
        }
    }

    // What the server tells of accounts.

    private static PersonKey Account(Guid user) => new(user, PersonKey.Main);

    private static bool IsWatchable(BaseItem? item) => item?.GetBaseItemKind() is BaseItemKind.Movie or BaseItemKind.Episode;

    private void OnPlaying(object? sender, PlaybackProgressEventArgs e)
    {
        if (!IsWatchable(e.Item) || e.Session is null)
        {
            return;
        }

        foreach (var user in e.Users)
        {
            Report(
                Account(user.Id),
                e.Session.Id,
                e.Item.Id,
                e.Item.RunTimeTicks ?? 0,
                // A start tells its position through the session alone.
                e.PlaybackPositionTicks ?? e.Session.PlayState?.PositionTicks ?? 0,
                e.IsPaused,
                () => _known.GetValueOrDefault(user.Id) is { } known ? known.GetValueOrDefault(e.Item.Id, Standing.Never) : null);
        }
    }

    private void OnStopped(object? sender, PlaybackStopEventArgs e)
    {
        if (e.Session is null)
        {
            return;
        }

        OnPlaying(sender, e);
        foreach (var user in e.Users)
        {
            Stop(Account(user.Id), e.Session.Id);
        }
    }

    private void OnSaved(object? sender, UserDataSaveEventArgs e)
    {
        // By now a start has overwritten how the title stood.
        if (e.SaveReason is UserDataSaveReason.PlaybackStart || !IsWatchable(e.Item))
        {
            return;
        }

        var person = Account(e.UserId);
        lock (_gate)
        {
            var opened = _glances.GetValueOrDefault(person.ToString())?.ContainsKey(e.Item.Id) ?? false;
            if (opened && e.SaveReason is UserDataSaveReason.TogglePlayed or UserDataSaveReason.Import or UserDataSaveReason.UpdateUserData)
            {
                // Someone says how it stands.
                Close(person, e.Item.Id);
                opened = false;
            }

            if (!opened && _known.GetValueOrDefault(e.UserId) is { } known)
            {
                known[e.Item.Id] = StandingOf(e.UserData);
            }
        }
    }

    /// <summary>
    /// Reads how an account's titles stand as soon as it shows up, which is
    /// before it can open one.
    /// </summary>
    private void OnSession(object? sender, SessionEventArgs e)
    {
        var id = e.SessionInfo.UserId;
        lock (_gate)
        {
            if (id == Guid.Empty || !_known.TryAdd(id, null))
            {
                return;
            }
        }

        _ = Task.Run(() =>
        {
            try
            {
                var known = Read(id);
                lock (_gate)
                {
                    _known[id] = known;
                }
            }
            catch (Exception error)
            {
                _logger.LogWarning(error, "The history of an account could not be read");
                lock (_gate)
                {
                    _known.Remove(id);
                }
            }
        });
    }

    private Dictionary<Guid, Standing> Read(Guid id)
    {
        var known = new Dictionary<Guid, Standing>();
        if (_users.GetUserById(id) is not { } user)
        {
            return known;
        }

        foreach (var narrow in new Action<InternalItemsQuery>[] { q => q.IsPlayed = true, q => q.IsResumable = true })
        {
            var query = new InternalItemsQuery(user)
            {
                IncludeItemTypes = [BaseItemKind.Movie, BaseItemKind.Episode],
                Recursive = true,
                EnableTotalRecordCount = false,
                DtoOptions = new DtoOptions(false) { EnableImages = false, EnableUserData = true },
            };
            narrow(query);
            foreach (var item in _library.GetItemList(query))
            {
                if (_userData.GetUserData(user, item) is { } data)
                {
                    known[item.Id] = StandingOf(data);
                }
            }
        }

        return known;
    }

    private static Standing StandingOf(UserItemData data) =>
        new(data.Played, data.PlaybackPositionTicks, data.LastPlayedDate is { } at ? PeopleReader.Utc(at) : null);

    // On disk, so that a restart does not bring an opened title back.

    private void Load()
    {
        try
        {
            if (File.Exists(_file)
                && JsonSerializer.Deserialize<Dictionary<string, Dictionary<Guid, Glance>>>(File.ReadAllText(_file)) is { } saved)
            {
                foreach (var (person, own) in saved)
                {
                    _glances[person] = own;
                }
            }
        }
        catch (Exception error) when (error is IOException or JsonException or UnauthorizedAccessException)
        {
            _logger.LogWarning(error, "Opened titles could not be read");
        }
    }

    private void Save()
    {
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(_file)!);
            var fresh = _file + ".new";
            File.WriteAllText(fresh, JsonSerializer.Serialize(_glances));
            File.Move(fresh, _file, true);
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException)
        {
            _logger.LogWarning(error, "Opened titles could not be saved");
        }
    }

    private sealed class Glance
    {
        public DateTime From { get; set; }

        public DateTime Until { get; set; }

        /// <summary>Null when nobody knows.</summary>
        public Standing? Before { get; set; }

        public bool Covers(DateTime? at) => at >= From - Slack && at <= Until + Slack;
    }

    /// <summary>One title on one device, from when it was opened.</summary>
    private sealed class Sitting(Guid item, long enough, long position, DateTime at)
    {
        private long _watched;
        private long _position = position;

        public Guid Item => item;

        public DateTime At { get; private set; } = at;

        public bool Counts { get; private set; }

        public void Move(long position, DateTime now, bool paused)
        {
            var passed = (now - At).Ticks;
            var moved = position - _position;
            // Going back or far ahead is not watching; the time until then was.
            _watched += moved < 0 || moved > passed * FastestSpeed ? (paused ? 0 : Math.Min(passed, Math.Abs(moved))) : moved;
            _position = position;
            At = now;
            Counts |= _watched >= enough;
        }
    }
}
