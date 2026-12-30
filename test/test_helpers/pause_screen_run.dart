import 'dart:async';
import 'dart:ui' show PointerDeviceKind, Offset, Size;

import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter/painting.dart' show PaintingBinding;
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_role.dart';
import 'package:plezy/models/transcode_quality_preset.dart';
import 'package:plezy/mpv/player/player_base.dart';
import 'package:plezy/services/film_scenes/film_scene_store.dart';

import 'media_items.dart';
import 'pump.dart';
import 'scene_pictures.dart';
import 'server_limit_harness.dart';

/// A film with a cast and scenes kept of it, playing at ten minutes, for the
/// tests of the pause screen.
class PauseScreenRun {
  PauseScreenRun(this.tester, this.run, this.player, this._folder);

  /// Where a scene was kept, in seconds.
  static const List<int> scenes = [120, 300, 420, 540, 580, 900];

  final WidgetTester tester;
  final ServerLimitRun run;
  final PlayerBase player;
  final FilmSceneFolder _folder;

  /// The scenes whose pictures are decoded, or about to be.
  List<int> get ready => [
    for (final scene in _folder.scenes)
      if (PaintingBinding.instance.imageCache.statusForKey(scene.picture).tracked) scene.time.inSeconds,
  ];

  /// Where the player was sent to, in order.
  final List<Duration?> jumps = [];

  Future<void> settle() async {
    for (var frame = 0; frame < 40; frame++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// A click or tap on the picture, and what the player then reports.
  Future<void> press(Offset at, {required bool pauses, PointerDeviceKind kind = PointerDeviceKind.mouse}) async {
    await tester.tapAt(at, kind: kind);
    await tester.pump();
    player.handlePropertyChange('pause', pauses);
    await tester.pump();
  }

  /// The film stands at [seconds] after a jump, and its picture is there.
  Future<void> land(num seconds, {bool playing = true}) async {
    player.handlePropertyChange('time-pos', seconds.toDouble());
    player.handlePlayerEvent('playback-restart', {'sourceId': 1, 'positionSeconds': seconds.toDouble()});
    player.handlePropertyChange('pause', !playing);
    await tester.pump();
  }
}

/// One to a file: a second player in the same isolate never opens.
Future<void> runPauseScreen(
  WidgetTester tester, {
  required ServerLimitHarness harness,
  required TargetPlatform platform,
  required Size size,
  required Future<void> Function(PauseScreenRun run) body,
}) async {
  final film = testMediaItem(
    id: 'server-limit',
    serverId: 'srv-1',
    directors: ['Greta Holm'],
    roles: const [
      MediaRole(id: 'p1', tag: 'Marta Lindqvist', role: 'Elin'),
      MediaRole(id: 'p2', tag: 'Tomás Albers', role: 'The ferryman'),
      MediaRole(id: 'p1', tag: 'Marta Lindqvist', role: 'Her sister'),
    ],
  );
  final store = FilmSceneStore.instance;
  late final FilmSceneFolder folder;
  await tester.runAsync(() async {
    await store.clear();
    folder = await store.open('null\n${film.globalKey}');
    for (final (index, seconds) in PauseScreenRun.scenes.indexed) {
      final scene = sceneAt(seconds, tint: index);
      folder.add(time: scene.time, png: tinyPng, aspect: scene.aspect, look: scene.look, frame: scene.frame);
    }
    await store.settled;
  });
  await runServerLimitPlayer(
    tester,
    harness: harness,
    preset: TranscodeQualityPreset.original,
    refuses: (_, _) => false,
    platform: platform,
    body: (run) async {
      tester.view.physicalSize = size;
      run.properties.addAll({'dwidth': '1920', 'dheight': '804'});
      run.client.items['server-limit'] = film;
      run.client.titlesOf['p1'] = [
        testMediaItem(id: 'server-limit', title: 'The film itself'),
        testMediaItem(id: 'other', title: 'North of Winter', year: 2023),
      ];
      await pumpUntil(tester, () => run.loadfileUrls.isNotEmpty);
      await tester.pump(const Duration(seconds: 1));
      final player = run.key.currentState!.player! as PlayerBase;
      player.handlePropertyChange('duration', 5400.0);
      player.handlePropertyChange('time-pos', 590.0);
      player.handlePropertyChange('pause', false);
      await tester.pump(const Duration(milliseconds: 300));
      var ready = false;
      unawaited(store.settled.then((_) => ready = true));
      await pumpUntil(tester, () => ready);
      // The player tells its position four times a second, by a clock of its own.
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 260)));
      player.handlePropertyChange('time-pos', 600.0);
      await tester.pump();
      run.pauseWrites.clear();
      run.propertyWrites.clear();
      final pause = PauseScreenRun(tester, run, player, folder);
      final jumps = player.streams.playheadJump.listen(pause.jumps.add);
      await body(pause);
      unawaited(jumps.cancel());
      // The track selection gives up waiting for tracks after ten seconds.
      await tester.pump(const Duration(seconds: 10));
    },
  );
}
