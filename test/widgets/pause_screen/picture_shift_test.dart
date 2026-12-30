import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/mpv/mpv.dart';
import 'package:plezy/widgets/video_controls/pause_screen/picture_shift.dart';

class _Player implements Player {
  final properties = <String, String>{
    'dwidth': '1920',
    'dheight': '804',
    'sub-use-margins': 'yes',
    'sub-scale-with-window': 'yes',
  };
  final writes = <String>[];
  bool broken = false;

  @override
  Future<String?> getProperty(String name) async => properties[name];

  @override
  Future<void> setProperty(String name, String value) async {
    writes.add(name);
    if (broken) throw StateError('gone');
    properties[name] = value;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Player player;
  late PictureShift shift;
  setUp(() => shift = PictureShift(player = _Player()));

  List<double> margins() => [
    for (final side in ['left', 'top', 'right', 'bottom']) double.parse(player.properties['video-margin-ratio-$side']!),
  ];

  test('knows the shape of the picture', () async {
    expect(await shift.aspect(), closeTo(1920 / 804, 0.0001));
    player.properties.remove('dwidth');
    expect(await shift.aspect(), isNull);
  });

  test('leaves the picture and its subtitles as it found them', () async {
    shift.moveTo(const Rect.fromLTRB(0.02, 0.1, 0.7, 0.8));
    await pumpEventQueue();
    expect(margins(), [0.02, 0.1, 0.3, 0.2]);
    expect(player.properties['sub-use-margins'], 'no');
    expect(player.properties['sub-scale-with-window'], 'no');

    shift.moveTo(PictureShift.whole);
    await pumpEventQueue();
    expect(margins(), [0, 0, 0, 0]);
    expect(player.properties['sub-use-margins'], 'yes');
    expect(player.properties['sub-scale-with-window'], 'yes');
  });

  test('keeps the subtitles inside a picture that stays', () async {
    shift.moveTo(PictureShift.whole, subtitlesInside: true);
    await pumpEventQueue();
    expect(player.writes, ['sub-use-margins', 'sub-scale-with-window']);
    expect(player.properties['sub-use-margins'], 'no');

    shift.moveTo(PictureShift.whole);
    await pumpEventQueue();
    expect(player.properties['sub-use-margins'], 'yes');
    expect(player.properties['sub-scale-with-window'], 'yes');
  });

  test('skips steps it has no time for', () async {
    for (var step = 1; step <= 50; step++) {
      shift.moveTo(Rect.fromLTRB(step / 100, 0, 1, 1));
    }
    await pumpEventQueue();
    expect(margins().first, 0.5);
    expect(player.writes.where((name) => name == 'video-margin-ratio-left'), hasLength(2));
  });

  test('writes nothing for a picture that stays', () async {
    shift.moveTo(PictureShift.whole);
    await pumpEventQueue();
    expect(player.writes, isEmpty);
  });

  test('a player that is gone does no harm', () async {
    player.broken = true;
    shift.moveTo(const Rect.fromLTRB(0.1, 0, 1, 1));
    await pumpEventQueue();
    player.broken = false;
    shift.moveTo(PictureShift.whole);
    await pumpEventQueue();
    expect(margins(), [0, 0, 0, 0]);
  });
}
