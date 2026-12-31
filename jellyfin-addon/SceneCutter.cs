using System.Collections.Concurrent;
using System.Diagnostics;
using System.Globalization;
using System.Text.RegularExpressions;
using Jellyfin.Data.Enums;
using MediaBrowser.Common.Configuration;
using MediaBrowser.Controller.Entities;
using MediaBrowser.Controller.MediaEncoding;
using MediaBrowser.Model.Entities;
using Microsoft.Extensions.Logging;

namespace Lgscobra.People;

/// <summary>
/// Cuts scenes out of films for the banners on people's pages: seconds without
/// sound whose end melts into their beginning, as a moving picture that every
/// device can show. Films are only read; what is cut goes into a folder of the
/// add-on's own, which never grows past <see cref="MostBytes"/>.
/// </summary>
public sealed partial class SceneCutter(IMediaEncoder encoder, IApplicationPaths paths, ILogger<SceneCutter> logger)
    : IDisposable
{
    /// <summary>How long a scene is, and how much of that its end takes to melt.</summary>
    public const double Seconds = 8;
    private const double Melt = 0.8;

    /// <summary>What the strip along the whole film and the one around a moment are made of.</summary>
    private const int Columns = 6;
    private const int Rows = 4;
    private const int StripMs = 60_000;

    /// <summary>
    /// How many places of a film are open at the same time. All of those for a
    /// strip would take gigabytes of memory where the film is in 4K.
    /// </summary>
    private const int AtOnce = 3;

    private const long MostBytes = 600L << 20;

    private static readonly TimeSpan ForgottenAfter = TimeSpan.FromSeconds(25);
    private static readonly TimeSpan TriedAgainAfter = TimeSpan.FromMinutes(10);
    private static readonly TimeSpan PassingFor = TimeSpan.FromDays(2);

    private readonly string _folder = Path.Combine(paths.DataPath, "lgscobra-scenes");
    private readonly ConcurrentDictionary<string, Job> _jobs = new();
    private readonly ConcurrentDictionary<string, DateTime> _failed = new();
    private readonly ConcurrentDictionary<string, Task<string>> _frames = new();
    private readonly SemaphoreSlim _quick = new(2);
    private readonly SemaphoreSlim _slow = new(1);
    private DateTime _tidiedAt = DateTime.MinValue;

    /// <summary>Whether scenes can be cut out of it at all.</summary>
    public static bool CanCut(Video video) =>
        video.VideoType == VideoType.VideoFile
        && !video.IsShortcut
        && video.RunTimeTicks > TimeSpan.FromSeconds(Seconds + Melt + 1).Ticks
        && !string.IsNullOrEmpty(video.Path)
        && File.Exists(video.Path);

    /// <summary>
    /// Where a piece of a film stands. Begins to make it where there is none,
    /// and waits a little for it. One that nobody asks for any more before its
    /// turn has come is not made.
    /// </summary>
    public async Task<SceneState> Ask(Video video, ScenePiece piece, TimeSpan patience)
    {
        if (!CanCut(video) || !piece.FitsIn(video))
        {
            return SceneState.Failed;
        }

        var file = FileOf(video, piece);
        if (File.Exists(file))
        {
            return SceneState.Ready;
        }

        if (_failed.TryGetValue(file, out var at))
        {
            if (DateTime.UtcNow - at < TriedAgainAfter)
            {
                return SceneState.Failed;
            }

            _failed.TryRemove(file, out _);
        }

        var job = _jobs.GetOrAdd(file, _ => new Job(() => Make(video, piece, file)));
        job.AskedAt = DateTime.UtcNow;
        await Task.WhenAny(job.Work.Value, Task.Delay(patience)).ConfigureAwait(false);
        return File.Exists(file) ? SceneState.Ready : _failed.ContainsKey(file) ? SceneState.Failed : SceneState.Making;
    }

    /// <summary>The picture, once it is there.</summary>
    public string? Find(Video video, ScenePiece piece)
    {
        var file = FileOf(video, piece);
        if (!File.Exists(file))
        {
            return null;
        }

        try
        {
            // What is looked at stays the longest.
            File.SetLastWriteTimeUtc(file, DateTime.UtcNow);
        }
        catch (IOException)
        {
            // Someone else is reading it.
        }

        return file;
    }

    public void Dispose()
    {
        _quick.Dispose();
        _slow.Dispose();
    }

    /// <summary>A film that was replaced by another file has other scenes.</summary>
    private string FileOf(Video video, ScenePiece piece) => Path.Combine(
        _folder,
        string.Create(CultureInfo.InvariantCulture, $"{video.Id:N}-{video.DateModified.Ticks:x}"),
        $"{piece}.webp");

    private async Task Make(Video video, ScenePiece piece, string file)
    {
        var turn = piece.Kind == SceneKind.Loop ? _slow : _quick;
        await turn.WaitAsync().ConfigureAwait(false);
        var made = Path.Combine(Path.GetDirectoryName(file)!, $"~{Guid.NewGuid():N}.webp");
        try
        {
            if (!_jobs.TryGetValue(file, out var job) || DateTime.UtcNow - job.AskedAt > ForgottenAfter)
            {
                return;
            }

            Directory.CreateDirectory(Path.GetDirectoryName(file)!);
            var frame = await FrameOf(video).ConfigureAwait(false);
            await (piece.Kind == SceneKind.Overview
                ? Overview(video, frame, made)
                : Run([.. Arguments(video, piece, frame), "-y", made], TimeSpan.FromMinutes(piece.Kind == SceneKind.Loop ? 6 : 1.5)))
                .ConfigureAwait(false);
            File.Move(made, file, true);
            Tidy();
        }
        catch (Exception e) when (e is IOException or InvalidOperationException or TimeoutException or UnauthorizedAccessException or System.ComponentModel.Win32Exception)
        {
            logger.LogWarning(e, "No scene {Piece} from {Item}", piece, video.Id);
            _failed[file] = DateTime.UtcNow;
        }
        finally
        {
            File.Delete(made);
            _jobs.TryRemove(file, out _);
            turn.Release();
        }
    }

    // What ffmpeg is told.

    private static List<string> Arguments(Video video, ScenePiece piece, string frame)
    {
        var stream = video.GetDefaultVideoStream();
        var at = piece.AtMs / 1000.0;
        switch (piece.Kind)
        {
            case SceneKind.Near:
                return
                [
                    "-skip_frame", "nokey", "-ss", Number(at), "-t", Number(StripMs / 1000.0), "-i", Source(video), "-an", "-sn", "-dn",
                    // Where key frames are far apart, one stands in for the next.
                    "-vf", $"fps={Columns * Rows * 1000}/{StripMs},{frame}{Shape(stream, 320 * 180, "bilinear")},tile={Columns}x{Rows}",
                    .. Still(74),
                ];
            case SceneKind.Still:
                return
                [
                    "-ss", Number(at + Melt), "-i", Source(video), "-an", "-sn", "-dn",
                    "-vf", $"{frame}{Shape(stream, 1280 * 720, "lanczos")}", .. Still(82),
                ];
            default:
                var draft = piece.Kind == SceneKind.Draft;
                var rate = draft ? 12 : Rate(stream);
                // Grain would weigh more than the picture, and nobody misses it.
                var shape = draft ? Shape(stream, 640 * 360, "bilinear") + ",hqdn3d=1.5:1:4:4" : Shape(stream, 1280 * 720, "lanczos") + ",hqdn3d=2:1.5:5:5";
                return
                [
                    "-ss", Number(at), "-t", Number(Seconds + Melt), "-i", Source(video), "-an", "-sn", "-dn",
                    "-filter_complex",
                    $"[0:v:0]{Interlaced(stream)}fps={Number(rate)},{frame}{shape},split[a][b];"
                    + $"[b]trim=end={Number(Melt)},setpts=PTS-STARTPTS[head];"
                    + $"[a]trim=start={Number(Melt)},setpts=PTS-STARTPTS[body];"
                    + $"[body][head]xfade=duration={Number(Melt)}:offset={Number(Seconds - Melt)},format=yuv420p[scene]",
                    // Not libwebp_anim: it saves on what hardly changes between two
                    // pictures, which leaves blocks in walls and skies.
                    "-map", "[scene]", "-c:v", "libwebp", "-preset", "photo", "-quality", draft ? "52" : "60",
                    "-compression_level", draft ? "1" : "4", "-loop", "0", "-f", "webp",
                ];
        }
    }

    private static string[] Still(int quality) =>
        ["-frames:v", "1", "-c:v", "libwebp", "-quality", Number(quality), "-f", "webp"];

    /// <summary>Pictures from all along the film, in one. They are taken a few at a time.</summary>
    private async Task Overview(Video video, string frame, string made)
    {
        const int Count = Columns * Rows;
        var parts = new List<string>();
        try
        {
            for (var first = 0; first < Count; first += AtOnce)
            {
                var part = $"{made}.{first}";
                parts.Add(part);
                await Run(
                    [
                        .. Glimpses(video, Count, first, $"{frame}{Shape(video.GetDefaultVideoStream(), 320 * 180, "bilinear")}", "setpts=N/TB"),
                        // Each of them, whatever their times say.
                        "-fps_mode", "passthrough", "-c:v", "ffv1", "-f", "nut", "-y", part,
                    ],
                    TimeSpan.FromMinutes(1)).ConfigureAwait(false);
            }

            var names = string.Concat(parts.Select((_, i) => $"[{i}:v:0]"));
            await Run(
                [
                    .. parts.SelectMany(part => new[] { "-f", "nut", "-i", "file:" + part }),
                    "-filter_complex", $"{names}concat=n={parts.Count}:v=1,tile={Columns}x{Rows}[all]", "-map", "[all]", .. Still(78), "-y", made,
                ],
                TimeSpan.FromMinutes(1)).ConfigureAwait(false);
        }
        finally
        {
            foreach (var part in parts)
            {
                File.Delete(part);
            }
        }
    }

    /// <summary>
    /// Single pictures from all along a film, <see cref="AtOnce"/> of the
    /// <paramref name="count"/> from <paramref name="first"/> on, put in a row
    /// and then through <paramref name="after"/>.
    /// </summary>
    private static List<string> Glimpses(Video video, int count, int first, string each, string after)
    {
        var arguments = new List<string>();
        var filters = string.Empty;
        var names = string.Empty;
        var length = TimeSpan.FromTicks(video.RunTimeTicks ?? 0).TotalSeconds;
        var those = Math.Min(AtOnce, count - first);
        for (var i = 0; i < those; i++)
        {
            arguments.AddRange(
                [
                    "-threads", "1", "-noaccurate_seek", "-skip_frame", "nokey",
                    "-ss", Number((first + i + 0.5) * length / count), "-t", "30", "-i", Source(video),
                ]);
            filters += $"[{i}:v:0]trim=end_frame=1,setpts=PTS-STARTPTS,{each}[p{i}];";
            names += $"[p{i}]";
        }

        return [.. arguments, "-an", "-sn", "-dn", "-filter_complex", $"{filters}{names}concat=n={those}:v=1,{after}[all]", "-map", "[all]"];
    }

    /// <summary>
    /// Makes a picture of at most <paramref name="most"/> pixels, in the colours
    /// of an ordinary screen and as WebP writes them down.
    /// </summary>
    private static string Shape(MediaStream? stream, int most, string how)
    {
        var share = $"min(1\\,sqrt({most}/(iw*sar*ih)))";
        var filters = $"scale=w=trunc(iw*sar*{share}/2)*2:h=trunc(ih*{share}/2)*2:flags={how},setsar=1,";
        if (stream?.VideoRange == VideoRange.HDR)
        {
            var transfer = stream.VideoRangeType is VideoRangeType.HLG or VideoRangeType.DOVIWithHLG ? "arib-std-b67" : "smpte2084";
            filters += $"setparams=color_primaries=bt2020:color_trc={transfer}:colorspace=bt2020nc,"
                + "tonemapx=tonemap=bt2390:desat=0:peak=100:t=bt709:m=bt709:p=bt709:format=yuv420p,";
        }

        return $"{filters}scale=out_color_matrix=bt601:out_range=tv,format=yuv420p";
    }

    private static string Interlaced(MediaStream? stream) => stream?.IsInterlaced == true ? "bwdif=mode=send_frame," : string.Empty;

    /// <summary>As the film runs. Of what runs at 50 or 60 every other picture.</summary>
    private static double Rate(MediaStream? stream)
    {
        double rate = stream?.RealFrameRate ?? stream?.AverageFrameRate ?? 24;
        while (rate > 31)
        {
            rate /= 2;
        }

        return rate < 10 ? 24 : rate;
    }

    /// <summary>
    /// Films in a frame of another shape carry black bars. A crop that leaves
    /// them out, with a comma behind it, or nothing. Looks all along the film:
    /// one dark scene says little.
    /// </summary>
    private async Task<string> FrameOf(Video video)
    {
        var key = FileOf(video, new ScenePiece(SceneKind.Overview, 0));
        var known = _frames.GetOrAdd(key, _ => Look());
        try
        {
            return await known.ConfigureAwait(false);
        }
        catch
        {
            _frames.TryRemove(key, out _);
            throw;
        }

        async Task<string> Look()
        {
            const int Count = 8;
            int left = int.MaxValue, top = int.MaxValue, right = 0, bottom = 0;
            for (var first = 0; first < Count; first += AtOnce)
            {
                var said = await Run(
                    [.. Glimpses(video, Count, first, "setsar=1", "cropdetect=limit=0.1:round=2:skip=0:reset=0"), "-f", "null", "-"],
                    TimeSpan.FromMinutes(1),
                    "info").ConfigureAwait(false);
                if (Crop().Matches(said).LastOrDefault() is { } crop)
                {
                    int Part(int i) => int.Parse(crop.Groups[i].Value, CultureInfo.InvariantCulture);
                    left = Math.Min(left, Part(3));
                    top = Math.Min(top, Part(4));
                    right = Math.Max(right, Part(3) + Part(1));
                    bottom = Math.Max(bottom, Part(4) + Part(2));
                }
            }

            var stream = video.GetDefaultVideoStream();
            var (width, height) = (right - left, bottom - top);
            // A film that is nearly all black tells nothing.
            return right == 0 || width < stream?.Width / 2 || height < stream?.Height / 2
                ? string.Empty
                : $"crop={width}:{height}:{left}:{top},";
        }
    }

    [GeneratedRegex(@"crop=(\d+):(\d+):(\d+):(\d+)")]
    private static partial Regex Crop();

    private static string Source(Video video) => "file:" + video.Path;

    private static string Number(double value) => value.ToString("0.####", CultureInfo.InvariantCulture);

    /// <summary>Answers with what it had to say. Throws when it did not work out.</summary>
    private async Task<string> Run(IReadOnlyList<string> arguments, TimeSpan limit, string level = "error")
    {
        var start = new ProcessStartInfo(encoder.EncoderPath)
        {
            RedirectStandardError = true,
            UseShellExecute = false,
            CreateNoWindow = true,
        };
        foreach (var argument in new[] { "-hide_banner", "-nostdin", "-nostats", "-v", level }.Concat(arguments))
        {
            start.ArgumentList.Add(argument);
        }

        using var process = Process.Start(start) ?? throw new InvalidOperationException("ffmpeg did not start");
        try
        {
            // Whoever is watching something comes first.
            process.PriorityClass = ProcessPriorityClass.BelowNormal;
        }
        catch (Exception e) when (e is InvalidOperationException or System.ComponentModel.Win32Exception)
        {
            // It is over already, or may not.
        }

        using var clock = new CancellationTokenSource(limit);
        try
        {
            var said = await process.StandardError.ReadToEndAsync(clock.Token).ConfigureAwait(false);
            await process.WaitForExitAsync(clock.Token).ConfigureAwait(false);
            return process.ExitCode == 0
                ? said
                : throw new InvalidOperationException($"ffmpeg ended with {process.ExitCode}: {said[..Math.Min(said.Length, 600)]}");
        }
        catch (OperationCanceledException)
        {
            process.Kill(true);
            throw new TimeoutException($"ffmpeg took longer than {limit}");
        }
    }

    /// <summary>
    /// Clears what was only looked at while someone chose, and past
    /// <see cref="MostBytes"/> what nobody has looked at for the longest.
    /// </summary>
    private void Tidy()
    {
        var now = DateTime.UtcNow;
        if (now - _tidiedAt < TimeSpan.FromMinutes(10))
        {
            return;
        }

        _tidiedAt = now;
        var files = new DirectoryInfo(_folder).GetFiles("*.webp", SearchOption.AllDirectories).OrderByDescending(f => f.LastWriteTimeUtc).ToList();
        var total = 0L;
        foreach (var file in files)
        {
            total += file.Length;
            var isPassing = !file.Name.StartsWith("loop-", StringComparison.Ordinal) && !file.Name.StartsWith("still-", StringComparison.Ordinal);
            if (total > MostBytes || (isPassing && now - file.LastWriteTimeUtc > PassingFor))
            {
                file.Delete();
            }
        }

        foreach (var folder in new DirectoryInfo(_folder).GetDirectories().Where(f => !f.EnumerateFileSystemInfos().Any()))
        {
            folder.Delete();
        }
    }

    private sealed class Job(Func<Task> work)
    {
        public Lazy<Task> Work { get; } = new(() => Task.Run(work));

        public DateTime AskedAt { get; set; } = DateTime.UtcNow;
    }
}

