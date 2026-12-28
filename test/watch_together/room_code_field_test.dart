import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openwatchparty/openwatchparty.dart' as owp;
import 'package:plezy/focus/key_event_utils.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/watch_together/providers/watch_together_provider.dart';
import 'package:plezy/watch_together/screens/watch_together_screen.dart';
import 'package:plezy/watch_together/widgets/room_code_field.dart';
import 'package:plezy/watch_together/widgets/watch_room_sections.dart';

import '../test_helpers/prefs.dart';
import '../test_helpers/watch_room_harness.dart';

void _codeTest(String description, Future<void> Function(WidgetTester tester, WatchRoomHarness world) body) {
  testWidgets(description, (tester) async {
    final world = WatchRoomHarness(tester);
    try {
      await body(tester, world);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await world.close();
    }
  });
}

/// Opens the page the code boxes are on.
Future<void> _openPage(WidgetTester tester, WatchTogetherProvider provider) async {
  await tester.pumpWidget(watchTestApp(provider, home: const WatchTestLauncher(screen: WatchTogetherScreen())));
  await tester.tap(find.text(WatchTestLauncher.label));
  await settleWatchFrames(tester);
  await tester.ensureVisible(find.byType(RoomCodeField));
  await tester.pump();
}

TextEditingValue _field(WidgetTester tester) => tester.widget<TextField>(find.byType(TextField)).controller!.value;

Future<String> _type(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await tester.pump();
  return _field(tester).text;
}

Future<void> _tap(WidgetTester tester, String label) async {
  await tester.tap(find.descendant(of: find.byType(RoomCodeField), matching: find.text(label)));
  await settleWatchFrames(tester);
}

