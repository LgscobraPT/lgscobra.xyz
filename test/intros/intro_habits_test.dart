import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/intros/intro_habits.dart';
import 'package:plezy/intros/opening_print.dart';
import 'package:plezy/services/storage_service.dart';

import '../test_helpers/prefs.dart';
import '../test_helpers/viewer_store.dart';
import 'tunes.dart';

void main() {
  setUp(resetSharedPreferencesForTest);

  var now = DateTime(2027);
  Future<IntroHabits> open(MemoryViewerStore? store, {String profileId = 'viewer-1'}) async => IntroHabits(
    profileId: profileId,
    prefs: (await StorageService.getInstance()).prefs,
    store: () => store,
    clock: () => now = now.add(const Duration(seconds: 1)),
  );

  final first = OpeningPrint.of(tune(1))!, second = OpeningPrint.of(tune(2))!;

  test('two skips in a row make a habit, and watching one ends it', () async {
    final habits = await open(null);
    habits.skipped('a', season: 1);
    expect(habits['a'].alwaysSkipped, isFalse);
    habits.skipped('a', season: 1);
    expect(habits['a'].alwaysSkipped, isTrue);
    expect(habits['b'].alwaysSkipped, isFalse);
    habits.watched('a', season: 2, byChoice: false);
    expect(habits['a'].alwaysSkipped, isTrue);
    habits.watched('a', season: 2, byChoice: true);
    expect(habits['a'].alwaysSkipped, isFalse);
  });

  test('an opening is known by its sound, in any season', () async {
    final habits = await open(null);
    habits.skipped('a', season: 1, print: first);
    expect(habits['a'].knows(print: OpeningPrint.of(tune(1, from: 1.4, volume: 0.5)), season: 2), isTrue);
    expect(habits['a'].knows(print: second, season: 1), isFalse);
  });

  test('without the sound, a season that did not come by is new', () async {
    final habits = await open(null);
    habits.skipped('a', season: 1, print: first);
    expect(habits['a'].knows(season: 1), isTrue);
    expect(habits['a'].knows(season: 2), isFalse);
    habits.skipped('b', season: 1);
    expect(habits['b'].knows(print: second, season: 1), isTrue);
  });

  test('an opening is kept once, and the oldest make room', () async {
    final habits = await open(null);
    habits.skipped('a', season: 1, print: first);
    habits.heard('a', OpeningPrint.of(tune(1, from: 0.7))!);
    expect(habits['a'].heard, hasLength(1));
    for (var song = 2; song <= 14; song++) {
      habits.heard('a', OpeningPrint.of(tune(song))!);
    }
    expect(habits['a'].heard, hasLength(12));
    expect(habits['a'].knows(print: first), isFalse);
    expect(habits['a'].knows(print: OpeningPrint.of(tune(14))), isTrue);
  });

  test('a series whose intro is never skipped leaves nothing behind', () async {
    final store = MemoryViewerStore();
    final habits = await open(store);
    habits.watched('a', season: 1, byChoice: true);
    await habits.sync(force: true);
    expect(store.writes, 0);
  });

  test('a habit follows the profile to another device, and stays with it', () async {
    final store = MemoryViewerStore();
    final phone = await open(store);
    phone
      ..skipped('a', season: 1, print: first)
      ..skipped('a', season: 1);
    await phone.sync(force: true);
    phone.dispose();

    resetSharedPreferencesForTest();
    final tv = await open(store);
    expect(tv['a'].alwaysSkipped, isFalse);
    await tv.sync();
    expect(tv['a'].alwaysSkipped, isTrue);
    expect(tv['a'].seasons, {1});
    expect(tv['a'].knows(print: first), isTrue);
    expect((await open(null))['a'].alwaysSkipped, isTrue);
    expect((await open(null, profileId: 'viewer-2'))['a'].alwaysSkipped, isFalse);

    tv.watched('a', season: 1, byChoice: true);
    await tv.sync(force: true);
    await phone.sync(force: true);
    expect(phone['a'].alwaysSkipped, isFalse);
    expect(store.writes, 2);
  });

  test('what cannot be read is no habit', () async {
    final store = MemoryViewerStore()
      ..rows[IntroHabits.rowIdFor('viewer-1')] = {'intros': '{"a": "x", "b": [1, 2, [1, "x"], "zz", 3], "c": [5]}'};
    final habits = await open(store);
    await habits.sync();
    expect(habits['a'].alwaysSkipped, isFalse);
    expect(habits['b'].alwaysSkipped, isTrue);
    expect(habits['b'].seasons, {1});
    expect(habits['b'].heard, isEmpty);
  });
}
