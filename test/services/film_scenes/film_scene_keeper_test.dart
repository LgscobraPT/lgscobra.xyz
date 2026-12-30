import 'dart:async';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/mpv/mpv.dart';
import 'package:plezy/mpv/player/player_native.dart';
import 'package:plezy/services/film_scenes/film_scene_keeper.dart';
import 'package:plezy/services/film_scenes/film_scene_store.dart';

import '../../test_helpers/mock_player_channels.dart';
import '../../test_helpers/player_streams.dart';
import '../../test_helpers/scene_pictures.dart';

class _FilmPlayer implements Player {
  final position = StreamController<Duration>.broadcast(sync: true);
  final playing = StreamController<bool>.broadcast(sync: true);
  final jumps = StreamController<Duration?>.broadcast(sync: true);
  final restarts = StreamController<void>.broadcast(sync: true);

  Future<void> close() => Future.wait([position.close(), playing.close(), jumps.close(), restarts.close()]);

  /// What it answers, and what happens meanwhile.
  FutureOr<PlayerPicture?> Function() picture = () => shotOf(1);
  int asked = 0;

  @override
  PlayerState state = const PlayerState(playing: true, duration: Duration(hours: 1));

  @override
  late final PlayerStreams streams = emptyPlayerStreams(
    position: position.stream,
    playing: playing.stream,
    playheadJump: jumps.stream,
    playbackRestart: restarts.stream,
  );

