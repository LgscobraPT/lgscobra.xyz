import 'dart:math';
import 'dart:typed_data';

/// Reads [length] bytes of a file from [offset] on. Shorter at its end.
typedef ReadBytes = Future<Uint8List> Function(int offset, int length);

/// Decides where a jump to [target] goes: there, or to a spot close by that
/// shows its picture much sooner. A step counted from [from] always moves on,
/// and a [precise] target, such as the end of an intro, is left by a moment only.
/// Somebody who picked the [picture] that the server took at [target] goes to
/// what it shows.
typedef AimSeek = Duration Function(Duration target, {Duration? from, bool precise, bool picture});

/// Where the keyframes of a film are: the pictures that can be drawn on their
/// own.
///
/// To show any other moment the player has to fetch and decode everything from
/// the keyframe before it, up to ten seconds of film. A skip that lands on a
/// keyframe starts at once.
class KeyframeIndex {
  KeyframeIndex(this._timesMs, {this.margin = Duration.zero, List<int> offsets = const []})
    : _offsets = offsets.length == _timesMs.length ? offsets : const [];

  /// In order.
  final List<int> _timesMs;

  /// Where in the file each of them starts, or nothing when that is not known.
  final List<int> _offsets;

  /// Added when aiming at a keyframe, so that rounding never puts the aim just
  /// before it, which would cost the whole way from the keyframe before.
  final Duration margin;

  int get length => _timesMs.length;

  static const Duration defaultReach = Duration(seconds: 5);

  /// How much film before the target is quick to go through anyway, so that a
  /// skip stays exact: little when it has to be downloaded first.
  static const Duration _cheapToFetch = Duration(milliseconds: 500);
  static const Duration _cheapToDecode = Duration(seconds: 4);
  static const Duration _cheapToDecodeHeavy = Duration(seconds: 2);

  /// Where a jump to [target] should go: [target] itself when it is quick to
  /// reach or has no keyframe near, else the nearest keyframe.
  ///
  /// Never further off than [reach]. A step counted from [from] is never off by
  /// more than half of itself either, so that it always moves on. [isLoaded]
  /// tells whether a stretch is already downloaded, and [heavy] whether the
  /// picture is slow to decode.
  Duration aim(
    Duration target, {
    required bool Function(Duration start, Duration end) isLoaded,
    bool heavy = false,
    Duration? from,
    Duration reach = defaultReach,
  }) {
    final next = _firstAfter(target.inMilliseconds);
    if (next == 0) return target;
    final before = Duration(milliseconds: _timesMs[next - 1]);
    final cheap = !isLoaded(before, target)
        ? _cheapToFetch
        : heavy
        ? _cheapToDecodeHeavy
        : _cheapToDecode;
    if (target - before <= cheap) return target;

    final after = next < _timesMs.length ? Duration(milliseconds: _timesMs[next]) : null;
    final nearest = after != null && after - target < target - before ? after : before;
    final allowed = from == null
        ? reach.inMilliseconds
        : min(reach.inMilliseconds, (target - from).inMilliseconds.abs() ~/ 2);
    return (nearest - target).inMilliseconds.abs() <= allowed ? nearest + margin : target;
  }

  /// The keyframe before [target], which is the last one that a picture of the
  /// film taken at [target] can show. [target] itself when that is further back
  /// than [reach].
  Duration before(Duration target, {required Duration reach}) {
    final next = _firstAfter(target.inMilliseconds);
    if (next == 0) return target;
    final before = Duration(milliseconds: _timesMs[next - 1]);
    return target - before > reach ? target : before + margin;
  }

  /// The part of the file that the player needs to show the picture at [target]
  /// and to go on from there. Null when that can't be told.
  ({int offset, int length})? stretchFor(Duration target) {
    if (_offsets.length < 2) return null;
    final at = max(0, _firstAfter(target.inMilliseconds) - 1);
    // How much of the film a second takes around here.
    final (from, to) = at + 1 < _offsets.length ? (at, at + 1) : (at - 1, at);
    final bytes = _offsets[to] - _offsets[from];
    final time = _timesMs[to] - _timesMs[from];
    if (bytes <= 0 || time <= 0) return null;
    final needed = max(0, target.inMilliseconds - _timesMs[at]) + _toGetGoing.inMilliseconds;
    return (offset: _offsets[at], length: min(_largestStretch, bytes * needed ~/ time + _smallestStretch));
  }

