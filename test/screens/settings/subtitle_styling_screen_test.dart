import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/models/subtitle_style.dart';
import 'package:plezy/screens/settings/subtitle_styling_screen.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/services/subtitle_look.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/widgets/subtitle_sample.dart';

import '../../test_helpers/prefs.dart';

void main() {
  late SettingsService settings;

  setUp(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    settings = await SettingsService.getInstance();
  });

  Future<void> open(WidgetTester tester, {Size size = const Size(1200, 1000)}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(theme: monoTheme(MonoPalette.dark), home: const SubtitleStylingScreen()));
    await tester.pumpAndSettle();
  }

  final words = find.byWidgetPredicate((it) => it is SubtitleSample && it.text == t.subtitleStyles.example);
  SubtitleLook onStage(WidgetTester tester) => tester.widget<SubtitleSample>(words).look;

  testWidgets('the scene shows the style that is pointed at, and keeps the one that is pressed', (tester) async {
    await open(tester);
    expect(onStage(tester), SubtitleLook.of(SubtitleStyle.classic));

    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: Offset.zero);
    addTearDown(gesture.removePointer);
    await gesture.moveTo(tester.getCenter(find.text('Arthouse')));
    await tester.pumpAndSettle();
    expect(onStage(tester), SubtitleLook.of(SubtitleStyle.arthouse));
    expect(settings.read(SettingsService.subtitleStyle), SubtitleStyle.classic);

    await gesture.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(onStage(tester), SubtitleLook.of(SubtitleStyle.classic));

    await tester.tap(find.text('Comic book'));
    await tester.pumpAndSettle();
    await gesture.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(onStage(tester), SubtitleLook.of(SubtitleStyle.comic));
    expect(settings.read(SettingsService.subtitleStyle), SubtitleStyle.comic);
  });

  testWidgets('the words stand in the lower part of the scene', (tester) async {
    await open(tester);
    final scene = find.ancestor(of: words, matching: find.byType(ClipRRect)).first;
    expect(tester.getCenter(words).dx, tester.getCenter(scene).dx);
    expect(tester.getTopLeft(words).dy, greaterThan(tester.getCenter(scene).dy));
    expect(tester.getBottomLeft(words).dy, lessThan(tester.getBottomLeft(scene).dy));
  });

  testWidgets('a change by hand shows in the scene and becomes a look of its own', (tester) async {
    await open(tester, size: const Size(412, 892));
    expect(find.text('Yours'), findsNothing);

    await tester.scrollUntilVisible(
      find.text(t.subtitlingStyling.bold),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.subtitlingStyling.bold));
    await tester.pumpAndSettle();
    expect(onStage(tester).bold, isTrue);

    await tester.scrollUntilVisible(find.text('Yours'), -300, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Classic'));
    await tester.pumpAndSettle();
    expect(settings.read(SettingsService.subtitleBold), isFalse);

    await tester.tap(find.text('Yours'));
    await tester.pumpAndSettle();
    expect(settings.read(SettingsService.subtitleBold), isTrue);
  });
}
