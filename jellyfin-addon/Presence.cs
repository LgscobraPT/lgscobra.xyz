using System.Collections.Concurrent;

namespace Lgscobra.People;

/// <summary>
/// Which profile each device is on. The server knows accounts alone, and what
/// an extra profile plays is kept from it so that it stays out of the
/// account's history; the app says both here. Lives in memory only.
/// </summary>
public sealed class Presence
{
    /// <summary>The app reports while it plays; a device that went quiet has stopped.</summary>
    private static readonly TimeSpan PlayingFor = TimeSpan.FromSeconds(90);

    private const int MostDevices = 2000;

    private readonly ConcurrentDictionary<(Guid User, string Device), Note> _notes = new();

    /// <summary>Notes that a device is on a profile, whatever it plays.</summary>
    public void Open(Guid user, string device, string profile)
    {
        if ((Of(user, device)?.Profile ?? PersonKey.Main) != profile)
        {
            Put(user, device, new HereNote(), profile);
        }
    }

    public void Put(Guid user, string device, HereNote here, string profile)
    {
        if (_notes.Count >= MostDevices)
        {
            foreach (var old in _notes.OrderBy(n => n.Value.At).Take(MostDevices / 4).ToList())
            {
                _notes.TryRemove(old);
            }
        }

        _notes[(user, device)] = new Note(profile, here.ItemId, here.PositionTicks, here.Paused, DateTime.UtcNow);
    }

    public Note? Of(Guid user, string? device) =>
        device is not null && _notes.TryGetValue((user, device), out var note) ? note : null;

    public sealed record Note(string Profile, Guid? ItemId, long PositionTicks, bool Paused, DateTime At)
    {
        public bool IsPlaying => ItemId is not null && DateTime.UtcNow - At < PlayingFor;
    }
}