  static const Duration _toGetGoing = Duration(milliseconds: 1200);
  static const int _smallestStretch = 256 * 1024;
  static const int _largestStretch = 8 * 1024 * 1024;

  int _firstAfter(int ms) {
    var low = 0;
    var high = _timesMs.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (_timesMs[middle] <= ms) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    return low;
  }

  /// Reads the index out of a Matroska or MP4 file with a few small reads. Null
  /// for any other file, and for one that has no index.
  ///
  /// The index of an MP4 file is large, so [beforeLarge] is waited for first.
  static Future<KeyframeIndex?> read(ReadBytes source, {Future<void> Function()? beforeLarge}) async {
    final file = _Window(source);
    final head = await file.at(0, 12);
    if (head.length < 12) return null;
    if (head.buffer.asByteData(head.offsetInBytes).getUint32(0) == _ebml) return _readMatroska(file);
    if (_ascii(head, 4) == 'ftyp') {
      await beforeLarge?.call();
      return _readMp4(file);
    }
    return null;
  }
}

/// More than any index needs; a damaged file must not ask for gigabytes.
const int _maxIndexBytes = 16 * 1024 * 1024;

/// Keeps the last stretch read, because the parts of an index sit together.
class _Window {
  _Window(this._read);

  static const int _size = 64 * 1024;

  final ReadBytes _read;
  int _start = 0;
  Uint8List _bytes = Uint8List(0);

  Future<Uint8List> at(int offset, int length) async {
    if (offset < _start || offset + length > _start + _bytes.length) {
      _bytes = await _read(offset, max(length, _size));
      _start = offset;
    }
    final from = offset - _start;
    return Uint8List.sublistView(_bytes, from, min(from + length, _bytes.length));
  }
}

// Matroska: a tree of elements, each an id, a size and its content.

const int _ebml = 0x1A45DFA3;
const int _segment = 0x18538067;
const int _seekHead = 0x114D9B74;
const int _seekEntry = 0x4DBB;
const int _seekId = 0x53AB;
const int _seekPosition = 0x53AC;
const int _info = 0x1549A966;
const int _timestampScale = 0x2AD7B1;
const int _tracks = 0x1654AE6B;
const int _trackEntry = 0xAE;
const int _trackNumber = 0xD7;
const int _trackType = 0x83;
const int _cluster = 0x1F43B675;
const int _cues = 0x1C53BB6B;
const int _cuePoint = 0xBB;
const int _cueTime = 0xB3;
const int _cueTrackPositions = 0xB7;
const int _cueTrack = 0xF7;
const int _cueCluster = 0xF1;

/// [size] is null for an element that does not know its own.
typedef _Element = ({int id, int start, int? size});

_Element? _elementAt(Uint8List bytes, int offset) {
  if (offset >= bytes.length || bytes[offset] == 0) return null;
  final idLength = 9 - bytes[offset].bitLength;
  if (idLength > 4 || offset + idLength >= bytes.length) return null;
  final id = _uint(bytes, offset, idLength);
  final sizeAt = offset + idLength;
  if (bytes[sizeAt] == 0) return null;
  final sizeLength = 9 - bytes[sizeAt].bitLength;
  if (sizeAt + sizeLength > bytes.length) return null;
  // The first set bit only tells how many bytes the size takes.
  final size = _uint(bytes, sizeAt, sizeLength) & ((1 << (7 * sizeLength)) - 1);
  final unknown = size == (1 << (7 * sizeLength)) - 1;
  return (id: id, start: sizeAt + sizeLength, size: unknown ? null : size);
}

int _uint(Uint8List bytes, int offset, int length) {
  var value = 0;
  for (var i = offset; i < offset + length; i++) {
    value = (value << 8) | bytes[i];
  }
  return value;
}

Iterable<({int id, Uint8List content})> _childrenOf(Uint8List bytes) sync* {
  var offset = 0;
  while (true) {
    final element = _elementAt(bytes, offset);
    final size = element?.size;
    if (element == null || size == null || element.start + size > bytes.length) return;
    offset = element.start + size;
    yield (id: element.id, content: Uint8List.sublistView(bytes, element.start, offset));
  }
}

extension on Iterable<({int id, Uint8List content})> {
  int? number(int id) {
    for (final child in this) {
      if (child.id == id && child.content.length <= 8) return _uint(child.content, 0, child.content.length);
    }
    return null;
  }
}

