import 'dart:async';
import 'dart:typed_data';
import 'dart:ui';

import 'package:cached_network_image_ce/cached_network_image.dart' show FileInfo;

import '../media/media_source_info.dart';
import 'device_performance.dart';
import 'image_cache_service.dart';
import 'jellyfin_client.dart';
import 'scrub_preview_source.dart';
import 'trickplay_sheets.dart';

/// Hands out the sprite sheet at a URL, kept under a name. Production keeps
/// them with the other pictures of the server ([PlexImageCacheManager]); tests
/// avoid path_provider.
typedef TrickplaySheetFetcher = Future<Uint8List> Function(String url, String name);

Future<Uint8List> _fetchSheet(String url, String name) async {
  final file = await PlexImageCacheManager.instance
      .getFileStream(url, key: name)
      .firstWhere((response) => response is FileInfo);
  return (file as FileInfo).file.readAsBytes();
}

/// Jellyfin sprite-sheet scrub thumbnails. Picks the best width from the
/// per-source manifest at construction, then computes
/// `(thumbnailIndex → sheetIndex, tileX, tileY)` on each [getFrame] call.
///
/// [TrickplaySheets] decides when a sheet is downloaded.
class JellyfinTrickplayService implements ScrubPreviewSource {
  final JellyfinClient _client;
  final String _itemId;
  final String? _mediaSourceId;
  final TrickplayInfo _info;
  final TrickplaySheetFetcher _fetch;

  late final TrickplaySheets _sheets = TrickplaySheets(
    count: _tilesPerSheet <= 0 ? 0 : (_info.thumbnailCount / _tilesPerSheet).ceil(),
    fetch: (sheet) => _fetch(sheetUrlFor(sheet), _nameOf(sheet)),
  );

  /// The sheets looked at last. Decoded, one takes up to 23 MB, which would
  /// push the posters out of memory if all of them stayed.
  final List<TrickplaySheetImage> _decoded = [];

  bool _disposed = false;

  JellyfinTrickplayService._({
    required this._client,
    required this._itemId,
    required this._mediaSourceId,
    required this._info,
    required this._fetch,
  });

  /// Picks the best width from [manifest] (smallest >= [targetWidth],
  /// largest available otherwise). Returns `null` when [manifest] is empty.
  static JellyfinTrickplayService? create({
    required JellyfinClient client,
    required String itemId,
    required String? mediaSourceId,
    required Map<int, TrickplayInfo> manifest,
    int targetWidth = 320,
    TrickplaySheetFetcher fetchSheet = _fetchSheet,
  }) {
    if (manifest.isEmpty) return null;
    final widths = manifest.keys.toList()..sort();
    final preferred = widths.firstWhere((w) => w >= targetWidth, orElse: () => widths.last);
    final info = manifest[preferred];
    if (info == null) return null;
    return JellyfinTrickplayService._(
      client: client,
      itemId: itemId,
      mediaSourceId: mediaSourceId,
      info: info,
      fetch: fetchSheet,
    );
  }

  int get _tilesPerSheet => _info.tileWidth * _info.tileHeight;

  /// A film never notices a sheet of this size. Jellyfin makes them up to ten
  /// times as large, unless it is told otherwise.
  static const int _light = 350 * 1024;

  bool _mayLoad(bool lineIsFree) {
    // What the server tells about the largest one.
    final bytes = _info.bandwidth / 8 * _info.interval / 1000 * _tilesPerSheet;
    return lineIsFree || (bytes > 0 && bytes <= _light);
  }

  /// Pure math helper exposed for unit tests: maps a timestamp to the
  /// sheet index, tile coordinates within the sheet, and the sheet's full
  /// row/column count. Returns `null` only when the manifest is degenerate.
  TrickplayTileLocation? tileLocationFor(Duration time) {
    if (_disposed) return null;
    final info = _info;
    if (info.thumbnailCount <= 0 || info.interval <= 0) return null;

    final rawIndex = time.inMilliseconds ~/ info.interval;
    final thumbnailIndex = rawIndex.clamp(0, info.thumbnailCount - 1);
    final tilesPerSheet = _tilesPerSheet;
    if (tilesPerSheet <= 0) return null;
    final sheetIndex = thumbnailIndex ~/ tilesPerSheet;
    final tileInSheet = thumbnailIndex - sheetIndex * tilesPerSheet;
    final tileColumn = tileInSheet % info.tileWidth;
    final tileRow = tileInSheet ~/ info.tileWidth;

    return TrickplayTileLocation(
      sheetIndex: sheetIndex,
      tileColumn: tileColumn,
      tileRow: tileRow,
      sheetColumns: info.tileWidth,
      sheetRows: info.tileHeight,
      sourceTileSize: Size(info.width.toDouble(), info.height.toDouble()),
    );
  }

