namespace Lgscobra.People;

/// <summary>
/// What the app is told. Titles go out as ids alone: the app looks them up
/// with the account of whoever is looking, so nobody learns the name of a
/// title their own account may not see.
/// </summary>
public sealed record PeopleAnswer(string Version, IReadOnlyList<Person> People);

/// <param name="Id">Account id, and for an extra profile a dot and its id.</param>
/// <param name="Account">Name of the account an extra profile belongs to.</param>
/// <param name="Avatar">A picture the app draws itself, or an address.</param>
/// <param name="Photo">Changes with the person's own photo, which has its own address.</param>
/// <param name="Line">What they say about themselves.</param>
/// <param name="Light">Name of the colour their page has.</param>
public sealed record Person(
    string Id,
    string Name,
    string? Account,
    string? Avatar,
    string? Photo,
    string? AccountPicture,
    bool Private,
    bool Me,
    bool Online,
    DateTime? LastSeen,
    NowWatching? Now,
    LastWatched? Latest,
    string? Line,
    string? Light)
{
    /// <summary>Whether this server is theirs.</summary>
    public bool Owner { get; init; }

    /// <summary>The scene at the top of their page; null too when whoever is looking may not see its title.</summary>
    public Banner? Banner { get; init; }
}

/// <param name="AtMs">Where in the title the scene begins.</param>
/// <param name="Focus">What of its width is to stay in sight on a narrow screen, 0 (left) to 100.</param>
public sealed record Banner(string ItemId, long AtMs, int Focus);

/// <param name="State">Making, Ready or Failed.</param>
public sealed record SceneAnswer(string State);

public sealed record NowWatching(string ItemId, string Type, long PositionTicks, long RunTimeTicks, bool Paused);

public sealed record LastWatched(string ItemId, bool Finished, DateTime At);

/// <summary>Someone's page. Of a private one <see cref="Person"/> alone.</summary>
public sealed record ProfileAnswer(Person Person)
{
    public Totals? Totals { get; init; }

    public IReadOnlyList<MonthTotal>? Months { get; init; }

    /// <summary>Days with something in them over the last year, first to last.</summary>
    public IReadOnlyList<DayTotal>? Days { get; init; }

    /// <summary>Ticks watched in each hour of the day, midnight first.</summary>
    public IReadOnlyList<long>? Hours { get; init; }

    public IReadOnlyList<SeriesPlace>? Series { get; init; }

    public IReadOnlyList<LastWatched>? Recent { get; init; }

    public IReadOnlyList<string>? Favorites { get; init; }

    /// <summary>The few titles they put up on their page.</summary>
    public IReadOnlyList<string>? Picks { get; init; }

    public IReadOnlyList<GenreTotal>? Genres { get; init; }

    public Shared? Shared { get; init; }

    /// <summary>Watched by them and not by whoever is looking.</summary>
    public IReadOnlyList<string>? Tips { get; init; }

    public DateTime? Since { get; init; }

    public string? Badges { get; init; }

    /// <summary>Titles they took off their page. Only they are told.</summary>
    public IReadOnlyList<string>? Removed { get; init; }
}

public sealed record Totals(long WatchedTicks, long WeekTicks, int Films, int Episodes, int Series);

public sealed record MonthTotal(int Year, int Month, long WatchedTicks);

public sealed record DayTotal(string Day, long WatchedTicks);

/// <param name="EpisodeId">The episode they were at last.</param>
/// <param name="Finished">Whether that episode was watched to the end.</param>
/// <param name="Seen">Episodes watched, out of <paramref name="Episodes"/>.</param>
/// <param name="Seasons">Their numbers, first to last.</param>
/// <param name="Marks">For each season a 1 or a 0 for each episode: watched or not.</param>
/// <param name="Mine">The same for whoever is looking; null on their own page.</param>
public sealed record SeriesPlace(
    string SeriesId,
    string EpisodeId,
    int? Season,
    int? Number,
    bool Finished,
    double Progress,
    int Seen,
    int Episodes,
    DateTime? At,
    IReadOnlyList<int> Seasons,
    IReadOnlyList<string> Marks,
    IReadOnlyList<string>? Mine);

public sealed record GenreTotal(string Name, long WatchedTicks);

/// <summary>What both the person and whoever is looking have watched.</summary>
/// <param name="Alike">How near their tastes are, 1 to 99; null while there is too little to tell.</param>
/// <param name="Genres">What both watch most.</param>
public sealed record Shared(int Films, int Series, IReadOnlyList<string> ItemIds, int? Alike, IReadOnlyList<string> Genres);

/// <summary>Which profile a device is on, and what it plays there.</summary>
public sealed class HereNote
{
    public string? Profile { get; set; }

    public Guid? ItemId { get; set; }

    public long PositionTicks { get; set; }

    public bool Paused { get; set; }
}
