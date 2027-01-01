import 'dart:async';
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/intros/intro_guide.dart';
import 'package:plezy/intros/intro_habits.dart';
import 'package:plezy/intros/opening_print.dart';
import 'package:plezy/media/media_source_info.dart';
import 'package:plezy/services/storage_service.dart';

import '../test_helpers/prefs.dart';
import 'tunes.dart';

class _Sound implements IntroSound {
  /// The song each episode opens with.
  final songs = <String, int>{};
  final asked = <String>[];
  Completer<void>? line;

  @override
  Future<Uint8List?> soundOf(String itemId, {required Duration from, required Duration length}) async {
    asked.add('$itemId ${from.inSeconds}+${length.inSeconds}');
    await line?.future;
    final song = songs[itemId];
    if (song == null) throw StateError('offline');
    return tune(song);
  }
}

void main() {
  late IntroHabits habits;
  late _Sound sound;
  late IntroGuide guide;

  // 0:20 to 1:50.
  MediaMarker intro() => MediaMarker(id: 1, type: 'intro', startTimeOffset: 20000, endTimeOffset: 110000);

  setUp(() async {
    resetSharedPreferencesForTest();
    habits = IntroHabits(profileId: 'p', prefs: (await StorageService.getInstance()).prefs, store: () => null);
    sound = _Sound();
    guide = IntroGuide(habits: habits, sound: () => sound);
  });

  Future<MediaMarker> open(String episode, {int season = 1, int? song}) async {
    if (song != null) sound.songs[episode] = song;
    final marker = intro();
    guide.open(itemId: episode, seriesId: 'a', season: season, intro: marker);
    await pumpEventQueue();
    // The comparison runs beside the app.
    await Future<void>.delayed(const Duration(milliseconds: 400));
    return marker;
  }

  void play(double from, double to, {double step = 0.5}) {
    for (var at = from; at <= to; at += step) {
      guide.moved(Duration(milliseconds: (at * 1000).round()));
    }
  }

  void skipTwice({int song = 1, int season = 1}) {
    for (var i = 0; i < 2; i++) {
      habits.skipped('a', season: season, print: OpeningPrint.of(tune(song)));
    }
  }

  test('asks about a series whose intro is not always skipped, and about its sound neither', () async {
    final marker = await open('e1', song: 1);
    expect(guide.verdictOn(marker), IntroVerdict.ask);
    expect(sound.asked, isEmpty);
  });

  test('skips an opening heard before, and lets a new one play', () async {
    skipTwice();
    expect(guide.verdictOn(await open('e3', song: 1)), IntroVerdict.skip);
    expect(sound.asked, ['e3 25+10']);
    expect(guide.verdictOn(await open('e4', song: 2)), IntroVerdict.playNew);
  });

  test('a new opening plays once, whether it was watched or skipped', () async {
    skipTwice();
    await open('e3', song: 2);
    play(0, 115);
    expect(guide.verdictOn(await open('e4', song: 2)), IntroVerdict.skip);
    await open('e5', song: 3);
    play(0, 30);
    guide.skipped();
    expect(guide.verdictOn(await open('e6', song: 3)), IntroVerdict.skip);
  });

  test('a new opening is not new any more when it comes by again', () async {
    skipTwice();
    final marker = await open('e3', song: 2);
    play(0, 30);
    expect(guide.verdictOn(marker), IntroVerdict.playNew);
    guide.skipped();
    play(0, 30);
    expect(guide.verdictOn(marker), IntroVerdict.ask);
  });

  test('without sound the season decides', () async {
    skipTwice();
    expect(guide.verdictOn(await open('e3')), IntroVerdict.skip);
    expect(guide.verdictOn(await open('e1', season: 2)), IntroVerdict.playNew);
  });

  test('asks while it is still finding out', () async {
    skipTwice();
    sound.line = Completer();
    final marker = await open('e3', song: 1);
    expect(guide.verdictOn(marker), IntroVerdict.ask);
    sound.line!.complete();
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(guide.verdictOn(marker), IntroVerdict.skip);
  });

  test('an answer about the episode before is not taken for this one', () async {
    skipTwice();
    final line = sound.line = Completer();
    await open('e3', song: 1);
    sound.line = null;
    final marker = await open('e4', song: 2);
    line.complete();
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(guide.verdictOn(marker), IntroVerdict.playNew);
  });

  test('once skipped it is left alone, and going back to watch it ends the habit', () async {
    skipTwice();
    final marker = await open('e3', song: 1);
    guide.skippedByItself();
    expect(guide.verdictOn(marker), IntroVerdict.ask);
    play(110, 115);
    expect(habits['a'].alwaysSkipped, isTrue);
    guide.wantsIt();
    play(20, 112);
    expect(habits['a'].alwaysSkipped, isFalse);
  });

  test('jumping over the intro is skipping it', () async {
    await open('e1');
    play(0, 22);
    play(108, 112);
    expect(habits['a'].skips, 1);
    await open('e2');
    play(0, 25);
    for (final at in [35.0, 45.0, 55.0, 65.0, 75.0, 85.0, 95.0, 105.0, 115.0]) {
      play(at, at + 1);
    }
    expect(habits['a'].skips, 2);
  });

  test('looking for a later scene is not', () async {
    await open('e1');
    play(0, 22);
    play(900, 905);
    await open('e2');
    play(0, 10);
    play(115, 120);
    expect(habits['a'].skips, 0);
  });

  test('an intro played to its end was watched, at any speed', () async {
    habits.skipped('a');
    await open('e2');
    play(15, 112, step: 1.5);
    expect(habits['a'].skips, 0);
  });

  test('coming in near the end says nothing', () async {
    habits.skipped('a');
    await open('e2');
    play(80, 112);
    expect(habits['a'].skips, 1);
  });

  test('the sound of a skipped intro is asked for later, and not after leaving', () {
    fakeAsync((async) {
      sound.songs['e1'] = 1;
      guide.open(itemId: 'e1', seriesId: 'a', season: 1, intro: intro());
      async.flushMicrotasks();
      guide.skipped();
      async.elapse(const Duration(seconds: 11));
      expect(sound.asked, isEmpty);
      async.elapse(const Duration(seconds: 2));
      expect(sound.asked, hasLength(1));
      guide.open(itemId: 'e2', seriesId: 'a', season: 1, intro: intro());
      guide.skipped();
      guide.close();
      async.elapse(const Duration(seconds: 20));
      expect(sound.asked, hasLength(1));
      async.flushTimers();
    });
  });

  test('a film, or an episode without an intro, has no guide', () async {
    guide.open(itemId: 'm', seriesId: null, season: null, intro: intro());
    play(0, 115);
    guide.open(itemId: 'e', seriesId: 'a', season: 1, intro: null);
    guide.skipped();
    expect(habits['a'].skips, 0);
  });
}
