import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/widgets/language_reveal.dart';
import 'package:plezy/widgets/language_switch.dart';

import '../test_helpers/prefs.dart';

/// Reads the global `t`, as most of the app does, and nobody tells it to build.
class _Greeting extends StatelessWidget {
  const _Greeting();

  @override
  Widget build(BuildContext context) => Text(t.cinema.moreInfo);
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

  Future<void> pump(WidgetTester tester, {bool still = false, FocusNode? focusNode}) => tester.pumpWidget(
    TranslationProvider(
      child: MaterialApp(
        theme: monoTheme(MonoPalette.cobra),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: LanguageReveal(child: child!),
        ),
        home: Scaffold(
          body: Column(
            children: [
              LanguageSwitch(focusNode: focusNode),
              const _Greeting(),
              const TextField(),
            ],
          ),
        ),
      ),
    ),
  );

  Finder reveal() => find.byWidgetPredicate((w) => w is CustomPaint && w.painter is LanguageRevealPainter);

  testWidgets('a press changes the language in place, and another changes it back', (tester) async {
    await pump(tester);
    await tester.enterText(find.byType(TextField), 'typed before');

    await tester.tap(find.byType(LanguageSwitch));
    await pass(tester, frames: 12);
    expect(LocaleSettings.currentLocale, AppLocale.ptPt);
    expect(find.text(portuguese), findsOneWidget);
    expect(reveal(), findsOneWidget, reason: 'the old page lies on top while the new one spreads');

    await pass(tester);
    expect(reveal(), findsNothing);
    expect(find.text('typed before'), findsOneWidget);
    expect(SettingsService.instance.read(SettingsService.appLocale), AppLocale.ptPt);

    await tester.tap(find.byType(LanguageSwitch));
    await pass(tester);
    expect(LocaleSettings.currentLocale, AppLocale.en);
    expect(find.text(english), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('presses during a switch do not start another', (tester) async {
    await pump(tester);
    for (var i = 0; i < 4; i++) {
      await tester.tap(find.byType(LanguageSwitch));
      await tester.pump(const Duration(milliseconds: 60));
    }
    await pass(tester);
    expect(LocaleSettings.currentLocale, AppLocale.ptPt);
    expect(tester.takeException(), isNull);
  });

  testWidgets('without animations the language changes at once', (tester) async {
    await pump(tester, still: true);
    await tester.tap(find.byType(LanguageSwitch));
    await pass(tester, frames: 3);
    expect(find.text(portuguese), findsOneWidget);
    expect(reveal(), findsNothing);
  });

  testWidgets('from a third language the pressed half counts', (tester) async {
    LocaleSettings.setLocaleSync(AppLocale.de);
    await pump(tester);
    await tester.tapAt(tester.getCenter(find.byType(LanguageSwitch)) - const Offset(16, 0));
    await pass(tester);
    expect(LocaleSettings.currentLocale, AppLocale.en);

    LocaleSettings.setLocaleSync(AppLocale.de);
    await pass(tester, frames: 2);
    await tester.tapAt(tester.getCenter(find.byType(LanguageSwitch)) + const Offset(16, 0));
    await pass(tester);
    expect(LocaleSettings.currentLocale, AppLocale.ptPt);
  });

  testWidgets('the keyboard works it', (tester) async {
    final node = FocusNode();
    addTearDown(node.dispose);
    await pump(tester, focusNode: node);
    node.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await pass(tester);
    expect(LocaleSettings.currentLocale, AppLocale.ptPt);
  });
}
