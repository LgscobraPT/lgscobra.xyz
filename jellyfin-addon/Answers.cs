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
    LastWatched? Latest);

public sealed record NowWatching(string ItemId, string Type, long PositionTicks, long RunTimeTicks, bool Paused);

public sealed record LastWatched(string ItemId, bool Finished, DateTime At);

public sealed record ProfileAnswer(
    Person Person,
    Totals? Totals,
    IReadOnlyList<MonthTotal>? Months,
    IReadOnlyList<SeriesPlace>? Series,
    IReadOnlyList<LastWatched>? Recent,
    IReadOnlyList<string>? Favorites,
    IReadOnlyList<GenreTotal>? Genres,
    Shared? Shared,
    DateTime? Since,
    string? Badges);

public sealed record Totals(long WatchedTicks, long WeekTicks, int Films, int Episodes, int Series);

public sealed record MonthTotal(int Year, int Month, long WatchedTicks);

/// <param name="EpisodeId">The episode they were at last.</param>
/// <param name="Finished">Whether that episode was watched to the end.</param>
/// <param name="Seen">Episodes watched, out of <paramref name="Episodes"/>.</param>
public sealed record SeriesPlace(
    string SeriesId,
    string EpisodeId,
    int? Season,
    int? Number,
    bool Finished,
    double Progress,
    int Seen,
    int Episodes,
    DateTime? At);

public sealed record GenreTotal(string Name, long WatchedTicks);

/// <summary>What both the person and whoever is looking have watched.</summary>
public sealed record Shared(int Films, int Series, IReadOnlyList<string> ItemIds);

/// <summary>Which profile a device is on, and what it plays there.</summary>
public sealed class HereNote
{
    public string? Profile { get; set; }

    public Guid? ItemId { get; set; }

    public long PositionTicks { get; set; }

    public bool Paused { get; set; }
}
