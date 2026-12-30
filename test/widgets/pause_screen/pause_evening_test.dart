import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/widgets/video_controls/pause_screen/pause_evening.dart';

void main() {
  final now = DateTime(2026, 5, 1, 22, 10);
  DateTime at(int hour, int minute, {int day = 1}) => DateTime(2026, 5, day, hour, minute);

  PauseEvening evening({DateTime? stop, int left = 20, List<int> following = const [45, 45, 45, 45]}) => PauseEvening(
    now: now,
    left: Duration(minutes: left),
    following: [for (final minutes in following) Duration(minutes: minutes)],
    stop: stop,
  );

  test('knows when this one and every one after it ends', () {
    expect(evening(following: [45, 50]).ends, [at(22, 30), at(23, 15), at(0, 5, day: 2)]);
    expect(evening(following: []).ends, [at(22, 30)]);
  });

  test('counts the episodes that end before the hour', () {
    expect(evening(stop: at(23, 0)).more, 0);
    expect(evening(stop: at(23, 15)).more, 1);
    expect(evening(stop: at(0, 30, day: 2)).more, 2);
    expect(evening(stop: at(23, 14)).more, 1, reason: 'nobody minds a minute');
    expect(evening(stop: at(23, 13)).more, 0);
    expect(evening().more, 0);
  });

  test('says how much is to spare, or how far past it gets', () {
    expect(evening(stop: at(23, 0)).spare, const Duration(minutes: 30));
    expect(evening(stop: at(22, 0)).spare, const Duration(minutes: -30));
    expect(evening().spare, isNull);
  });

  test('draws what fits and the first one that does not', () {
    expect(evening(stop: at(23, 20)).shown, [at(22, 30), at(23, 15), at(0, 0, day: 2)]);
    expect(evening(stop: at(22, 0)).shown, [at(22, 30), at(23, 15)]);
    expect(evening().shown, hasLength(3));
    expect(evening(following: []).shown, hasLength(1));
    expect(evening(stop: at(4, 0, day: 2), left: 5, following: List.filled(12, 20)).shown, hasLength(9));
  });

  test('suggests the half hour after one more episode, or after a film', () {
    expect(evening().suggestion, at(23, 30));
    expect(evening(following: []).suggestion, at(22, 30));
    expect(evening(left: 21, following: []).suggestion, at(23, 0));
    expect(evening(left: 50, following: []).suggestion, at(23, 0));
    expect(evening(left: 105, following: []).suggestion, at(0, 0, day: 2));
  });

  group('the hour to stop', () {
    DateTime? hour(int hour, int minute, {DateTime? from}) => PauseEvening.hourNear(from ?? now, hour * 60 + minute);

    test('is the one tonight, on either side of midnight', () {
      expect(hour(23, 0), at(23, 0));
      expect(hour(0, 30), at(0, 30, day: 2));
      expect(hour(0, 30, from: at(0, 10, day: 2)), at(0, 30, day: 2));
      expect(hour(23, 30, from: at(0, 10, day: 2)), at(23, 30), reason: 'it has just gone by');
    });

    test('says nothing in the afternoon, and nothing once the night is over', () {
      expect(hour(23, 0, from: at(15, 0)), isNull);
      expect(hour(23, 0, from: at(1, 30, day: 2)), isNull);
      expect(PauseEvening.hourNear(now, -1), isNull);
    });
  });
}