public enum SceneState
{
    Making,
    Ready,
    Failed,
}

public enum SceneKind
{
    /// <summary>Pictures from all along the film, to find a part of it.</summary>
    Overview,

    /// <summary>Pictures from one minute of it, to find a moment.</summary>
    Near,

    /// <summary>How a scene begins.</summary>
    Still,

    /// <summary>The scene, small and quickly made, to choose by.</summary>
    Draft,

    /// <summary>The scene as it stands on a page.</summary>
    Loop,
}

/// <param name="AtMs">Where in the film it begins.</param>
public readonly record struct ScenePiece(SceneKind Kind, long AtMs)
{
    /// <summary>From its name in an address, such as <c>loop-61250</c>.</summary>
    public static ScenePiece? Parse(string text)
    {
        var parts = text.Split('-');
        var kind = parts[0] switch
        {
            "overview" => SceneKind.Overview,
            "near" => SceneKind.Near,
            "still" => SceneKind.Still,
            "draft" => SceneKind.Draft,
            "loop" => SceneKind.Loop,
            _ => (SceneKind?)null,
        };
        if (kind is not { } known || parts.Length != (known == SceneKind.Overview ? 1 : 2))
        {
            return null;
        }

        return known == SceneKind.Overview
            ? new ScenePiece(known, 0)
            : long.TryParse(parts[1], NumberStyles.None, CultureInfo.InvariantCulture, out var at) ? new ScenePiece(known, at) : null;
    }

    public bool FitsIn(Video video) =>
        AtMs <= TimeSpan.FromTicks(video.RunTimeTicks ?? 0).TotalMilliseconds - (Kind is SceneKind.Overview or SceneKind.Near ? 1000 : (SceneCutter.Seconds + 1) * 1000);

    public override string ToString() => Kind == SceneKind.Overview
        ? "overview"
        : string.Create(CultureInfo.InvariantCulture, $"{Kind.ToString().ToLowerInvariant()}-{AtMs}");
}
