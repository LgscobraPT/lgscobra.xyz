import 'dart:ui' show Rect, Size;

import 'package:flutter/foundation.dart' show Uint8List;
import 'package:flutter/painting.dart' show ImageProvider, MemoryImage;

import '../media/media_part_timeline.dart';
import '../media/media_source_info.dart';

/// One picture for the timeline, produced by a [ScrubPreviewSource] for a
/// given timestamp.
///
/// Plex's BIF returns standalone JPEG bytes per timestamp.
/// Jellyfin's Trickplay returns a sprite-sheet URL plus the row/column of
/// the right tile. The preview sizes itself to [aspectRatio] so the frame
/// renders without letterboxing or cropping.
sealed class ScrubFrame {
  const ScrubFrame();

  /// Where the picture comes from. Two frames of one sheet have equal ones.
  ImageProvider get image;

  /// The part of [image] to show, in shares of it (0 to 1).
  Rect get part;

  /// Width / height of [part].
  double get aspectRatio;
}

/// Plex BIF: standalone JPEG bytes.
class BytesScrubFrame extends ScrubFrame {
  final Uint8List bytes;
  @override
  final double aspectRatio;
  const BytesScrubFrame(this.bytes, {this.aspectRatio = 16 / 9});

  @override
  ImageProvider get image => MemoryImage(bytes);

  @override
  Rect get part => _whole;
}

/// Jellyfin Trickplay: a single sprite sheet plus the position of the tile
/// to display within it. Aspect comes from [sourceTileSize].
class SheetScrubFrame extends ScrubFrame {
  final ImageProvider sheet;
  final int tileColumn;
  final int tileRow;
  final int sheetColumns;
  final int sheetRows;
  final Size sourceTileSize;
  const SheetScrubFrame({
    required this.sheet,
    required this.tileColumn,
    required this.tileRow,
    required this.sheetColumns,
    required this.sheetRows,
    required this.sourceTileSize,
  });

  @override
  ImageProvider get image => sheet;

  @override
  Rect get part => Rect.fromLTWH(tileColumn / sheetColumns, tileRow / sheetRows, 1 / sheetColumns, 1 / sheetRows);

  @override
  double get aspectRatio => sourceTileSize.width / sourceTileSize.height;
}

const Rect _whole = Rect.fromLTWH(0, 0, 1, 1);

/// Backend-neutral source of [ScrubFrame]s for the timeline.
/// Plex implements via BIF bytes; Jellyfin via Trickplay sheet crops.
abstract class ScrubPreviewSource {
  bool get isAvailable;

  /// The picture of [time]. Without [lineIsFree] the film needs the connection
  /// for itself, and nothing large may be downloaded now.
  ScrubFrame? getFrame(Duration time, {bool lineIsFree = true});

  /// The time from one picture to the next. Null where they can't be looked at
  /// side by side.
  Duration? get step;

  /// The picture of [time] for somebody who looks at many at once. Unlike
  /// [getFrame] it doesn't bring anything: [bring] does.
  ScrubFrame? frameAt(Duration time);

  /// The pictures of [times] are looked at together, the first one the most:
  /// brings what is missing of them in that order. None ends it.
  void bring(List<Duration> times);

  /// Brings some more of the pictures closest to [near] to this device, for
  /// when somebody looks at them, with [lineIsFree] as above. False once there
  /// is nothing left to bring.
  Future<bool> loadAhead(Duration near, {bool lineIsFree = true});
  void dispose();
}

/// Whether a scrub preview built for [loaded] also serves [current]: the
/// same file, the same stacked version (whose preview spans every file), or
/// on a backend without part ids (Jellyfin trickplay, Emby BIF) the same
/// media source, which is what that preview is built from.
bool scrubPreviewServes(MediaSourceInfo loaded, MediaSourceInfo? current) {
  if (current == null) return false;
  if (loaded.partId != null && loaded.partId == current.partId) return true;
  final sameSource = loaded.mediaSourceId != null && loaded.mediaSourceId == current.mediaSourceId;
  if (loaded.partTimeline != null) return current.partTimeline != null && sameSource;
  return loaded.partId == null && current.partId == null && sameSource;
}

/// Previews for an item stacked across several files: each file has its own
/// source on its own clock, and the timeline is the whole item's, so a time
/// is handed to the file that holds it, shifted onto that file's clock.
/// A file whose source failed to load shows no frames.
class StackedScrubPreviewSource implements ScrubPreviewSource {
  StackedScrubPreviewSource({required this.timeline, required List<ScrubPreviewSource?> sources})
    : assert(sources.length == timeline.parts.length),
      _sources = sources;

  final MediaPartTimeline timeline;
  final List<ScrubPreviewSource?> _sources;

  @override
  bool get isAvailable => _sources.any((source) => source?.isAvailable ?? false);

  @override
  ScrubFrame? getFrame(Duration time, {bool lineIsFree = true}) {
    final index = timeline.indexAt(time);
    return _sources[index]?.getFrame(time - timeline.parts[index].start, lineIsFree: lineIsFree);
  }

  /// Every file has to have its pictures, and as close together as the others.
  @override
  Duration? get step {
    final steps = {for (final source in _sources) source?.step};
    return steps.length == 1 ? steps.single : null;
  }

  @override
  ScrubFrame? frameAt(Duration time) {
    final index = timeline.indexAt(time);
    return _sources[index]?.frameAt(time - timeline.parts[index].start);
  }

  @override
  void bring(List<Duration> times) {
    final ofParts = <int, List<Duration>>{};
    for (final time in times) {
      final index = timeline.indexAt(time);
      (ofParts[index] ??= []).add(time - timeline.parts[index].start);
    }
    for (final (index, source) in _sources.indexed) {
      source?.bring(ofParts[index] ?? const []);
    }
  }

  /// The file at [near] first, then the ones after it, then the ones before.
  @override
  Future<bool> loadAhead(Duration near, {bool lineIsFree = true}) async {
    final first = timeline.indexAt(near);
    for (var step = 0; step < _sources.length; step++) {
      final index = (first + step) % _sources.length;
      final within = step == 0 ? near - timeline.parts[index].start : Duration.zero;
      if (await _sources[index]?.loadAhead(within, lineIsFree: lineIsFree) ?? false) return true;
    }
    return false;
  }

  @override
  void dispose() {
    for (final source in _sources) {
      source?.dispose();
    }
  }
}