void main() {
  setUp(() async {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    await SettingsService.getInstance();
    LocaleSettings.setLocaleSync(AppLocale.en);
    PlatformDetector.debugSetIsDesktopOSOverride(false);
    TvDetectionService.debugSetAppleTVOverride(false);
  });

  tearDown(() {
    PlatformDetector.debugSetIsDesktopOSOverride(null);
    TvDetectionService.debugSetAppleTVOverride(null);
    BackKeyCoordinator.clear();
  });

  _codeTest('a typed code is kept as K7M-Q2X: upper case, separators dropped, six symbols at most', (
    tester,
    world,
  ) async {
    await _openPage(tester, world.guest());

    expect(await _type(tester, 'k'), 'K');
    expect(await _type(tester, 'k7m'), 'K7M');
    expect(await _type(tester, 'k7mq'), 'K7M-Q');
    expect(find.byWidgetPredicate((w) => w is RoomCodeBoxes && w.symbols == 'K7MQ'), findsOneWidget);

    // A symbol typed in the middle keeps the caret after it.
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(text: 'K7xM-Q', selection: TextSelection.collapsed(offset: 3)),
    );
    await tester.pump();
    expect(_field(tester), const TextEditingValue(text: 'K7X-MQ', selection: TextSelection.collapsed(offset: 3)));

    // No room code holds a zero, so this one does not go on to join.
    expect(await _type(tester, 'k7m\u2013q0xyz'), 'K7M-Q0X', reason: 'a dash is a separator, and six is all');
  });

  _codeTest('the sixth symbol joins the room by itself', (tester, world) async {
    final host = world.host();
    await world.settle(host.createRoom());
    final guest = world.guest();
    await _openPage(tester, guest);

    await tester.enterText(find.byType(TextField), 'k7mq2x');
    await world.until(() => guest.isConnected, 'the guest is in');
    await settleWatchFrames(tester);
    expect(find.byType(RoomCodeField), findsNothing);
    expect(find.textContaining(t.watchTogether.hostedBy(name: 'Anna')), findsOneWidget);
    expect(world.relay.sent('join'), hasLength(1));
  });

  _codeTest('Paste joins with the code out of an invite; one without a code says so', (tester, world) async {
    final host = world.host();
    await world.settle(host.createRoom());
    final guest = world.guest();
    await _openPage(tester, guest);

    mockWatchClipboard(contents: 'See you at 8, bring snacks');
    await _type(tester, 'K7M');
    await _tap(tester, t.watchTogether.paste);
    expect(find.text(t.watchTogether.noCodeInClipboard), findsOneWidget);
    expect(_field(tester).text, 'K7M', reason: 'the typed code stays');

    mockWatchClipboard(contents: roomInvite('K7M-Q2X', title: 'Alien'));
    await _tap(tester, t.watchTogether.paste);
    await world.until(() => guest.isConnected, 'the guest is in');
  });

  test('the code is found in the invite and in a message written around it', () {
    expect(roomCodeIn(roomInvite('K7M-Q2X')), 'K7MQ2X');
    expect(roomCodeIn('  k7mq2x\n'), 'K7MQ2X');
    expect(roomCodeIn('room: K7M\u2011Q2X'), 'K7MQ2X', reason: 'a non-breaking hyphen is a separator');
    expect(roomCodeIn('Movie starts at 8, the code is k7m-q2x'), 'K7MQ2X');
    expect(roomCodeIn('See you at 8, bring snacks'), isNull);
  });

  _codeTest('a code that cannot be one is refused in place, without asking the relay', (tester, world) async {
    final host = world.host();
    await world.settle(host.createRoom());
    final guest = world.guest();
    await _openPage(tester, guest);

    await _type(tester, 'K7M-Q0X');
    expect(find.text(t.watchTogether.errors.invalidCode), findsOneWidget);

    await _type(tester, 'K7M-Q2');
    expect(find.text(t.watchTogether.errors.invalidCode), findsNothing, reason: 'editing clears the error');
    await _tap(tester, t.watchTogether.joinRoom);
    expect(find.text(t.watchTogether.errors.invalidCode), findsOneWidget);

    expect(world.relay.sent('join'), isEmpty);
    expect(guest.isInSession, isFalse);
  });

  _codeTest('the relay refusals show under the boxes, and the code stays for another try', (tester, world) async {
    final host = world.host();
    await world.settle(host.createRoom());
    final guest = world.guest();
    await _openPage(tester, guest);

    Future<void> refused(Future<void> Function() attempt, String code, String text) async {
      await attempt();
      await world.until(() => find.text(text).evaluate().isNotEmpty, 'the page says "$text"');
      expect(_field(tester).text, code);
      expect(guest.isInSession, isFalse);
    }

    // The relay holds one room, K7M-Q2X.
    await refused(() => _type(tester, 'abc-def'), 'ABC-DEF', t.watchTogether.errors.roomNotFound);

    host.setLocked(true);
    await world.until(() => host.isLocked, 'the room is locked');
    await refused(() => _type(tester, 'k7m-q2x'), 'K7M-Q2X', t.watchTogether.errors.roomLocked);

    world.relay.refuseJoins = owp.ErrorCode.roomFull;
    await refused(() => _tap(tester, t.watchTogether.joinRoom), 'K7M-Q2X', t.watchTogether.errors.roomFull);
    world.relay.refuseJoins = 'no_such_code';
    await refused(() => _tap(tester, t.watchTogether.joinRoom), 'K7M-Q2X', t.watchTogether.errors.generic);

    world.relay.refuseJoins = null;
    host.setLocked(false);
    await world.until(() => !host.isLocked, 'the room is open');
    await _tap(tester, t.watchTogether.joinRoom);
    await world.until(() => guest.isConnected, 'the guest is in');
  });

  for (final (name, back) in [
    ('Cancel', (WidgetTester tester) => _tap(tester, t.common.cancel)),
    ('leaving the page', (WidgetTester tester) => tester.binding.handlePopRoute()),
  ]) {
    _codeTest('$name while the relay is still answering stops the join', (tester, world) async {
      final host = world.host();
      await world.settle(host.createRoom());
      final guest = world.guest();
      await _openPage(tester, guest);
      world.relay.holdJoins = true;

      await _type(tester, 'K7M-Q2X');
      await world.until(() => world.relay.sent('join').isNotEmpty, 'the join reached the relay');
      await tester.pump();
      expect(find.text(t.watchTogether.joiningRoom), findsOneWidget);
      await back(tester);
      await settleWatchFrames(tester);

      world.relay.releaseJoins();
      await world.wait(const Duration(seconds: 1));
      expect(guest.isInSession, isFalse, reason: 'the user backed out of the join');
      expect(host.participantCount, 1);
    });
  }
}
