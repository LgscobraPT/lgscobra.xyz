import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/models/transcode_quality_preset.dart';
import 'package:plezy/services/film_relay.dart';
import 'package:plezy/utils/platform_detector.dart';

import '../../test_helpers/pump.dart';
import '../../test_helpers/server_limit_harness.dart';

/// A film played as it is goes through the relay on a computer, and the relay
/// ends with the player.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final harness = ServerLimitHarness();
  setUp(() async {
    await harness.setUp();
    FilmRelay.debugDisabled = false;
    PlatformDetector.debugSetIsDesktopOSOverride(true);
  });
  tearDown(() async {
    PlatformDetector.debugSetIsDesktopOSOverride(null);
    await harness.tearDown();
  });

  Future<bool> listens(WidgetTester tester, Uri address) async => (await tester.runAsync(() async {
    try {
      (await Socket.connect(address.host, address.port)).destroy();
      return true;
    } on SocketException {
      return false;
    }
  }))!;

  testWidgets('the player gets the film through a relay that ends with it', (tester) async {
    late Uri address;
    await runServerLimitPlayer(
      tester,
      harness: harness,
      preset: TranscodeQualityPreset.original,
      refuses: (_, _) => false,
      body: (run) async {
        await pumpUntil(tester, () => run.loadfileUrls.isNotEmpty);
        address = Uri.parse(run.loadfileUrls.single);
        expect(address.host, InternetAddress.loopbackIPv4.address);
        expect(await listens(tester, address), isTrue);
      },
    );
    for (var i = 0; i < 20 && await listens(tester, address); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    }
    expect(await listens(tester, address), isFalse);
  });
}