  /// Sheet URL for [sheetIndex] using the chosen width and source id.
  /// Exposed for tests; production callers use [getFrame].
  String sheetUrlFor(int sheetIndex) =>
      _client.buildTrickplayTileUrl(_itemId, _info.width, sheetIndex, mediaSourceId: _mediaSourceId);

  /// A server that makes its sheets anew, with other settings, serves them at
  /// the same URL. An old one cut up in the new way would show parts of
  /// several pictures at once.
  String _nameOf(int sheet) => [
    'trickplay',
    _itemId,
    _mediaSourceId,
    _info.width,
    '${_info.tileWidth}x${_info.tileHeight}',
    _info.thumbnailCount,
    _info.interval,
    _info.bandwidth,
    sheet,
  ].join('/');

  @override
  bool get isAvailable => !_disposed && _info.thumbnailCount > 0;

  @override
  ScrubFrame? getFrame(Duration time, {bool lineIsFree = true}) {
    final loc = tileLocationFor(time);
    if (loc == null) return null;
    _sheets.look(loc.sheetIndex, mayLoad: _mayLoad(lineIsFree));
    return _frameOn(_imageOf(loc.sheetIndex), loc);
  }

  static ScrubFrame _frameOn(TrickplaySheetImage sheet, TrickplayTileLocation loc) => SheetScrubFrame(
    sheet: sheet,
    tileColumn: loc.tileColumn,
    tileRow: loc.tileRow,
    sheetColumns: loc.sheetColumns,
    sheetRows: loc.sheetRows,
    sourceTileSize: loc.sourceTileSize,
  );

  @override
  Duration? get step => isAvailable && _info.interval > 0 ? Duration(milliseconds: _info.interval) : null;

  @override
  ScrubFrame? frameAt(Duration time) {
    final loc = tileLocationFor(time);
    return loc == null ? null : _frameOn(TrickplaySheetImage(_sheets, loc.sheetIndex), loc);
  }

  @override
  void bring(List<Duration> times) => _sheets.lookAtAll({for (final time in times) ?tileLocationFor(time)?.sheetIndex});

  TrickplaySheetImage _imageOf(int sheetIndex) {
    if (_decoded.isNotEmpty && _decoded.last.sheet == sheetIndex) return _decoded.last;
    final image = TrickplaySheetImage(_sheets, sheetIndex);
    _decoded
      ..remove(image)
      ..add(image);
    // One that is still on its way stays: it is what somebody waits for.
    final most = DevicePerformance.isReduced ? 1 : 3;
    for (final old in [..._decoded]) {
      if (_decoded.length <= most) break;
      if (!_sheets.isHere(old.sheet)) continue;
      _decoded.remove(old);
      unawaited(old.evict());
    }
    return image;
  }

  @override
  Future<bool> loadAhead(Duration near, {bool lineIsFree = true}) async {
    final sheet = tileLocationFor(near)?.sheetIndex;
    if (sheet == null) return false;
    return !_mayLoad(lineIsFree) || await _sheets.loadAhead(sheet);
  }

  @override
  void dispose() {
    _disposed = true;
    _sheets.dispose();
    for (final image in _decoded) {
      unawaited(image.evict());
    }
    _decoded.clear();
  }
}

/// Pure data: which sheet to fetch, which tile within it to display, the
/// sheet's row/column count, and the source tile's pixel dimensions for
/// aspect-correct scaling at render time. Returned by
/// [JellyfinTrickplayService.tileLocationFor] for unit tests.
class TrickplayTileLocation {
  final int sheetIndex;
  final int tileColumn;
  final int tileRow;
  final int sheetColumns;
  final int sheetRows;
  final Size sourceTileSize;
  const TrickplayTileLocation({
    required this.sheetIndex,
    required this.tileColumn,
    required this.tileRow,
    required this.sheetColumns,
    required this.sheetRows,
    required this.sourceTileSize,
  });
}
