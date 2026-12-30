import 'dart:ui' show PointerDeviceKind, Offset, Size;

import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_role.dart';
import 'package:plezy/models/transcode_quality_preset.dart';
import 'package:plezy/mpv/player/player_base.dart';

import 'media_items.dart';
import 'pump.dart';
import 'server_limit_harness.dart';

/// A film with a cast, playing, for the tests of the pause screen.
class PauseScreenRun {
  PauseScreenRun(this.tester, this.run, this.player);

  final WidgetTester tester;
  final ServerLimitRun run;
  final PlayerBase player;

  /// The latest value of each margin around the picture.
  Set<Object?> get margins => {
    for (final write in run.propertyWrites)
      if (write.name.startsWith('video-margin-ratio-')) write.name: write.value,
  }.values.toSet();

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
}

/// One to a file: a second player in the same isolate never opens.
Future<void> runPauseScreen(
  WidgetTester tester, {
  required ServerLimitHarness harness,
  required TargetPlatform platform,
  required Size size,
  required Future<void> Function(PauseScreenRun run) body,
}) => runServerLimitPlayer(
  tester,
  harness: harness,
  preset: TranscodeQualityPreset.original,
  refuses: (_, _) => false,
  platform: platform,
  body: (run) async {
    tester.view.physicalSize = size;
    run.properties.addAll({'dwidth': '1920', 'dheight': '804'});
    run.client.items['server-limit'] = testMediaItem(
      id: 'server-limit',
      directors: ['Greta Holm'],
      roles: const [
        MediaRole(id: 'p1', tag: 'Marta Lindqvist', role: 'Elin'),
        MediaRole(id: 'p2', tag: 'Tomás Albers', role: 'The ferryman'),
        MediaRole(id: 'p1', tag: 'Marta Lindqvist', role: 'Her sister'),
      ],
    );
    run.client.titlesOf['p1'] = [
      testMediaItem(id: 'server-limit', title: 'The film itself'),
      testMediaItem(id: 'other', title: 'North of Winter', year: 2023),
    ];
    await pumpUntil(tester, () => run.loadfileUrls.isNotEmpty);
    await tester.pump(const Duration(seconds: 1));
    final player = run.key.currentState!.player! as PlayerBase;
    player.handlePropertyChange('pause', false);
    await tester.pump(const Duration(milliseconds: 300));
    run.pauseWrites.clear();
    run.propertyWrites.clear();
    await body(PauseScreenRun(tester, run, player));
    // The track selection gives up waiting for tracks after ten seconds.
    await tester.pump(const Duration(seconds: 10));
  },
);
