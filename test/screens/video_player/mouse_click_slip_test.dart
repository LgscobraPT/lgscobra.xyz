import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/models/transcode_quality_preset.dart';
import 'package:plezy/mpv/player/player_base.dart';
import 'package:plezy/utils/platform_detector.dart';

import '../../test_helpers/pump.dart';
import '../../test_helpers/server_limit_harness.dart';

/// A mouse rarely stays perfectly still between press and release. The pinch
/// zoom detector around the player used to take any click that slipped more
/// than 2 px, so pausing needed a second or third try.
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

  testWidgets('a click that slips a few pixels still pauses', (tester) async {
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
        player.handlePropertyChange('pause', false);
        await tester.pump(const Duration(milliseconds: 300));
        run.pauseWrites.clear();

        Future<void> slippingClick(Offset at) async {
          final mouse = await tester.startGesture(at, kind: PointerDeviceKind.mouse);
          await mouse.moveBy(const Offset(4, 3));
          await tester.pump(const Duration(milliseconds: 60));
          await mouse.up();
          await mouse.removePointer();
          await tester.pump(const Duration(milliseconds: 500));
        }

        await slippingClick(tester.getCenter(find.byIcon(Symbols.pause_rounded)));
        expect(run.pauseWrites, ['yes'], reason: 'the pause button');
        player.handlePropertyChange('pause', true);
        await tester.pump(const Duration(milliseconds: 300));

        await slippingClick(const Offset(600, 300));
        expect(run.pauseWrites, ['yes', 'no'], reason: 'the picture itself');
      },
    );
  });
}
