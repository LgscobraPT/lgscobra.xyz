import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/mpv/mpv.dart';
import 'package:plezy/widgets/video_controls/subtitle_lift.dart';

class _Player implements Player {
  _Player(this.position);

  String? position;
  final writes = <String>[];

  @override
  Future<String?> getProperty(String name) async => name == 'sub-pos' ? position : null;

  @override
  Future<void> setProperty(String name, String value) async {
    expect(name, 'sub-pos');
    writes.add(position = value);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('subtitles rise with the buttons and return to where the viewer has them', () async {
    final player = _Player('95.000000');
    final lift = SubtitleLift(player)..keepFree(0.25);
    await pumpEventQueue();
    expect(player.position, '75.0');
    lift.keepFree(0);
    await pumpEventQueue();
    expect(player.position, '95.000000');
  });

  test('subtitles already above the buttons stay', () async {
    final player = _Player('40');
    SubtitleLift(player).keepFree(0.25);
    await pumpEventQueue();
    expect(player.position, '40');
  });

  test('quick changes end in the last one', () async {
    final player = _Player('100');
    SubtitleLift(player)
      ..keepFree(0.25)
      ..keepFree(0)
      ..keepFree(0.2)
      ..keepFree(0);
    await pumpEventQueue();
    expect(player.position, '100');
  });

  test('a player without the setting is left alone', () async {
    final player = _Player(null);
    SubtitleLift(player).keepFree(0.25);
    await pumpEventQueue();
    expect(player.writes, isEmpty);
  });
}