Future<KeyframeIndex?> _readMatroska(_Window file) async {
  const headerBytes = 12;
  final ebml = _elementAt(await file.at(0, headerBytes), 0);
  final ebmlSize = ebml?.size;
  if (ebml == null || ebmlSize == null) return null;
  final segmentAt = ebml.start + ebmlSize;
  final segment = _elementAt(await file.at(segmentAt, headerBytes), 0);
  if (segment == null || segment.id != _segment) return null;
  final base = segmentAt + segment.start;

  final found = <int, Uint8List>{};
  final positions = <int, int>{};

  /// Reads the element at [offset] if it is one of those wanted here, and
  /// tells where the next one starts.
  Future<int?> visit(int offset) async {
    final element = _elementAt(await file.at(offset, headerBytes), 0);
    final size = element?.size;
    if (element == null || size == null || element.id == _cluster) return null;
    final start = offset + element.start;
    if (const {_seekHead, _info, _tracks, _cues}.contains(element.id) && size <= _maxIndexBytes) {
      final content = await file.at(start, size);
      if (content.length < size) return null;
      if (element.id == _seekHead) {
        for (final entry in _childrenOf(content).where((child) => child.id == _seekEntry)) {
          final id = _childrenOf(entry.content).number(_seekId);
          final position = _childrenOf(entry.content).number(_seekPosition);
          if (id != null && position != null) positions.putIfAbsent(id, () => base + position);
        }
      } else {
        found.putIfAbsent(element.id, () => content);
      }
    }
    return start + size;
  }

  bool complete() => const [_info, _tracks, _cues].every(found.containsKey);

  // The parts in front of the film, then those the list of contents points at:
  // the index is mostly at the very end.
  int? offset = base;
  for (var i = 0; i < 16 && offset != null && !complete(); i++) {
    if (positions.isNotEmpty && found.containsKey(_info) && found.containsKey(_tracks)) break;
    offset = await visit(offset);
  }
  // A list of contents can point at a second one.
  for (final id in const [_seekHead, _info, _tracks, _cues]) {
    final position = positions[id];
    if (position != null && !found.containsKey(id)) await visit(position);
  }

  final tracks = found[_tracks];
  final cues = found[_cues];
  if (tracks == null || cues == null) return null;
  int? video;
  for (final track in _childrenOf(tracks).where((child) => child.id == _trackEntry)) {
    if (_childrenOf(track.content).number(_trackType) == 1) {
      video = _childrenOf(track.content).number(_trackNumber);
      break;
    }
  }
  if (video == null) return null;

  final info = found[_info];
  final scale = (info == null ? null : _childrenOf(info).number(_timestampScale)) ?? 1000000;
  final keyframes = <({int time, int? offset})>[];
  for (final point in _childrenOf(cues).where((child) => child.id == _cuePoint)) {
    final time = _childrenOf(point.content).number(_cueTime);
    if (time == null) continue;
    for (final place in _childrenOf(point.content).where((child) => child.id == _cueTrackPositions)) {
      if (_childrenOf(place.content).number(_cueTrack) != video) continue;
      final cluster = _childrenOf(place.content).number(_cueCluster);
      keyframes.add((time: (time * scale / 1e6).ceil(), offset: cluster == null ? null : base + cluster));
      break;
    }
  }
  if (keyframes.isEmpty) return null;
  keyframes.sort((a, b) => a.time.compareTo(b.time));
  return KeyframeIndex(
    [for (final keyframe in keyframes) keyframe.time],
    offsets: [for (final keyframe in keyframes) ?keyframe.offset],
    margin: const Duration(milliseconds: 4),
  );
}

// MP4: a tree of boxes, each a size, a four letter name and its content.

String _ascii(Uint8List bytes, int offset) => String.fromCharCodes(bytes, offset, offset + 4);

typedef _Box = ({String type, int start, int end});

Future<_Box?> _boxAt(_Window file, int offset, int end) async {
  if (offset + 8 > end) return null;
  final head = await file.at(offset, 16);
  if (head.length < 8) return null;
  var size = _uint(head, 0, 4);
  var start = offset + 8;
  if (size == 1) {
    if (head.length < 16) return null;
    size = _uint(head, 8, 8);
    start = offset + 16;
  } else if (size == 0) {
    size = end - offset;
  }
  if (offset + size < start) return null;
  return (type: _ascii(head, 4), start: start, end: offset + size);
}

