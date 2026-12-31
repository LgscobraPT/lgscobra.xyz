import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/services/device_performance.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/widgets/spoiler_veil.dart';

import '../test_helpers/media_items.dart';
import '../test_helpers/prefs.dart';
import '../test_helpers/theme.dart';

MediaItem _episode({String id = 'e1', int? viewCount}) => testMediaItem(
  id: id,
  backend: MediaBackend.jellyfin,
  kind: MediaKind.episode,
  title: 'The Cave',
  viewCount: viewCount,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    SpoilerPeeks.instance.clear();
    await SettingsService.getInstance();
  });

  double sigmaOf(WidgetTester tester, Finder child) => tester
      .renderObject<RenderSpoilerBlur>(find.ancestor(of: child, matching: find.byType(SpoilerBlur)).first)
      .sigma
      .dx;

  final picture = find.byKey(const ValueKey('picture'));
  final story = find.text('She strikes before she looks.');

  Widget card(MediaItem item, {bool tapToSee = false}) => SpoilerArea(
    item: item,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SpoilerVeil(
          child: SizedBox(
            key: ValueKey('picture'),
            width: 160,
            height: 90,
            child: ColoredBox(color: Colors.red),
          ),
        ),
        SizedBox(
          width: 300,
          child: SpoilerStory(tapToSee: tapToSee, child: const Text('She strikes before she looks.')),
        ),
      ],
    ),
  );

  Future<void> pump(WidgetTester tester, Widget child, {bool still = false}) => tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(extensions: [testMonoTokens]),
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: still),
        child: Scaffold(
          body: Align(alignment: Alignment.topLeft, child: child),
        ),
      ),
    ),
  );

  Future<TestGesture> mouse(WidgetTester tester) async {
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: const Offset(700, 500));
    addTearDown(gesture.removePointer);
    return gesture;
  }

  testWidgets('an episode comes into focus under the mouse, bit by bit, and blurs again after it', (tester) async {
    await pump(tester, card(_episode()));
    final before = sigmaOf(tester, picture);
    expect(before, greaterThan(5));
    expect(sigmaOf(tester, story), greaterThan(3));

    final gesture = await mouse(tester);
    await gesture.moveTo(tester.getCenter(picture));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(sigmaOf(tester, picture), inExclusiveRange(0, before));
    await tester.pumpAndSettle();
    expect(sigmaOf(tester, picture), 0);
    expect(sigmaOf(tester, story), 0);

    await gesture.moveTo(const Offset(700, 500));
    await tester.pumpAndSettle();
    expect(sigmaOf(tester, picture), before);
  });

  testWidgets('a card the page scrolls under a mouse that stands still gives nothing away', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await pump(
      tester,
      SizedBox(
        height: 300,
        child: ListView(controller: controller, children: [const SizedBox(height: 300), card(_episode())]),
      ),
    );
    final gesture = await mouse(tester);
    await gesture.moveTo(const Offset(100, 250));
    controller.jumpTo(60);
    await tester.pumpAndSettle();
    expect(sigmaOf(tester, picture), greaterThan(5));

    await gesture.moveBy(const Offset(2, 0));
    await tester.pumpAndSettle();
    expect(sigmaOf(tester, picture), 0);
  });

  testWidgets('watched episodes, films and a switched off shield are left alone', (tester) async {
    await pump(tester, card(_episode(viewCount: 1)));
    expect(sigmaOf(tester, picture), 0);

    final film = testMediaItem(id: 'f', backend: MediaBackend.jellyfin, kind: MediaKind.movie, title: 'Sintel');
    await pump(tester, card(film));
    expect(find.byType(SpoilerBlur), findsNothing);

    await pump(tester, card(_episode()));
    expect(sigmaOf(tester, picture), greaterThan(5));
    await SettingsService.instance.write(SettingsService.hideSpoilers, false);
    await tester.pumpAndSettle();
    expect(sigmaOf(tester, picture), 0);
  });

  testWidgets('a tap on the story shows the episode where there is no mouse', (tester) async {
    await pump(tester, card(_episode(), tapToSee: true));
    expect(find.text(t.spoilers.tapToSee), findsOneWidget);

    await tester.tap(find.text(t.spoilers.tapToSee), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(sigmaOf(tester, picture), 0);
    expect(sigmaOf(tester, story), 0);
    expect(SpoilerPeeks.instance.contains(_episode()), isTrue);

    SpoilerPeeks.instance.hide(_episode());
    await tester.pumpAndSettle();
    expect(sigmaOf(tester, picture), greaterThan(5));
  });

  testWidgets('another episode in the same place starts hidden, and marking one watched clears it', (tester) async {
    SpoilerPeeks.instance.show(_episode());
    await pump(tester, card(_episode()));
    expect(sigmaOf(tester, picture), 0);
    await pump(tester, card(_episode(id: 'e2')));
    expect(sigmaOf(tester, picture), greaterThan(5));
    await pump(tester, card(_episode(id: 'e2', viewCount: 1)));
    await tester.pumpAndSettle();
    expect(sigmaOf(tester, picture), 0);
  });

  testWidgets('a hidden story is not read aloud', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(tester, card(_episode()));
    expect(find.bySemanticsLabel(t.spoilers.hidden), findsOneWidget);
    expect(find.bySemanticsLabel('She strikes before she looks.'), findsNothing);

    SpoilerPeeks.instance.show(_episode());
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(t.spoilers.hidden), findsNothing);
    expect(find.bySemanticsLabel('She strikes before she looks.'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('without animations it is there at once', (tester) async {
    await pump(tester, card(_episode()), still: true);
    final gesture = await mouse(tester);
    await gesture.moveTo(tester.getCenter(picture));
    await tester.pump();
    expect(sigmaOf(tester, picture), 0);
  });

  testWidgets('a weak box gets a plain cover in place of a blur', (tester) async {
    DevicePerformance.debugReset(autoReduced: true);
    addTearDown(DevicePerformance.debugReset);
    await pump(tester, card(_episode()));
    expect(find.byType(SpoilerBlur), findsNothing);
    double shownOf(Finder child) => tester
        .widget<FadeTransition>(find.ancestor(of: child, matching: find.byType(FadeTransition)).first)
        .opacity
        .value;
    final cover = find.byIcon(Symbols.visibility_off_rounded);
    expect(shownOf(cover), 1);
    expect(shownOf(story), 0);

    SpoilerPeeks.instance.show(_episode());
    await tester.pumpAndSettle();
    expect(shownOf(cover), 0);
    expect(shownOf(story), 1);
  });
}
