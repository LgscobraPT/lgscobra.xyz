import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/keyframe_index.dart';

const _s = Duration(seconds: 1);

/// An EBML element with an eight byte size.
List<int> _element(int id, List<int> content) {
  final idBytes = [
    for (var shift = 24; shift >= 0; shift -= 8)
      if (id >> shift != 0) (id >> shift) & 0xFF,
  ];
  return [...idBytes, 0x01, ..._be(content.length, 7), ...content];
}

List<int> _be(int value, int bytes) => [for (var i = bytes - 1; i >= 0; i--) (value >> (8 * i)) & 0xFF];

List<int> _box(String type, List<int> content) => [..._be(content.length + 8, 4), ...type.codeUnits, ...content];

/// Track 1 is sound, track 2 the picture. The cues sit behind the film, as
/// they do in most files.
Uint8List _matroska(List<int> keyframesMs, {int filmBytes = 300000, int attachmentBytes = 0}) {
  final info = _element(0x1549A966, _element(0x2AD7B1, _be(1000000, 3)));
  final tracks = _element(0x1654AE6B, [
    ..._element(0xAE, [
      ..._element(0xD7, [1]),
      ..._element(0x83, [2]),
    ]),
    ..._element(0xAE, [
      ..._element(0xD7, [2]),
      ..._element(0x83, [1]),
    ]),
  ]);
  final attachments = attachmentBytes == 0 ? <int>[] : _element(0x1941A469, List.filled(attachmentBytes, 0));
  final cluster = _element(0x1F43B675, List.filled(filmBytes, 7));
  List<int> cue(int time, int track) => _element(0xBB, [
    ..._element(0xB3, _be(time, 4)),
    ..._element(0xB7, _element(0xF7, [track])),
  ]);
  final cues = _element(0x1C53BB6B, [
    for (final time in keyframesMs) ...[...cue(time, 2), ...cue(time + 500, 1)],
  ]);
  List<int> seekHead(int cuesAt) => _element(
    0x114D9B74,
    _element(0x4DBB, [..._element(0x53AB, _be(0x1C53BB6B, 4)), ..._element(0x53AC, _be(cuesAt, 6))]),
  );
  final before = [...attachments, ...info, ...tracks];
  final cuesAt = seekHead(0).length + before.length + cluster.length;
  return Uint8List.fromList([
    ..._element(0x1A45DFA3, _element(0x4282, 'matroska'.codeUnits)),
    ..._element(0x18538067, [...seekHead(cuesAt), ...before, ...cluster, ...cues]),
  ]);
}

/// 25 pictures a second in a timescale of 1000, sound first.
Uint8List _mp4(List<int> keyframeSamples, {required bool indexFirst}) {
  List<int> track(String handler, List<int> tables) => _box('trak', [
    ..._box('tkhd', List.filled(84, 0)),
    ..._box('mdia', [
      ..._box('mdhd', [..._be(0, 12), ..._be(1000, 4), ..._be(0, 8)]),
      ..._box('hdlr', [..._be(0, 8), ...handler.codeUnits, ..._be(0, 12)]),
      ..._box('minf', _box('stbl', tables)),
    ]),
  ]);
  final moov = _box('moov', [
    ..._box('mvhd', List.filled(100, 0)),
    ...track('soun', _box('stts', [..._be(0, 4), ..._be(1, 4), ..._be(9000, 4), ..._be(20, 4)])),
    ...track('vide', [
      ..._box('stsd', List.filled(120, 0)),
      // Two runs of the same pace, as some writers make them.
      ..._box('stts', [..._be(0, 4), ..._be(2, 4), ..._be(100, 4), ..._be(40, 4), ..._be(9900, 4), ..._be(40, 4)]),
      ..._box('stss', [
        ..._be(0, 4),
        ..._be(keyframeSamples.length, 4),
        for (final sample in keyframeSamples) ..._be(sample, 4),
      ]),
    ]),
  ]);
  final film = _box('mdat', List.filled(300000, 7));
  final type = _box('ftyp', 'isom'.codeUnits);
  return Uint8List.fromList([...type, if (indexFirst) ...moov, ...film, if (!indexFirst) ...moov]);
}

