import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/night/night_watch.dart';

import '../test_helpers/media_items.dart';

MediaItem _episode(int number) =>
    testMediaItem(id: 'e$number', kind: MediaKind.episode, serverId: 'srv-1', parentIndex: 1, index: number);

/// An evening that can be run through in no time.
class _Evening {
  _Evening(this.now);

  DateTime now;
  late final NightWatch watch = NightWatch(now: () => now);

  /// Plays an episode to its end, or only to [until].
  void play(int number, {int minutes = 24, int? until}) {
    for (var minute = 0; minute < (until ?? minutes); minute++) {
      watch.follow(_episode(number), Duration(minutes: minute));
      now = now.add(const Duration(minutes: 1));
    }
  }
}

void main() {
  test('a few episodes at night without a sign of life', () {
    final evening = _Evening(DateTime(2027, 1, 1, 0, 30));
    evening.watch.sign();
    evening.play(1);
    expect(evening.watch.looksAsleep, isFalse);
    evening.play(2);
    expect(evening.watch.looksAsleep, isFalse, reason: '48 minutes are not an hour yet');
    evening.play(3);
    expect(evening.watch.looksAsleep, isTrue);
  });

  test('one long episode is simply watched', () {
    final evening = _Evening(DateTime(2027, 1, 1, 0, 30));
    evening.play(1, minutes: 95);
    expect(evening.watch.looksAsleep, isFalse);
  });

  test('nothing is noticed during the day', () {
    final evening = _Evening(DateTime(2027, 1, 1, 15));
    evening
      ..play(1)
      ..play(2)
      ..play(3)
      ..play(4);
    expect(evening.watch.looksAsleep, isFalse);
  });

  test('an evening that runs into the night counts', () {
    final evening = _Evening(DateTime(2026, 12, 31, 21, 50));
    evening
      ..play(1)
      ..play(2);
    expect(evening.watch.looksAsleep, isFalse);
    evening.play(3);
    expect(evening.now, DateTime(2026, 12, 31, 23, 2));
    expect(evening.watch.looksAsleep, isTrue);
  });

  test('a sign of life starts it all over', () {
    final evening = _Evening(DateTime(2027, 1, 1, 0, 30));
    evening
      ..play(1)
      ..play(2)
      ..play(3, until: 12);
    evening.watch.sign();
    evening
      ..play(3, until: 12)
      ..play(4);
    expect(evening.watch.looksAsleep, isFalse);
    expect(evening.watch.night!.titles.map((title) => title.item.id), ['e3', 'e4']);
  });

  test('a sign from a while ago keeps what came after it', () {
    final evening = _Evening(DateTime(2027, 1, 1, 0, 30));
    evening
      ..play(1)
      ..play(2);
    // Eight minutes before the end of the second one.
    evening.watch.sign(evening.now.subtract(const Duration(minutes: 8)));
    final night = evening.watch.night!;
    expect(night.titles.single.item.id, 'e2');
    expect(night.marks.first.position, const Duration(minutes: 16));
    expect(night.lastSign, DateTime(2027, 1, 1, 1, 10));
    // An older one than what is known changes nothing.
    evening.watch.sign(DateTime(2027, 1, 1, 0, 40));
    expect(evening.watch.night!.lastSign, night.lastSign);
  });

  test('a sleep timer needs less', () {
    final evening = _Evening(DateTime(2027, 1, 1, 23, 30));
    expect(evening.watch.sleptThroughTimer, isFalse, reason: 'nothing has played');
    evening.play(1, until: 9);
    expect(evening.watch.sleptThroughTimer, isFalse);
    evening.play(1, until: 3);
    expect(evening.watch.sleptThroughTimer, isTrue);
  });

  test('guesses a quarter of an hour after the last sign', () {
    final evening = _Evening(DateTime(2027, 1, 1, 0, 30));
    evening
      ..play(1, minutes: 10)
      ..play(2)
      ..play(3)
      ..play(4);
    final night = evening.watch.night!;
    final guess = night.marks[night.guess];
    expect(night.titles[guess.title].item.id, 'e2');
    expect(guess.position, const Duration(minutes: 5));
    expect(guess.at, DateTime(2027, 1, 1, 0, 45));
  });

  test('the scenes to choose from are few, in order, and hold the guess', () {
    for (final hours in [1, 2, 5, 8]) {
      final evening = _Evening(DateTime(2027, 1, 1, 0, 30));
      for (var episode = 1; episode <= hours * 2; episode++) {
        evening.play(episode, minutes: 30);
      }
      final night = evening.watch.night!;
      final scenes = night.scenes;
      expect(scenes.length, lessThanOrEqualTo(27));
      expect(scenes, contains(night.guess));
      expect(scenes.first, 0);
      expect(scenes.last, night.marks.length - 1);
      expect([...scenes]..sort(), scenes);
      expect(scenes.toSet().length, scenes.length);
    }
  });

  test('the finish is told only when it is late', () {
    const episode = Duration(minutes: 50);
    expect(lateFinish(DateTime(2027, 1, 1, 21), episode), isNull);
    expect(lateFinish(DateTime(2027, 1, 1, 22, 20), episode), DateTime(2027, 1, 1, 23, 10));
    expect(lateFinish(DateTime(2027, 1, 1, 0, 57), episode), DateTime(2027, 1, 1, 1, 47));
    expect(lateFinish(DateTime(2027, 1, 1, 5, 50), episode), DateTime(2027, 1, 1, 6, 40));
    expect(lateFinish(DateTime(2027, 1, 1, 6), episode), isNull);
    expect(lateFinish(DateTime(2027, 1, 1, 1), Duration.zero), isNull);
  });
}
