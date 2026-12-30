import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:plezy/badges/badge_case.dart';
import 'package:plezy/badges/badge_kind.dart';
import 'package:plezy/badges/badge_notice.dart';
import 'package:plezy/badges/badge_pin.dart';
import 'package:plezy/badges/badge_shelf.dart';
import 'package:plezy/badges/earned_badges.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/focus/covered_route_focus_boundary.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/screens/badges/badges_screen.dart';
import 'package:plezy/services/storage_service.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:provider/provider.dart';

import '../test_helpers/prefs.dart';

void main() {
  late BadgeCase badges;

  setUpAll(() => initializeDateFormatting('en'));

  setUp(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    resetSharedPreferencesForTest();
    badges = BadgeCase(profileId: 'viewer-1', prefs: (await StorageService.getInstance()).prefs, store: () => null);
  });

  Future<void> pump(WidgetTester tester, Widget child, {Size size = const Size(1280, 800)}) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(badges.dispose);
    await tester.pumpWidget(
      TranslationProvider(
        child: ChangeNotifierProvider<BadgeCase>.value(
          value: badges,
          child: InputModeTracker(
            child: MaterialApp(theme: monoTheme(MonoPalette.cobra), home: child),
          ),
        ),
      ),
    );
    // The server hears of what was earned a little later.
    await tester.pump(const Duration(seconds: 6));
  }

  Finder pin(BadgeKind kind, {bool earned = true}) =>
      find.byWidgetPredicate((widget) => widget is BadgePin && widget.kind == kind && widget.earned == earned);

  group('the page', () {
    for (final size in const [Size(1440, 810), Size(960, 540), Size(360, 740)]) {
      testWidgets('shows what is earned and what is not at $size', (tester) async {
        badges
          ..award(BadgeKind.nightOwl, at: DateTime(2026, 3, 7, 3), title: 'Film')
          ..count(BadgeKind.popcornForDinner, by: 27);
        await pump(tester, const BadgesScreen(), size: size);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('1 of 18'), findsOneWidget);
        expect(pin(BadgeKind.nightOwl), findsOneWidget);
        expect(find.text('Night owl'), findsOneWidget);
        expect(find.text('27 of 100'), findsOneWidget);
        // A secret one says no more than that it is there.
        expect(find.text('Secret'), findsNWidgets(BadgeKind.values.where((kind) => kind.secret).length));
        expect(find.text('Hiding from the family'), findsNothing);
      });
    }

    testWidgets('has something to say to someone without any', (tester) async {
      await pump(tester, const BadgesScreen());
      await tester.pumpAndSettle();
      expect(find.text('No badges yet'), findsOneWidget);
      expect(find.text('Still to get'), findsNothing);
    });

    testWidgets('takes a pin in hand, turns it, and puts it back', (tester) async {
      badges.award(BadgeKind.nightOwl, at: DateTime(2026, 3, 7, 3), title: 'Film');
      await pump(tester, const BadgesScreen());
      await tester.pumpAndSettle();
      final place = tester.getRect(pin(BadgeKind.nightOwl));

      await tester.tap(pin(BadgeKind.nightOwl));
      await tester.pumpAndSettle();
      expect(find.text('Earned on March 7, 2026 with Film'), findsOneWidget);
      expect(pin(BadgeKind.nightOwl, earned: false), findsOneWidget);
      final held = find.byWidgetPredicate(
        (widget) => widget is BadgePin && widget.kind == BadgeKind.nightOwl && widget.light != null,
      );
      expect(tester.getSize(held).width, greaterThan(place.width * 1.5));

      final hand = await tester.startGesture(tester.getCenter(held));
      await hand.moveBy(const Offset(30, 0));
      await hand.moveBy(Offset(tester.getSize(held).width, 0));
      await tester.pump();
      expect(find.byType(BadgePinBack), findsOneWidget);
      await hand.up();
      await tester.pumpAndSettle();
      expect(find.byType(BadgePinBack), findsNothing);

      await tester.tapAt(const Offset(20, 700));
      await tester.pumpAndSettle();
      expect(find.textContaining('Earned on'), findsNothing);
      expect(tester.getRect(pin(BadgeKind.nightOwl)), place);
    });

    testWidgets('works with the keys of a remote', (tester) async {
      badges.award(BadgeKind.nightOwl);
      await pump(tester, const BadgesScreen());
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.textContaining('Earned on'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.textContaining('Earned on'), findsNothing);
      expect(find.byType(BadgesScreen), findsOneWidget);
    });
  });

  testWidgets('Escape puts the pin back, then leaves the page, with the mouse as well', (tester) async {
    badges
      ..award(BadgeKind.nightOwl)
      ..award(BadgeKind.earlyBird);
    // As in a profile's session: the pin is held above all of its pages.
    final navigator = GlobalKey<NavigatorState>();
    await pump(
      tester,
      CoveredRouteFocusBoundary(
        child: Navigator(
          key: navigator,
          onGenerateRoute: (_) => MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('Home'))),
        ),
      ),
    );
    unawaited(openBadges(navigator.currentState!.overlay!.context));
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(pin(BadgeKind.nightOwl)));
    await tester.pumpAndSettle();
    await mouse.down(tester.getCenter(pin(BadgeKind.nightOwl)));
    await mouse.up();
    await tester.pumpAndSettle();
    expect(find.textContaining('Earned on'), findsOneWidget);
    await mouse.moveTo(const Offset(600, 300));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.textContaining('Earned on'), findsNothing);
    expect(find.byType(BadgesScreen), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(BadgesScreen), findsNothing);
  });

  testWidgets("someone else's badges are drawn from what their account keeps", (tester) async {
    final theirs = EarnedBadges.decode('{"night-owl":[1000,"Film"],"early-bird":[2000],"from-the-future":[3000]}');
    await pump(
      tester,
      Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: BadgeShelf(earned: theirs),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(BadgePin), findsNWidgets(2));
    // The latest comes first.
    expect(tester.getTopLeft(pin(BadgeKind.earlyBird)).dx, lessThan(tester.getTopLeft(pin(BadgeKind.nightOwl)).dx));
    await tester.tap(pin(BadgeKind.nightOwl));
    await tester.pumpAndSettle();
    expect(find.textContaining('with Film'), findsOneWidget);
  });

  group('the notice', () {
    final navigator = GlobalKey<NavigatorState>();

    Future<void> pumpNotice(WidgetTester tester, {Size size = const Size(1280, 800)}) => pump(
      tester,
      Scaffold(
        body: Stack(
          children: [
            Navigator(
              key: navigator,
              onGenerateRoute: (_) => MaterialPageRoute<void>(builder: (_) => const Center(child: Text('Home'))),
            ),
            Positioned.fill(child: BadgeNotice(navigator: navigator)),
          ],
        ),
      ),
      size: size,
    );

    testWidgets('tells once, leaves by itself, and is not in the way', (tester) async {
      await pumpNotice(tester);
      expect(find.text('New badge'), findsNothing);
      badges.award(BadgeKind.nightOwl);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 800));
      expect(find.text('New badge'), findsOneWidget);
      expect(find.text('Night owl'), findsOneWidget);
      expect(badges.untold, isEmpty);
      expect(find.text('Home').hitTestable(), findsOneWidget);
      await tester.pump(const Duration(seconds: 7));
      await tester.pumpAndSettle();
      expect(find.text('New badge'), findsNothing);
    });

    testWidgets('opens the pin, or the page when there are several', (tester) async {
      await pumpNotice(tester, size: const Size(360, 740));
      badges.award(BadgeKind.nightOwl);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 800));
      await tester.tap(find.text('Night owl'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Earned on'), findsOneWidget);
      await tester.tapAt(const Offset(20, 700));
      await tester.pumpAndSettle();

      badges.awardAll([
        for (final kind in const [BadgeKind.earlyBird, BadgeKind.tripleBill, BadgeKind.lightsOn, BadgeKind.nowWhat])
          (kind: kind, at: null, title: null),
      ]);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 800));
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('4 new badges'));
      await tester.pumpAndSettle();
      expect(find.byType(BadgesScreen), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
    });

    testWidgets('waits while another page lies over the profile', (tester) async {
      await pumpNotice(tester);
      final root = tester.state<NavigatorState>(find.byType(Navigator).first);
      root.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('Who is watching?'))));
      await tester.pumpAndSettle();
      badges.award(BadgeKind.nightOwl);
      await tester.pump(const Duration(seconds: 10));
      expect(badges.untold, [BadgeKind.nightOwl]);
      root.pop();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 4));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 800));
      expect(find.text('Night owl'), findsOneWidget);
      await tester.pump(const Duration(seconds: 8));
      await tester.pumpAndSettle();
    });
  });
}
