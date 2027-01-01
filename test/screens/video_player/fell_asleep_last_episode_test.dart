import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/screens/video_player_screen.dart';
import 'package:plezy/utils/platform_detector.dart';

import '../../test_helpers/player_night.dart';
import '../../test_helpers/pump.dart';
import '../../test_helpers/server_limit_harness.dart';

/// Nobody has touched anything for a while, and the series is over.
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

  testWidgets('asks after the last episode too, and then leaves', (tester) async {
    await runPlayerNight(
      tester,
      harness: harness,
      count: 2,
      body: (run, play) async {
        await play(1);
        await tester.pump(const Duration(seconds: 6));
        await play(2);
        expect(find.text('Still there?'), findsOneWidget);
        expect(find.text('S1 E2 · Chapter 2'), findsWidgets);
        expect(find.text("I'm here"), findsOneWidget);
        expect(find.textContaining('Pausing in'), findsNothing);
        expect(find.byType(VideoPlayerScreen), findsOneWidget);

        await tester.tap(find.text("I'm here"));
        await pumpUntil(tester, () => find.byType(VideoPlayerScreen).evaluate().isEmpty);
        expect(run.client.unwatched, isEmpty);
      },
    );
  });
}
