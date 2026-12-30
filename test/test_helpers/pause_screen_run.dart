import 'dart:ui' show PointerDeviceKind, Offset, Rect, Size;

import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter/widgets.dart' show AnimatedOpacity;
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_role.dart';
import 'package:plezy/media/media_source_info.dart';
import 'package:plezy/models/transcode_quality_preset.dart';
import 'package:plezy/mpv/player/player_base.dart';
import 'package:plezy/widgets/video_controls/widgets/scrub_preview.dart';
import 'package:plezy/widgets/video_controls/widgets/timeline_slider.dart';

import 'media_items.dart';
import 'pump.dart';
import 'server_limit_harness.dart';

/// A film with a cast, playing at ten minutes of ninety and with something to
/// skip at twenty, for the tests of the pause screen.
class PauseScreenRun {
  PauseScreenRun(this.tester, this.run, this.player);

  final WidgetTester tester;
  final ServerLimitRun run;
  final PlayerBase player;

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

  Rect get bar => tester.getRect(find.byType(TimelineSlider));

  /// Whether [what] is out of the way of the picture over the timeline.
  bool madeWay(Finder what) {
    final way = find.ancestor(of: what, matching: find.byType(MakesWayForPreview));
    final fade = find.descendant(of: way, matching: find.byType(AnimatedOpacity)).first;
    return tester.widget<AnimatedOpacity>(fade).opacity == 0;
  }

  /// The film goes on at [minute].
  Future<void> goTo(int minute) async {
    // The player tells its position four times a second, by a clock of its own.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 260)));
    player.handlePropertyChange('time-pos', minute * 60.0);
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
      run.client.markers = [MediaMarker(id: 1, type: 'intro', startTimeOffset: 1200000, endTimeOffset: 1290000)];
      run.client.titlesOf['p1'] = [
        testMediaItem(id: 'server-limit', title: 'The film itself'),
        testMediaItem(id: 'other', title: 'North of Winter', year: 2023),
      ];
      await pumpUntil(tester, () => run.loadfileUrls.isNotEmpty);
      await tester.pump(const Duration(seconds: 1));
      final player = run.key.currentState!.player! as PlayerBase;
      player.handlePropertyChange('duration', 5400.0);
      player.handlePropertyChange('time-pos', 600.0);
      player.handlePropertyChange('pause', false);
      await tester.pump(const Duration(milliseconds: 300));
      run.pauseWrites.clear();
      run.propertyWrites.clear();
      await body(PauseScreenRun(tester, run, player));
      // The track selection gives up waiting for tracks after ten seconds.
      await tester.pump(const Duration(seconds: 10));
    },
  );
}