  @override
  Future<PlayerPicture?> capturePicture({int longestSide = 320}) async {
    asked++;
    return picture();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _RealPlayer extends PlayerNative {
  void markInitialized() => initialized = true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FilmPlayer player;
  late FilmSceneStore store;
  late DateTime now;
  FilmSceneKeeper? following;
  var shot = 0;
  var mayTake = true;

  tearDown(() => player.close());
  setUp(() {
    player = _FilmPlayer();
    following = null;
    // Each picture is of a shot of its own.
    shot = 0;
    player.picture = () => shotOf(shot++);
    store = FilmSceneStore(cache: () async => throw const FileSystemException('none'));
    now = DateTime(2026, 5, 1, 21);
    mayTake = true;
  });

  FilmSceneKeeper keeperOf({Duration? Function(Duration position)? keyframeBefore, bool holdsUpFilm = true}) =>
      following = FilmSceneKeeper(
        store: store,
        mayTake: () => mayTake,
        keyframeBefore: keyframeBefore,
        holdsUpFilm: holdsUpFilm,
      );

  List<num> times(FilmSceneKeeper keeper) => [for (final scene in keeper.scenes) scene.time.inMilliseconds / 1000];

  /// Lets the film's folder open, and a picture that was asked for become a
  /// scene.
  Future<void> settle() async {
    await store.settled;
    await pumpEventQueue();
    await following?.settled;
  }

  Future<void> during(Future<void> Function() body) => withClock(Clock(() => now), body);

  /// The film plays from [from] to [to], a report every half second.
  Future<void> play(double from, double to) async {
    for (var at = from; at <= to; at += 0.5) {
      final before = player.asked;
      player.state = PlayerState(
        playing: true,
        position: Duration(milliseconds: (at * 1000).round()),
        duration: const Duration(hours: 1),
      );
      player.position.add(player.state.position);
      await null;
      if (player.asked != before) await settle();
      now = now.add(const Duration(milliseconds: 500));
    }
  }

  test('takes a scene shortly after a keyframe, and calls it by that', () async {
    await during(() async {
      final keeper = keeperOf(keyframeBefore: (position) => Duration(seconds: position.inSeconds ~/ 5 * 5))
        ..follow(player, 'film');
      await settle();
      var told = 0;
      keeper.changes.addListener(() => told++);
      await play(3, 40);
      expect(times(keeper), [3, 15, 30], reason: 'one at once, then at the first good moment after twelve seconds');
      expect(told, 3);
      keeper.dispose();
    });
  });

  test('does not wait for a good moment for ever', () async {
    await during(() async {
      final keeper = keeperOf(keyframeBefore: (_) => Duration.zero)..follow(player, 'film');
      await settle();
      await play(100, 150);
      expect(times(keeper), [100, 120, 140]);
      keeper.dispose();
    });
  });

  test('without an index every twelve seconds do', () async {
    await during(() async {
      final keeper = keeperOf()..follow(player, 'film');
      await settle();
      await play(100, 130);
      expect(times(keeper), [100, 112, 124]);
      keeper.dispose();
    });
  });

  test('black and a shot that goes on are not kept', () async {
    await during(() async {
      final keeper = keeperOf()..follow(player, 'film');
      await settle();
      player.picture = () => paintedPicture(96, 54, (_, _) => (0, 0, 0));
      await play(100, 103);
      expect(player.asked, 2, reason: 'it looks again after two seconds');
      expect(keeper.scenes, isEmpty);

      player.picture = () => shotOf(1);
      await play(103.5, 124);
      expect(times(keeper), [104]);
      keeper.dispose();
    });
  });

  test('keeps away while something else goes on', () async {
    await during(() async {
      final keeper = keeperOf()..follow(player, 'film');
      await settle();
      mayTake = false;
      await play(100, 102);
      mayTake = true;

      // Someone jumps: until the picture is there, and has settled, it waits.
      player.position.add(const Duration(seconds: 500));
      player.jumps.add(const Duration(seconds: 500));
      await play(500, 502);
      expect(player.asked, 0);
      player.restarts.add(null);
      await play(502, 503);
      expect(player.asked, 0);
      await play(503.5, 503.5);
      expect(times(keeper), [503.5]);

      player.state = const PlayerState(playing: true, buffering: true, position: Duration(seconds: 600));
      player.position.add(const Duration(seconds: 600));
      await null;
      expect(player.asked, 1);

      // Not every player says when a jump has landed.
      player.jumps.add(const Duration(seconds: 700));
      await play(700, 706);
      expect(times(keeper), [503.5, 705]);
      keeper.dispose();
    });
  });

  test('a jump of the real player is left alone until the film is there', () async {
    var pictures = 0;
    await withMockPlayerChannels(
      methodChannelName: 'com.plezy/mpv_player',
      eventChannelName: 'com.plezy/mpv_player/events',
      methodHandler: (call) async {
        if (call.method == 'initialize') return true;
        if (call.method != 'capturePicture') return null;
        final PlayerPicture(:width, :height, :rgba) = shotOf(pictures++);
        return {'width': width, 'height': height, 'rgba': rgba};
      },
      testBody: () => during(() async {
        final film = _RealPlayer()..markInitialized();
        final keeper = keeperOf()..follow(film, 'film');
        await settle();
        film
          ..handlePropertyChange('duration', 3600.0)
          ..handlePropertyChange('pause', false);

        // It tells where it is going before it says that it jumps, and the old
        // picture is still on screen.
        await film.seek(const Duration(minutes: 5));
        await settle();
        expect(pictures, 0);

        film.handlePlayerEvent('playback-restart', null);
        await settle();
        now = now.add(const Duration(milliseconds: 1500));
        // It reports at most four times a second.
        await Future<void>.delayed(const Duration(milliseconds: 260));
        film.handlePropertyChange('time-pos', 301.0);
        await settle();
        expect(pictures, 1);
        expect(times(keeper), [301]);
        keeper.dispose();
        await film.dispose();
      }),
    );
  });

  test('stops where taking pictures would be seen in the film', () async {
    await during(() async {
      final keeper = keeperOf()..follow(player, 'film');
      await settle();
      player.picture = () {
        now = now.add(const Duration(milliseconds: 120));
        return shotOf(shot++);
      };
      await play(100, 200);
      expect(keeper.scenes, hasLength(5), reason: 'the first one does not count, then the average of four');
      await play(200, 300);
      expect(keeper.scenes, hasLength(5));

      // The next film is asked again.
      player.picture = () => shotOf(shot++);
      keeper.follow(player, 'another film');
      expect(keeper.scenes, isEmpty);
      await settle();
      await play(10, 40);
      expect(times(keeper), [10, 22, 34]);
      keeper.dispose();
    });
  });

  test('a player that gives no picture is left alone for a while', () async {
    await during(() async {
      final keeper = keeperOf()..follow(player, 'film');
      await settle();
      player.picture = () => null;
      await play(100, 119);
      expect(player.asked, 1);
      player.picture = () => throw StateError('no picture');
      await play(119.5, 121);
      expect(player.asked, 2);
      expect(keeper.scenes, isEmpty);
      keeper.dispose();
    });
  });

  test('a pause is a scene as well, once it lasts', () {
    fakeAsync((time) {
      store = FilmSceneStore(cache: () async => throw const FileSystemException('none'));
      // Nothing is made of black, which the engine would need real time for.
      player.picture = () => paintedPicture(96, 54, (_, _) => (0, 0, 0));
      final keeper = keeperOf()..follow(player, 'film');
      time.flushMicrotasks();
      void pause({required bool playing}) {
        player.state = PlayerState(playing: playing, position: const Duration(seconds: 100));
        player.playing.add(playing);
      }

      pause(playing: false);
      time.elapse(const Duration(milliseconds: 500));
      pause(playing: true);
      time.elapse(const Duration(seconds: 5));
      expect(player.asked, 0);

      pause(playing: false);
      time.elapse(const Duration(seconds: 1));
      expect(player.asked, 1);
      time.elapse(const Duration(minutes: 5));
      expect(player.asked, 1);

      // So is a place that is looked at during it, once nobody jumps on.
      void lookAt(int seconds, {required Duration forHowLong}) {
        player.state = PlayerState(position: Duration(seconds: seconds));
        player.position.add(player.state.position);
        player.jumps.add(player.state.position);
        time.elapse(const Duration(milliseconds: 100));
        player.restarts.add(null);
        time.elapse(forHowLong);
      }

      lookAt(300, forHowLong: const Duration(seconds: 1));
      lookAt(400, forHowLong: const Duration(seconds: 1));
      expect(player.asked, 1);
      lookAt(500, forHowLong: const Duration(seconds: 2));
      expect(player.asked, 2);
      time.elapse(const Duration(minutes: 5));
      expect(player.asked, 2);

      pause(playing: true);
      pause(playing: false);
      keeper.dispose();
      expect(
        time.pendingTimers.where((timer) => !timer.isPeriodic && timer.duration < const Duration(seconds: 2)),
        isEmpty,
      );
    });
  });
}
