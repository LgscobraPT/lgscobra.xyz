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
    Glances glances,
    DiaryCache diaries)
{
    /// <summary>The app's own rows among an account's preferences.</summary>
    private const string Client = "lgscobra.xyz";

    /// <summary>What the person whose server this is goes by. The app carries the name too.</summary>
    private const string OwnerName = "lgscobra";
    private const string PhotoPrefix = "data:image/png;base64,";

    private const int MostSeries = 12;
    private const int MostRecent = 24;
    private const int MostFavorites = 24;
    private const int MostShared = 24;
    private const int MostGenres = 8;
    private const int MostTips = 16;
    private const int MostPicks = 4;
    private const int LongestLine = 100;

    /// <summary>Of the titles someone was at last, some may not count.</summary>
    private const int LatestLookedAt = 16;

    /// <summary>With less than this on either side, tastes say nothing.</summary>
    private const int FewestToCompare = 3;
    private const int ItemsAtOnce = 500;

    private static readonly TimeSpan OnlineFor = TimeSpan.FromMinutes(3);
    private static readonly BaseItemKind[] Watchable = [BaseItemKind.Movie, BaseItemKind.Episode];

    private PersonKey? _owner;

    public IReadOnlyList<Person> List(PersonKey viewer) =>
        [.. Accounts().SelectMany(user => On(user).Select(entry => Describe(user, entry, viewer)))];

    private IEnumerable<User> Accounts() =>
        users.GetUsers().Where(user => !user.HasPermission(PermissionKind.IsDisabled));

    /// <summary>Null when there is no such person.</summary>
    public ProfileAnswer? Read(PersonKey key, PersonKey viewer)
    {
        if (Find(key) is not var (user, entry))
        {
            return null;
        }

        var look = Row(user.Id, $"look-{key.Profile}");
        var person = Describe(user, entry, viewer, look);
        if (person.Private && !person.Me)
        {
            return new ProfileAnswer(person);
        }

        var removed = Removed(look);
        var diary = DiaryOf(user, key).Without(removed);
        var mine = person.Me || users.GetUserById(viewer.User) is not { } asker ? null : DiaryOf(asker, viewer);
        var now = DateTime.UtcNow;
        var titles = diary.Titles;
        var picks = Ids(look.GetValueOrDefault("picks")).Take(MostPicks).ToList();
        var favorites = key.IsAccount ? Favorites(user) : [];
        return new ProfileAnswer(person)
        {
            Totals = new Totals(
                titles.Sum(t => t.WatchedTicks),
                titles.Where(t => t.At > now.AddDays(-7)).Sum(t => t.WatchedTicks),
                titles.Count(t => t.Finished && !t.IsEpisode),
                titles.Count(t => t.Finished && t.IsEpisode),
                diary.SeriesKeys.Count),
            Months = Months(titles, now),
            Days = Days(titles, now),
            Hours = Hours(titles, key.IsAccount),
            Series = Series(user, titles, mine),
            Recent = Recent(titles),
            Favorites = favorites,
            Picks = [.. picks.Select(Id)],
            Genres = Genres(titles),
            Shared = mine is null ? null : SharedWith(diary, mine),
            Tips = mine is null ? null : Tips(diary, mine, [.. picks.Select(Id), .. favorites]),
            Since = titles.Where(t => t.At is not null).Select(t => t.At).LastOrDefault(),
            Badges = Badges(Row(user.Id, $"badges-{key.Profile}").GetValueOrDefault("badges"), person.Me ? null : viewer),
            Removed = person.Me && removed.Count > 0 ? [.. removed.Keys.Select(Id)] : null,
        };
    }

    /// <summary>An extra profile's device says what it plays, or that it stopped.</summary>
    public void Tell(User user, string device, HereNote here, string profile)
    {
        if (profile == PersonKey.Main)
        {
            return;
        }

        var key = new PersonKey(user.Id, profile);
        if (here.ItemId is not { } id || library.GetItemById(id) is not { } item)
        {
            glances.Stop(key, device);
            return;
        }

        glances.Report(key, device, id, item.RunTimeTicks ?? 0, here.PositionTicks, here.Paused, () =>
            History(key).Where(e => e.ItemId == id).Select(StandingOf).FirstOrDefault(Standing.Never));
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

    /// <summary>
    /// Whose server this is: one person. What people call themselves is not
    /// enough, or anyone could be it. It takes an administrator, or an account
    /// with that very name, of which there can be only one.
    /// </summary>
    private PersonKey? FindOwner()
    {
        var accounts = Accounts().OrderBy(user => !IsAdministrator(user)).ThenBy(user => user.InternalId).ToList();
        foreach (var user in accounts)
        {
            var isNamed = IsOwnerName(user.Username);
            if (!isNamed && !IsAdministrator(user))
            {
                continue;
            }

            if (On(user).FirstOrDefault(e => IsOwnerName(e.Name)) is { } entry)
            {
                return new PersonKey(user.Id, entry.Profile);
            }

            if (isNamed)
            {
                return new PersonKey(user.Id, PersonKey.Main);
            }
        }

        // Nobody goes by the name: then whoever set the server up.
        return accounts.FirstOrDefault(IsAdministrator) is { } first ? new PersonKey(first.Id, PersonKey.Main) : null;
    }

    private static bool IsAdministrator(User user) => user.HasPermission(PermissionKind.IsAdministrator);

    private static bool IsOwnerName(string name) => string.Equals(name.Trim(), OwnerName, StringComparison.OrdinalIgnoreCase);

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

    private Person Describe(User user, Entry entry, PersonKey viewer, Dictionary<string, string?>? look = null)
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
            null,
            null,
            null);
        if (isPrivate && !me)
        {
            return person;
        }

        var (online, now, seen) = Doing(user, entry.Profile);
        look ??= Row(user.Id, $"look-{entry.Profile}");
        var removed = Removed(look);
        var latest = Latest(user, key)
            .Where(t => !Diary.IsRemoved(removed, t.Id, t.SeriesId, t.At))
            .Select(t => new LastWatched(Id(t.Id), t.Finished, t.At))
            .FirstOrDefault();
        // An account's own date says nothing about who used it.
        if (key.IsAccount && !HasExtras(user))
        {
            seen = Later(seen, user.LastActivityDate);
        }

        return person with
        {
            Online = online,
            Now = now,
            Latest = latest,
            LastSeen = Later(seen, latest?.At),
            Line = Line(look.GetValueOrDefault("line")),
            Owner = key == (_owner ??= FindOwner()),
            Banner = Banner(look.GetValueOrDefault("banner"), viewer),
            Light = look.GetValueOrDefault("light") is { Length: > 0 and < 16 } light && light.All(char.IsAsciiLetter) ? light : null,
        };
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

    /// <summary>What they were at last and really watched, latest first.</summary>
    private IReadOnlyList<LatestTitle> Latest(User user, PersonKey key) => diaries.Latest(key, () =>
    {
        List<(BaseItem Item, Standing Said)> last;
        if (key.IsAccount)
        {
            last =
            [
                .. library.GetItemList(Query(user, query =>
                {
                    query.OrderBy = [(ItemSortBy.DatePlayed, SortOrder.Descending)];
                    query.Limit = LatestLookedAt;
                })).Select(item => (item, StandingOf(userData.GetUserData(user, item)))),
            ];
        }
        else
        {
            var entries = History(key).OrderByDescending(e => e.At).Take(LatestLookedAt).ToDictionary(e => e.ItemId, StandingOf);
            last = entries.Count == 0
                ? []
                : [.. library.GetItemList(Query(null, query => query.ItemIds = [.. entries.Keys])).Select(item => (item, entries[item.Id]))];
        }

        return
        [
            .. last
                .Select(t => (t.Item, Stands: glances.Judge(key, t.Item.Id, t.Item.RunTimeTicks ?? 0, t.Said)))
                .Where(t => t.Stands?.At is not null)
                .OrderByDescending(t => t.Stands!.At)
                .Select(t => new LatestTitle(
                    t.Item.Id,
                    (t.Item as Episode)?.SeriesId,
                    t.Stands!.Finished && t.Stands.PositionTicks == 0,
                    t.Stands.At!.Value)),
        ];
    });

    private Diary DiaryOf(User user, PersonKey key) =>
        diaries.Get(key, () => new Diary(key.IsAccount ? AccountTitles(user) : ExtraTitles(key)));

    private IEnumerable<WatchedTitle> AccountTitles(User user)
    {
        var key = new PersonKey(user.Id, PersonKey.Main);
        var genres = new Dictionary<Guid, IReadOnlyList<string>>();
        var played = library.GetItemList(Query(user, query => query.IsPlayed = true));
        var started = library.GetItemList(Query(user, query => query.IsResumable = true));
        // Opening a title takes "watched" away from it.
        var opened = glances.OpenedBy(key) is { Count: > 0 } ids
            ? library.GetItemList(Query(user, query => query.ItemIds = [.. ids]))
            : [];
        foreach (var item in played.Concat(started).Concat(opened).DistinctBy(item => item.Id))
        {
            if (glances.Judge(key, item.Id, item.RunTimeTicks ?? 0, StandingOf(userData.GetUserData(user, item))) is { } stands)
            {
                yield return Title(item, genres, stands);
            }
        }
    }

    private IEnumerable<WatchedTitle> ExtraTitles(PersonKey key)
    {
        var genres = new Dictionary<Guid, IReadOnlyList<string>>();
        var entries = History(key).ToDictionary(e => e.ItemId);
        foreach (var ids in entries.Keys.Chunk(ItemsAtOnce))
        {
            foreach (var item in library.GetItemList(Query(null, query => query.ItemIds = ids)))
            {
                if (glances.Judge(key, item.Id, item.RunTimeTicks ?? 0, StandingOf(entries[item.Id])) is { } stands)
                {
                    yield return Title(item, genres, stands);
                }
            }
        }
    }

    private static Standing StandingOf(UserItemData? data) => data is null
        ? Standing.Never
        : new Standing(data.Played, data.PlaybackPositionTicks, data.LastPlayedDate is { } at ? Utc(at) : null);

    private static Standing StandingOf(HistoryEntry entry) =>
        new(entry.Played, TimeSpan.FromMilliseconds(entry.PositionMs).Ticks, entry.At);

    private WatchedTitle Title(BaseItem item, Dictionary<Guid, IReadOnlyList<string>> genres, Standing stands)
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
            stands.Finished,
            stands.PositionTicks,
            stands.At,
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

    private static List<DayTotal> Days(IReadOnlyList<WatchedTitle> titles, DateTime now)
    {
        var first = now.ToLocalTime().Date.AddDays(-370);
        return
        [
            .. titles
                .Where(t => t.At is not null)
                .GroupBy(t => t.At!.Value.ToLocalTime().Date)
                .Where(g => g.Key >= first)
                .OrderBy(g => g.Key)
                .Select(g => new DayTotal(g.Key.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture), g.Sum(t => t.WatchedTicks))),
        ];
    }

    /// <summary>
    /// Which hours of the day they watch in. The server's date is when a title
    /// was started, an extra profile's when it was last heard of.
    /// </summary>
    private static long[] Hours(IReadOnlyList<WatchedTitle> titles, bool fromStart)
    {
        var hours = new long[24];
        foreach (var title in titles)
        {
            if (title.At is not { } at)
            {
                continue;
            }

            var left = Math.Min(title.WatchedTicks, TimeSpan.TicksPerDay);
            var clock = (fromStart ? at : at.AddTicks(-left)).ToLocalTime().TimeOfDay.Ticks;
            while (left > 0)
            {
                var part = Math.Min(left, TimeSpan.TicksPerHour - (clock % TimeSpan.TicksPerHour));
                hours[clock / TimeSpan.TicksPerHour % 24] += part;
                clock += part;
                left -= part;
            }
        }

        return hours;
    }

    /// <summary>The series they were at last, and how far into each they are.</summary>
    private List<SeriesPlace> Series(User user, IReadOnlyList<WatchedTitle> titles, Diary? viewer) =>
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
                var seasons = library.GetItemList(new InternalItemsQuery(user)
                {
                    AncestorIds = [g.Key],
                    IncludeItemTypes = [BaseItemKind.Episode],
                    ParentIndexNumberNotEquals = 0,
                    IsVirtualItem = false,
                    Recursive = true,
                    EnableTotalRecordCount = false,
                    DtoOptions = new DtoOptions(false) { EnableImages = false, EnableUserData = false },
                })
                    .Select(item => new Place(item.ParentIndexNumber ?? 0, item.IndexNumber ?? 0, item.Id))
                    // Two copies of an episode are one.
                    .DistinctBy(place => place.Number == 0 ? (object)place.Id : (place.Season, place.Number))
                    .OrderBy(place => place.Number)
                    .GroupBy(place => place.Season)
                    .OrderBy(season => season.Key)
                    .ToList();
                var theirs = Seen(g);
                var name = Diary.Fold(at.SeriesName ?? string.Empty);
                var mine = viewer is null
                    ? null
                    : Seen(viewer.Titles.Where(t => t.IsEpisode && t.SeriesName is not null && Diary.Fold(t.SeriesName) == name));
                return new SeriesPlace(
                    Id(g.Key),
                    Id(at.Id),
                    at.Season,
                    at.Number,
                    at.Finished && at.PositionTicks == 0,
                    at.RunTimeTicks > 0 && at.PositionTicks > 0
                        ? Math.Clamp((double)at.PositionTicks / at.RunTimeTicks, 0, 1)
                        : at.Finished ? 1 : 0,
                    seasons.Sum(season => season.Count(theirs)),
                    seasons.Sum(season => season.Count()),
                    at.At,
                    [.. seasons.Select(season => season.Key)],
                    [.. seasons.Select(season => Marks(season, theirs))],
                    mine is null ? null : [.. seasons.Select(season => Marks(season, mine))]);
            }),
    ];

    /// <summary>Tells which episodes are among those someone finished.</summary>
    private static Func<Place, bool> Seen(IEnumerable<WatchedTitle> episodes)
    {
        var finished = episodes.Where(t => t.Finished).ToList();
        var ids = finished.Select(t => t.Id).ToHashSet();
        var numbers = finished.Where(t => t.Number > 0).Select(t => (t.Season ?? 0, t.Number ?? 0)).ToHashSet();
        return place => ids.Contains(place.Id) || (place.Number > 0 && numbers.Contains((place.Season, place.Number)));
    }

    private static string Marks(IEnumerable<Place> season, Func<Place, bool> seen) =>
        string.Concat(season.Select(place => seen(place) ? '1' : '0'));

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

    private static Shared SharedWith(Diary theirs, Diary mine)
    {
        var films = theirs.Keys.Where(pair => mine.Keys.ContainsKey(pair.Key)).Select(pair => pair.Value).ToList();
        var series = theirs.SeriesKeys.Where(pair => mine.SeriesKeys.ContainsKey(pair.Key)).Select(pair => pair.Value).ToList();
        var fewer = Math.Min(theirs.Keys.Count + theirs.SeriesKeys.Count, mine.Keys.Count + mine.SeriesKeys.Count);
        var a = Tastes(theirs);
        var b = Tastes(mine);
        // The angle between what they watch, by genre, and then how much of
        // it is the very same.
        var along = a.Sum(pair => pair.Value * b.GetValueOrDefault(pair.Key));
        var alike = fewer < FewestToCompare || along <= 0
            ? (int?)null
            : (int)Math.Clamp(
                Math.Round(100 * ((0.7 * along) + (0.3 * Math.Sqrt((double)(films.Count + series.Count) / fewer)))),
                1,
                99);
        return new Shared(
            films.Count,
            series.Count,
            [.. series.Concat(films.Select(film => film.Id)).Take(MostShared).Select(Id)],
            alike,
            [.. a.Where(pair => b.ContainsKey(pair.Key)).OrderByDescending(pair => pair.Value * b[pair.Key]).Take(3).Select(pair => pair.Key)]);
    }

    /// <summary>How much of each genre someone watches, as a direction.</summary>
    private static Dictionary<string, double> Tastes(Diary diary)
    {
        var hours = diary.Titles
            .SelectMany(t => t.Genres.Distinct().Select(genre => (genre, t.WatchedTicks)))
            .GroupBy(pair => pair.genre)
            .ToDictionary(g => g.Key, g => TimeSpan.FromTicks(g.Sum(pair => pair.WatchedTicks)).TotalHours);
        var length = Math.Sqrt(hours.Values.Sum(h => h * h));
        return length <= 0 ? [] : hours.ToDictionary(pair => pair.Key, pair => pair.Value / length);
    }

    /// <summary>
    /// What they watched to the end and whoever is looking never began: what
    /// they like best, then the latest.
    /// </summary>
    private static List<string> Tips(Diary theirs, Diary mine, IReadOnlyList<string> liked)
    {
        var films = mine.Titles.Where(t => !t.IsEpisode).Select(t => t.CopyKey).ToHashSet();
        var series = mine.Titles.Where(t => t.SeriesName is not null).Select(t => Diary.Fold(t.SeriesName!)).ToHashSet();
        return
        [
            .. theirs.Titles
                .Where(t => t.Finished && (t.IsEpisode
                    ? t.SeriesId is not null && t.SeriesName is not null && !series.Contains(Diary.Fold(t.SeriesName))
                    : !films.Contains(t.CopyKey)))
                .Select(t => Id(t.SeriesId ?? t.Id))
                .Distinct()
                .OrderByDescending(liked.Contains)
                .Take(MostTips),
        ];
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

    // How they made their page (`look-…`).

    /// <summary>The app keeps it as the title, the moment in ms and what stays in sight: <c>id@61250@50</c>.</summary>
    private Banner? Banner(string? text, PersonKey viewer) =>
        text?.Split('@') is [var item, var at, var focus]
        && Guid.TryParse(item, out var id)
        && long.TryParse(at, NumberStyles.None, CultureInfo.InvariantCulture, out var atMs)
        && int.TryParse(focus, NumberStyles.None, CultureInfo.InvariantCulture, out var place)
        && users.GetUserById(viewer.User) is { } asker
        && library.GetItemById<Video>(id, asker) is not null
            ? new Banner(Id(id), atMs, Math.Min(place, 100))
            : null;

    private static string? Line(string? text)
    {
        var line = string.Join(' ', (text ?? string.Empty).Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries));
        return line.Length == 0 ? null : line.Length <= LongestLine ? line : line[..LongestLine];
    }

    private static IEnumerable<Guid> Ids(string? text) => (text ?? string.Empty)
        .Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
        .Select(part => Guid.TryParse(part, out var id) ? id : Guid.Empty)
        .Where(id => id != Guid.Empty)
        .Distinct();

    /// <summary>Titles they took off their page, and when.</summary>
    private static Dictionary<Guid, DateTime> Removed(Dictionary<string, string?> look)
    {
        var removed = new Dictionary<Guid, DateTime>();
        if (look.GetValueOrDefault("removed") is not { Length: > 0 } text)
        {
            return removed;
        }

        try
        {
            using var json = JsonDocument.Parse(text);
            foreach (var entry in json.RootElement.EnumerateObject())
            {
                if (Guid.TryParse(entry.Name, out var id) && entry.Value.TryGetInt64(out var at))
                {
                    removed[id] = DateTimeOffset.FromUnixTimeMilliseconds(at).UtcDateTime;
                }
            }
        }
        catch (Exception e) when (e is JsonException or InvalidOperationException or ArgumentOutOfRangeException)
        {
            // Unreadable, so nothing is off.
        }

        return removed;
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

    internal static DateTime Utc(DateTime date) =>
        date.Kind == DateTimeKind.Unspecified ? DateTime.SpecifyKind(date, DateTimeKind.Utc) : date.ToUniversalTime();

    private static string? Text(JsonElement json, string name) =>
        json.ValueKind == JsonValueKind.Object && json.TryGetProperty(name, out var value) && value.ValueKind == JsonValueKind.String
            ? value.GetString()
            : null;

    private static bool Flag(JsonElement json, string name) =>
        json.ValueKind == JsonValueKind.Object && json.TryGetProperty(name, out var value) && value.ValueKind == JsonValueKind.True;

    private sealed record Entry(string Profile, string Name, string? Avatar);

    /// <summary>An episode by its place in the series.</summary>
    private readonly record struct Place(int Season, int Number, Guid Id);

    private readonly record struct HistoryEntry(Guid ItemId, long PositionMs, bool Played, DateTime At);
}
