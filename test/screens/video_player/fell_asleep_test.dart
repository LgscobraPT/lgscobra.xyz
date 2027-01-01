import 'dart:ui' show PointerDeviceKind;

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/play_queue.dart';
import 'package:plezy/models/transcode_quality_preset.dart';
import 'package:plezy/mpv/player/player_base.dart';
import 'package:plezy/night/night_page.dart';
import 'package:plezy/providers/playback_state_provider.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:provider/provider.dart';

import '../../test_helpers/media_items.dart';
import '../../test_helpers/pump.dart';
import '../../test_helpers/server_limit_harness.dart';

/// A night of episodes of forty minutes that somebody falls asleep to.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final harness = ServerLimitHarness();
  setUp(() async {
    await harness.setUp();
    PlatformDetector.debugSetIsDesktopOSOverride(true);
  });
  tearDown(() async {
    PlatformDetector.debugSetIsDesktopOSOverride(null);
    await harness.tearDown();
  });

  testWidgets('asks, pauses in the dark, and goes back to the scene', (tester) async {
    final real = clock;
    final began = real.now();
    await withClock(
      Clock(() => DateTime(2027, 1, 1, 0, 30).add(real.now().difference(began))),
      () => runServerLimitPlayer(
        tester,
        harness: harness,
        preset: TranscodeQualityPreset.original,
        refuses: (_, _) => false,
        platform: TargetPlatform.windows,
        body: (run) async {
          final episodes = [
            for (var number = 1; number <= 5; number++)
              testMediaItem(
                id: number == 1 ? 'server-limit' : 'e$number',
                serverId: 'srv-1',
                kind: MediaKind.episode,
                title: 'Chapter $number',
                parentIndex: 1,
                index: number,
                durationMs: 2400000,
              ),
          ];
          run.client.items.addAll({for (final episode in episodes) episode.id: episode});
          await tester.pump();
          run.key.currentContext!.read<PlaybackStateProvider>().setPlaybackFromLocalQueue(
            LocalPlayQueue(items: episodes, currentIndex: 0),
          );

          /// Runs through an episode, a mark every ten minutes.
          Future<void> play(int number) async {
            await pumpUntil(tester, () => run.loadfileUrls.length >= number);
            await tester.pump(const Duration(seconds: 1));
            final player = run.key.currentState!.player! as PlayerBase;
            player.handlePropertyChange('duration', 2400.0);
            player.handlePropertyChange('pause', false);
            for (var minute = 0; minute <= 40; minute += 10) {
              // The player tells its position four times a second, by a clock
              // of its own.
              await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 260)));
              player.handlePropertyChange('time-pos', minute * 60.0);
              await tester.pump(Duration(minutes: minute == 40 ? 0 : 10));
            }
            player.handlePropertyChange('eof-reached', true);
            player.handlePlayerEvent('end-file', const {'reason': 'eof'});
            for (var frame = 0; frame < 10; frame++) {
              await tester.pump(const Duration(milliseconds: 50));
            }
          }

          await play(1);
          expect(find.text('Next Episode'), findsOneWidget);
          expect(find.textContaining("You'd finish at"), findsOneWidget);
          expect(find.text('Still there?'), findsNothing);
          await tester.pump(const Duration(seconds: 6));

          await play(2);
          expect(find.text('Still there?'), findsOneWidget);
          expect(find.byType(NightPage), findsNothing);
          // Anything at all is an answer.
          final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
          await mouse.addPointer(location: const Offset(200, 200));
          await mouse.moveTo(const Offset(201, 200));
          await mouse.moveTo(const Offset(260, 240));
          await tester.pump();
          expect(find.text('Still there?'), findsNothing);
          expect(find.text('Next Episode'), findsOneWidget);
          await mouse.removePointer();
          await tester.pump(const Duration(seconds: 6));

          await play(3);
          expect(find.text('Next Episode'), findsOneWidget, reason: 'somebody was there forty minutes ago');
          await tester.pump(const Duration(seconds: 6));
          await play(4);
          expect(find.text('Still there?'), findsOneWidget);
          for (var second = 0; second < 31; second++) {
            await tester.pump(const Duration(seconds: 1));
          }
          await tester.pump(const Duration(seconds: 3));
          expect(find.byType(NightPage), findsOneWidget);
          expect(run.loadfileUrls, hasLength(4), reason: 'the fifth one never began');
          expect(run.client.unwatched, ['e4']);

          await tester.sendKeyEvent(LogicalKeyboardKey.space);
          await tester.pump();
          await tester.pump(const Duration(seconds: 2));
          expect(find.text('Did you fall asleep?'), findsOneWidget);
          // Ten minutes in is the last mark before a quarter of an hour.
          expect(find.text('S1 E3 · Chapter 3'), findsOneWidget);
          expect(find.textContaining('10:00 · around'), findsOneWidget);
          await tester.tap(find.text('Watch from here'));
          await pumpUntil(tester, () => run.loadfileUrls.length == 5);
          await tester.pump(const Duration(seconds: 1));
          expect(find.byType(NightPage), findsNothing);
          expect(run.client.requests.last.metadata.id, 'e3');
          // The track selection gives up waiting for tracks after ten seconds.
          await tester.pump(const Duration(seconds: 10));
          await tester.pump(const Duration(seconds: 10));
        },
      ),
    );
  });
}