Future<KeyframeIndex?> _readMp4(_Window file) async {
  Future<_Box?> find(String type, int start, int end) async {
    var offset = start;
    // Far more boxes than any file has side by side.
    for (var i = 0; i < 256; i++) {
      final box = await _boxAt(file, offset, end);
      if (box == null || box.type == type) return box;
      offset = box.end;
    }
    return null;
  }

  Future<_Box?> inside(_Box? box, String type) async => box == null ? null : find(type, box.start, box.end);

  // Behind the version and flags every one of these starts with.
  Future<ByteData?> content(_Box? box) async {
    if (box == null || box.end - box.start > _maxIndexBytes) return null;
    final bytes = await file.at(box.start, box.end - box.start);
    return bytes.length < box.end - box.start ? null : ByteData.sublistView(bytes);
  }

  const endless = 1 << 52;
  final moov = await find('moov', 0, endless);
  if (moov == null) return null;
  var track = await find('trak', moov.start, moov.end);
  while (track != null) {
    final media = await inside(track, 'mdia');
    final handler = await inside(media, 'hdlr');
    if (handler != null && _ascii(await file.at(handler.start, 12), 8) == 'vide') {
      final header = await content(await inside(media, 'mdhd'));
      final samples = await inside(await inside(media, 'minf'), 'stbl');
      final durations = await content(await inside(samples, 'stts'));
      final keyframes = await content(await inside(samples, 'stss'));
      if (header == null || durations == null || keyframes == null) return null;
      final timescale = header.getUint32(header.getUint8(0) == 1 ? 20 : 12);
      if (timescale == 0) return null;
      final times = _mp4Times(durations, keyframes, timescale);
      if (times.isEmpty) return null;
      final chunks = await content(await inside(samples, 'stsc'));
      final small = await content(await inside(samples, 'stco'));
      final large = small == null ? await content(await inside(samples, 'co64')) : null;
      return KeyframeIndex(
        times,
        offsets: chunks == null ? const [] : _mp4Offsets(chunks, small, large, keyframes),
        // The pictures of a file can be shown a few later than this says.
        margin: const Duration(milliseconds: 150),
      );
    }
    track = await find('trak', track.end, moov.end);
  }
  return null;
}

List<int> _mp4Times(ByteData durations, ByteData keyframes, int timescale) {
  final times = <int>[];
  final runs = min(durations.getUint32(4), (durations.lengthInBytes - 8) ~/ 8);
  final count = min(keyframes.getUint32(4), (keyframes.lengthInBytes - 8) ~/ 4);
  var run = 0;
  var firstOfRun = 1;
  var startOfRun = 0;
  for (var i = 0; i < count && run < runs; i++) {
    final sample = keyframes.getUint32(8 + i * 4);
    while (run < runs && sample >= firstOfRun + durations.getUint32(8 + run * 8)) {
      final samples = durations.getUint32(8 + run * 8);
      firstOfRun += samples;
      startOfRun += samples * durations.getUint32(12 + run * 8);
      run++;
    }
    if (run == runs) break;
    final time = startOfRun + (sample - firstOfRun) * durations.getUint32(12 + run * 8);
    times.add((time * 1000 / timescale).ceil());
  }
  return times;
}

/// Pictures lie in chunks, with chunks of sound in between. A keyframe is
/// taken to start one chunk early, because the sound that goes with it does.
List<int> _mp4Offsets(ByteData chunks, ByteData? small, ByteData? large, ByteData keyframes) {
  final places = small ?? large;
  if (places == null) return const [];
  final width = small == null ? 8 : 4;
  final chunkCount = min(places.getUint32(4), (places.lengthInBytes - 8) ~/ width);
  final runs = min(chunks.getUint32(4), (chunks.lengthInBytes - 8) ~/ 12);
  final count = min(keyframes.getUint32(4), (keyframes.lengthInBytes - 8) ~/ 4);
  final offsets = <int>[];
  var run = 0;
  // Both count from one.
  var firstSample = 1;
  for (var i = 0; i < count; i++) {
    final sample = keyframes.getUint32(8 + i * 4);
    while (run < runs) {
      final first = chunks.getUint32(8 + run * 12);
      final perChunk = chunks.getUint32(12 + run * 12);
      final end = run + 1 < runs ? chunks.getUint32(20 + run * 12) : chunkCount + 1;
      final inRun = (end - first) * perChunk;
      if (perChunk == 0 || inRun < 0) return const [];
      if (sample < firstSample + inRun) {
        final chunk = max(1, first + (sample - firstSample) ~/ perChunk - 1);
        final at = 8 + (chunk - 1) * width;
        offsets.add(small == null ? places.getUint64(at) : places.getUint32(at));
        break;
      }
      firstSample += inRun;
      run++;
    }
  }
  return offsets;
}
