import 'package:flutter/foundation.dart';

import 'media_item.dart';
import 'media_version.dart';

/// A series someone is in the middle of, with the episodes in front of them.
@immutable
class SeriesAhead {
  const SeriesAhead({required this.id, required this.title, required this.episodes});

  final String id;
  final String title;

  /// In the order they are watched, from the one under way or next on.
  final List<MediaItem> episodes;
}

/// A server that knows where the active profile stands in its series.
abstract interface class EpisodesAheadSource {
  /// The series watched since [since], latest first and at most [mostSeries],
  /// each with at most [perSeries] episodes.
  Future<List<SeriesAhead>> fetchEpisodesAhead({
    required int perSeries,
    required int mostSeries,
    required DateTime since,
    Set<String> excludedLibraryIds = const {},
  });

  /// Which of [episodeIds] were watched to the end.
  Future<Set<String>> fetchFinished(List<String> episodeIds);
}

/// What an episode takes on the device.
extension EpisodeSize on MediaItem {
  /// Below this a smaller file is no longer a good trade for the space.
  static const _leastHeight = 700;
  static const _guess = 1 << 30;

  /// The version to take along: the smallest that still looks good.
  int get lightestVersion {
    final versions = mediaVersions ?? const <MediaVersion>[];
    var best = 0;
    int? least;
    for (final (index, version) in versions.indexed) {
      final bytes = version.bytes;
      if (bytes == null || (version.resolutionHeight ?? 0) < _leastHeight) continue;
      if (least == null || bytes < least) {
        least = bytes;
        best = index;
      }
    }
    return best;
  }

  /// Of [lightestVersion]. Estimated where the server does not say.
  int get bytesToTakeAlong {
    final version = mediaVersions?.elementAtOrNull(lightestVersion);
    if (version?.bytes case final bytes?) return bytes;
    final kbps = version?.bitrate;
    final length = durationMs;
    if (kbps == null || length == null || kbps <= 0 || length <= 0) return _guess;
    return kbps * length ~/ 8;
  }
}

extension on MediaVersion {
  int? get bytes {
    final sizes = parts.map((part) => part.sizeBytes).nonNulls;
    return sizes.isEmpty ? null : sizes.fold<int>(0, (sum, size) => sum + size);
  }
}
