import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/widgets/language_choice.dart';
import 'package:plezy/widgets/language_flag.dart';
import 'package:plezy/widgets/language_reveal.dart';

import '../test_helpers/prefs.dart';

/// Reads the global `t`, as most of the app does, and nobody tells it to build.
class _Greeting extends StatelessWidget {
  const _Greeting();

  @override
  Widget build(BuildContext context) => Text(t.cinema.moreInfo);
}

ui.Image _sheet(Color color) {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawColor(color, BlendMode.src);
  return recorder.endRecording().toImageSync(400, 300);
}

void main() {
  late final String english;
  late final String portuguese;

  setUpAll(() async {
    english = (await AppLocale.en.build()).cinema.moreInfo;
    portuguese = (await AppLocale.ptPt.build()).cinema.moreInfo;
    await AppLocale.de.build();
  });

  setUp(() async {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    await SettingsService.getInstance();
    LocaleSettings.setLocaleSync(AppLocale.en);
  });

  /// Loading a language and saving the choice take real time, not test time.
  Future<void> pass(WidgetTester tester, {int frames = 40}) async {
    for (var i = 0; i < frames; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 2)));
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  Future<void> pump(WidgetTester tester, {bool still = false, double zoom = 1}) async {
    final size = tester.view.physicalSize / tester.view.devicePixelRatio / zoom;
    await tester.runAsync(LanguageFlag.weave);
    await tester.pumpWidget(
      TranslationProvider(
        child: InputModeTracker(
          child: MaterialApp(
            theme: monoTheme(MonoPalette.cobra),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: still),
              child: FittedBox(
                child: SizedBox.fromSize(
                  size: size,
                  child: LanguageReveal(child: child!),
                ),
              ),
            ),
            home: Scaffold(body: Column(children: [const LanguageChoice(), const _Greeting(), const TextField()])),
          ),
        ),
      ),
    );
  }

  final inEnglish = find.text('English');
  final inPortuguese = find.text('Português');
  Finder reveal() => find.byWidgetPredicate((w) => w is CustomPaint && w.painter is LanguageWavePainter);

  LanguageFlagPainter painterOf(WidgetTester tester, LanguageFlag flag) => tester
      .widgetList<CustomPaint>(find.byType(CustomPaint))
      .map((paint) => paint.painter)
      .whereType<LanguageFlagPainter>()
      .singleWhere((painter) => painter.flag == flag);
  double wind(WidgetTester tester, LanguageFlag flag) => painterOf(tester, flag).wind.value;
  Map<LanguageFlag, double> lit(WidgetTester tester) => {
    for (final flag in LanguageFlag.values) flag: painterOf(tester, flag).lit.value,
  };

  testWidgets('a press on a flag changes the language in place', (tester) async {
    await pump(tester);
    await tester.enterText(find.byType(TextField), 'typed before');

    await tester.tap(inPortuguese);
    await pass(tester, frames: 12);
    expect(LocaleSettings.currentLocale, AppLocale.ptPt);
    expect(find.text(portuguese), findsOneWidget);
    expect(reveal(), findsOneWidget, reason: 'pictures of the page flutter over the page itself');

    await pass(tester);
    expect(reveal(), findsNothing);
    expect(find.text('typed before'), findsOneWidget);
    expect(SettingsService.instance.read(SettingsService.appLocale), AppLocale.ptPt);

    await tester.tap(inEnglish);
    await pass(tester);
    expect(LocaleSettings.currentLocale, AppLocale.en);
    expect(find.text(english), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the flags stay in front of the wave, also on a television, which enlarges the app', (tester) async {
    await pump(tester, zoom: 2);
    await tester.tap(inPortuguese);
    await pass(tester, frames: 12);
    final wave = tester.widget<CustomPaint>(reveal()).painter! as LanguageWavePainter;
    final shown = tester.getRect(find.byType(LanguageChoice));
    expect(wave.inFront!.outerRect, Rect.fromLTRB(shown.left / 2, shown.top / 2, shown.right / 2, shown.bottom / 2));
    await pass(tester);
  });

  testWidgets('the wave does not get the picture that stays with the graphics thread', (tester) async {
    await pump(tester);
    final taken = <ui.Image>[];
    ui.Image.onCreate = taken.add;
    addTearDown(() => ui.Image.onCreate = null);
    await tester.tap(inPortuguese);

    LanguageWavePainter? painter;
    for (var i = 0; i < 40 && painter?.after == null; i++) {
      await pass(tester, frames: 1);
      painter = tester.widgetList<CustomPaint>(reveal()).firstOrNull?.painter as LanguageWavePainter?;
    }
    // The first is from toImageSync and only holds the page still. Drawing such
    // a one through a shader closed the app on Windows in 2.42.0, which no test
    // here can see.
    expect(taken, hasLength(3));
    expect(taken.first.debugDisposed, isTrue);
    expect(painter!.before.isCloneOf(taken[1]), isTrue);
    expect(painter.after!.isCloneOf(taken[2]), isTrue);
    await pass(tester);
  });

  testWidgets('presses during a switch do not start another', (tester) async {
    await pump(tester);
    for (var i = 0; i < 4; i++) {
      await tester.tap(i.isEven ? inPortuguese : inEnglish);
      await tester.pump(const Duration(milliseconds: 60));
    }
    await pass(tester);
    expect(LocaleSettings.currentLocale, AppLocale.ptPt);
    expect(tester.takeException(), isNull);
  });

  testWidgets('without animations the language changes at once', (tester) async {
    await pump(tester, still: true);
    await tester.tap(inPortuguese);
    await pass(tester, frames: 3);
    expect(find.text(portuguese), findsOneWidget);
    expect(reveal(), findsNothing);
  });

  testWidgets('a press on the language in use does nothing but move its flag', (tester) async {
    await pump(tester);
    await tester.pumpAndSettle();
    await tester.tap(inEnglish);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(wind(tester, LanguageFlag.unitedKingdom), inExclusiveRange(0, 1));
    expect(reveal(), findsNothing);
    await pass(tester);
    expect(LocaleSettings.currentLocale, AppLocale.en);
  });

  testWidgets('in a third language neither is lit, and either can be chosen', (tester) async {
    LocaleSettings.setLocaleSync(AppLocale.de);
    await pump(tester);
    expect(lit(tester), {LanguageFlag.unitedKingdom: 0, LanguageFlag.portugal: 0});
    await tester.tap(inPortuguese);
    await pass(tester);
    expect(LocaleSettings.currentLocale, AppLocale.ptPt);
    expect(lit(tester), {LanguageFlag.unitedKingdom: 0, LanguageFlag.portugal: 1});
  });

  testWidgets('the keyboard works it', (tester) async {
    await pump(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'English');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await pass(tester);
    expect(LocaleSettings.currentLocale, AppLocale.ptPt);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Português');
  });

  testWidgets('it tells which language is in use', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(tester);
    expect(
      tester.getSemantics(find.bySemanticsLabel('English')),
      isSemantics(isButton: true, hasCheckedState: true, isChecked: true),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('Português')),
      isSemantics(isButton: true, hasCheckedState: true, isChecked: false),
    );
    semantics.dispose();
    await tester.pumpAndSettle();
  });

  testWidgets('the wave leaves the new page behind it and keeps off the button', (tester) async {
    const before = Color(0xFFFF0000), after = Color(0xFF00FF00);
    const button = Rect.fromLTWH(20, 20, 180, 44);
    final (old, fresh) = (_sheet(before), _sheet(after));

    Future<Color Function(double x, double y)> paintAt(double progress, {bool fromRight = false}) async {
      final recorder = ui.PictureRecorder();
      LanguageWavePainter(
        before: old,
        after: fresh,
        progress: AlwaysStoppedAnimation(progress),
        fromRight: fromRight,
        inFront: RRect.fromRectAndRadius(button, const Radius.circular(15)),
        sheen: Colors.white,
      ).paint(Canvas(recorder), const Size(400, 300));
      final image = recorder.endRecording().toImageSync(400, 300);
      final pixels = (await tester.runAsync(() async => (await image.toByteData())!))!;
      return (x, y) {
        final at = (y.toInt() * 400 + x.toInt()) * 4;
        return Color.fromARGB(
          pixels.getUint8(at + 3),
          pixels.getUint8(at),
          pixels.getUint8(at + 1),
          pixels.getUint8(at + 2),
        );
      };
    }

    final start = await paintAt(0);
    expect([start(5, 5), start(200, 150), start(395, 295)], everyElement(before));

    final halfway = await paintAt(0.5);
    expect(halfway(3, 150).g, greaterThan(halfway(3, 150).r));
    expect(halfway(396, 280).r, greaterThan(halfway(396, 280).g));

    final other = await paintAt(0.5, fromRight: true);
    expect(other(396, 150).g, greaterThan(other(396, 150).r));

    final end = await paintAt(1);
    expect([end(5, 5), end(200, 150), end(395, 295)], everyElement(after));

    for (final painted in [start, halfway, end]) {
      expect(painted(button.center.dx, button.center.dy).a, 0, reason: 'the button itself shows');
    }
  });

  testWidgets('pointing at a flag makes it flutter once', (tester) async {
    await pump(tester);
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: ui.PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(inPortuguese));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(wind(tester, LanguageFlag.portugal), inExclusiveRange(0, 1));
    expect(wind(tester, LanguageFlag.unitedKingdom), anyOf(0, 1));
    await tester.pumpAndSettle();
  });
}
