import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/handoff/handoff_card.dart';
import 'package:plezy/handoff/handoff_desk.dart';
import 'package:plezy/handoff/handoff_notice.dart';
import 'package:plezy/handoff/spot.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/providers/multi_server_provider.dart';
import 'package:plezy/services/jellyfin_client.dart';
import 'package:plezy/services/multi_server_manager.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:provider/provider.dart';

import '../test_helpers/backend_client_fixtures.dart';
import '../test_helpers/handoff_house.dart';
import '../test_helpers/multi_server_fixtures.dart';
import '../test_helpers/prefs.dart';

const _film = 'film';
const _there = Duration(minutes: 40);

void main() {
  late HandoffHouse house;
  late HouseDevice tv;
  late HouseDevice here;
  late MultiServerManager manager;
  late MultiServerProvider servers;

  setUp(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    resetSharedPreferencesForTest();
    house = HandoffHouse();
    tv = await house.add('tv', SpotDeviceKind.tv);
    here = await house.add('here', SpotDeviceKind.pc);
    final client = JellyfinClient.forTesting(
      connection: testJellyfinConnection(),
      httpClient: MockClient(
        (_) async => http.Response(
          jsonEncode({'Id': _film, 'Name': 'Night Train', 'Type': 'Movie', 'ProductionYear': 2024}),
          200,
          headers: const {'content-type': 'application/json'},
        ),
      ),
    );
    manager = MultiServerManager()..debugRegisterJellyfinClientForTesting(client, online: true);
    servers = testMultiServerProvider(manager);
  });

  tearDown(() {
    servers.dispose();
    manager.dispose();
    tv.desk.dispose();
    here.desk.dispose();
  });

  Future<void> open(WidgetTester tester, {TargetPlatform platform = TargetPlatform.windows, Size? size}) async {
    tester.view
      ..physicalSize = size ?? const Size(1280, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      TranslationProvider(
        child: MultiProvider(
          providers: [
            ChangeNotifierProvider<MultiServerProvider>.value(value: servers),
            ChangeNotifierProvider<HandoffDesk?>.value(value: here.desk),
          ],
          child: InputModeTracker(
            child: MaterialApp(
              navigatorKey: navigator,
              theme: monoThemeUncached(MonoPalette.cobra).copyWith(platform: platform),
              home: Stack(
                children: [
                  const ColoredBox(color: Colors.black),
                  Positioned.fill(child: HandoffNotice(navigator: navigator)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> stopOnTv(WidgetTester tester) async {
    tv.plays(_film, _there);
    await tester.pump(const Duration(milliseconds: 100));
    tv.stops(_film, _there);
    // The answer of a server is read outside the time of the test.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 1));
  }

  final card = find.byType(HandoffCard);

  testWidgets('waits for someone to come, and then goes by itself', (tester) async {
    await open(tester);
    expect(card, findsNothing);
    await stopOnTv(tester);
    expect(card, findsOneWidget);
    expect(find.text('Carry on from 40:00'), findsOneWidget);

    // The living room is not where this computer is.
    for (var minute = 0; minute < 20; minute++) {
      await tester.pump(const Duration(minutes: 1));
    }
    expect(card, findsOneWidget);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(100, 100));
    addTearDown(mouse.removePointer);
    await mouse.moveTo(const Offset(120, 100));
    await tester.pump(const Duration(seconds: 25));
    expect(card, findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await tester.pump(const Duration(seconds: 1));
    expect(card, findsNothing);

    // Seen and left alone, it does not come back.
    await here.desk.look();
    await tester.pump(const Duration(seconds: 1));
    expect(card, findsNothing);
  });

  testWidgets('stays while the mouse is on it', (tester) async {
    await open(tester);
    await stopOnTv(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(10, 10));
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(card));
    await tester.pump(const Duration(seconds: 90));
    expect(card, findsOneWidget);
    await mouse.moveTo(const Offset(10, 10));
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(seconds: 1));
    expect(card, findsNothing);
  });

  testWidgets('on a phone it can be pushed away', (tester) async {
    await open(tester, platform: TargetPlatform.android, size: const Size(390, 844));
    await stopOnTv(tester);
    expect(card, findsOneWidget);
    await tester.fling(card, const Offset(0, 200), 900);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(card, findsNothing);
    expect(here.desk.offer, isNull);

    // Another film is another question.
    house.now = house.now.add(const Duration(minutes: 5));
    await stopOnTv(tester);
    expect(card, findsOneWidget);
    await tester.tap(find.text('Not now'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(card, findsNothing);
  });
}
