import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/models/transcode_quality_preset.dart';
import 'package:plezy/mpv/player/player_base.dart';
import 'package:plezy/screens/video_player/widgets/player_prompt_overlays.dart';
import 'package:plezy/utils/platform_detector.dart';

import '../../test_helpers/pump.dart';
import '../../test_helpers/server_limit_harness.dart';

/// On a slow server a jump takes seconds, with the old picture standing still
/// on screen. It used to look as if the player hung.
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

  testWidgets('a jump that takes long shows that the film is loading', (tester) async {
    await runServerLimitPlayer(
      tester,
      harness: harness,
      preset: TranscodeQualityPreset.original,
      refuses: (_, _) => false,
      platform: TargetPlatform.windows,
      body: (run) async {
        await pumpUntil(tester, () => run.loadfileUrls.isNotEmpty);
        await tester.pump(const Duration(seconds: 1));
        final player = run.key.currentState!.player! as PlayerBase;
        final loading = find.byType(PlayerLoadingIndicator);
        player.handlePropertyChange('pause', false);
        await pumpUntil(tester, () => loading.evaluate().isEmpty);

        player.handlePropertyChange('seeking', true);
        await tester.pump(const Duration(milliseconds: 200));
        expect(loading, findsNothing, reason: 'most jumps are there by then');
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump();
        expect(loading, findsOneWidget);

        player.handlePropertyChange('seeking', false);
        await tester.pump();
        await tester.pump();
        expect(loading, findsNothing);
      },
    );
  });
}
