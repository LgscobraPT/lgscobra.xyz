import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/play_queue.dart';
import 'package:plezy/models/transcode_quality_preset.dart';
import 'package:plezy/mpv/player/player_base.dart';
import 'package:plezy/providers/playback_state_provider.dart';
import 'package:provider/provider.dart';

import 'media_items.dart';
import 'pump.dart';
import 'server_limit_harness.dart';

/// A series of [count] episodes in the player, from half past midnight on.
/// The function given to [body] runs through an episode, a mark every ten
/// minutes.
Future<void> runPlayerNight(
  WidgetTester tester, {
  required ServerLimitHarness harness,
  required int count,
  required Future<void> Function(ServerLimitRun run, Future<void> Function(int number) play) body,
}) async {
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
          for (var number = 1; number <= count; number++)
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
        await body(run, (number) async {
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
        });
      },
    ),
  );
}