Future<KeyframeIndex?> _read(Uint8List file, {List<(int, int)>? reads}) => KeyframeIndex.read((offset, length) async {
  reads?.add((offset, length));
  if (offset >= file.length) return Uint8List(0);
  return Uint8List.sublistView(file, offset, min(offset + length, file.length));
});

Duration _aim(
  KeyframeIndex index,
  double seconds, {
  double? from,
  bool loaded = false,
  bool heavy = false,
  Duration reach = KeyframeIndex.defaultReach,
}) => index.aim(
  _s * seconds,
  from: from == null ? null : _s * from,
  isLoaded: (_, _) => loaded,
  heavy: heavy,
  reach: reach,
);

void main() {
  group('reading', () {
    test('finds the pictures of a Matroska file in a few small reads', () async {
      final reads = <(int, int)>[];
      final index = await _read(_matroska([0, 10010, 20020]), reads: reads);
      expect(index!.length, 3);
      expect(_aim(index, 13), const Duration(milliseconds: 10014));
      expect(reads.length, lessThanOrEqualTo(3));
    });

    test('looks past large attachments', () async {
      final index = await _read(_matroska([0, 8000], attachmentBytes: 200000));
      expect(index!.length, 2);
    });

    for (final indexFirst in [true, false]) {
      test('reads an MP4 file with its index ${indexFirst ? 'first' : 'last'}', () async {
        final index = await _read(_mp4([1, 101, 251], indexFirst: indexFirst));
        expect(index!.length, 3);
        // Sample 251 is shown at 10 s.
        expect(_aim(index, 12), const Duration(milliseconds: 10150));
      });
    }

    test('gives up on other and on damaged files', () async {
      final film = _matroska([0, 10000]);
      expect(await _read(Uint8List(0)), isNull);
      expect(await _read(Uint8List.fromList(List.filled(5000, 0x47))), isNull);
      expect(await _read(Uint8List.sublistView(film, 0, film.length - 40)), isNull);
      expect(await _read(_matroska([])), isNull);
      for (var end = 0; end < 400; end++) {
        expect(await _read(Uint8List.sublistView(film, 0, end)), isNull);
      }
    });
  });

  group('aiming', () {
    final index = KeyframeIndex([0, 10000, 20000, 30000], margin: const Duration(milliseconds: 4));
    const onTen = Duration(milliseconds: 10004);
    const onTwenty = Duration(milliseconds: 20004);

    test('goes to the nearest keyframe when the way there is long', () {
      expect(_aim(index, 14), onTen);
      expect(_aim(index, 16), onTwenty);
    });

    test('keeps a target that is quick to reach', () {
      expect(_aim(index, 10.4), _s * 10.4);
      // Already downloaded: only decoding is left.
      expect(_aim(index, 13.5, loaded: true), _s * 13.5);
      expect(_aim(index, 13.5, loaded: true, heavy: true), onTen);
    });

    test('aiming again changes nothing', () {
      expect(_aim(index, _aim(index, 14).inMilliseconds / 1000), onTen);
    });

    test('a step always moves on', () {
      // The nearest keyframe is where the step started.
      expect(_aim(index, 14, from: 10), _s * 14);
      expect(_aim(index, 15.5, from: 5.5), onTwenty);
      expect(_aim(index, 6, from: 16), onTen);
    });

    test('a precise target is left by little only', () {
      const reach = Duration(milliseconds: 1500);
      expect(_aim(index, 14, reach: reach), _s * 14);
      expect(_aim(index, 19, reach: reach), onTwenty);
    });

    test('keeps a target without a keyframe near', () {
      expect(_aim(index, 47), _s * 47);
      expect(KeyframeIndex([5000]).aim(_s * 2, isLoaded: (_, _) => false), _s * 2);
    });
  });
}
