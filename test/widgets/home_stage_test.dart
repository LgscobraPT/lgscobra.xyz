import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/theme/aurora.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/widgets/home_stage.dart';

import '../test_helpers/media_items.dart';

void main() {
  // Its buttons say more than the English ones.
  setUpAll(() => LocaleSettings.setLocale(AppLocale.ptPt));
  tearDownAll(() => LocaleSettings.setLocale(AppLocale.en));

  const longTitle = 'The Extraordinary Voyage of the Northern Lighthouse Keepers and Their Impossible Signal';
  final items = [
    for (var i = 0; i < 6; i++)
      testMediaItem(
        id: 'm$i',
        title: i == 0 ? longTitle : 'Title $i',
        durationMs: 7200000,
        viewOffsetMs: i == 0 ? 5400000 : null,
        summary: 'A lighthouse keeper intercepts a signal that should not exist. ' * 5,
      ),
  ];

  Future<void> pump(WidgetTester tester, Size size, {List<MediaItem>? of}) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final index = ValueNotifier(0);
    final progress = ValueNotifier(0.0);
    addTearDown(index.dispose);
    addTearDown(progress.dispose);
    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          theme: monoTheme(MonoPalette.dark),
          home: Scaffold(
            body: Align(
              alignment: Alignment.topCenter,
              child: TitleStage(
                items: of ?? items,
                index: index,
                progress: progress,
                height: stageHeight(size),
                clientFor: (_) => null,
                onSelected: (value) => index.value = value,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final width in const [360.0, 700.0, 760.0, 900.0, 1002.0, 1280.0, 1920.0]) {
    testWidgets('a long title and its buttons stay clear of the pictures at $width', (tester) async {
      final size = Size(width, 720);
      await pump(tester, size);
      expect(tester.takeException(), isNull);

      final buttons = [
        for (final element in find.byType(AuroraButton).evaluate()) tester.getRect(find.byWidget(element.widget)),
        for (final element in find.byType(GlassButton).evaluate()) tester.getRect(find.byWidget(element.widget)),
      ];
      expect(buttons, hasLength(2));
      final waiting = find.byType(StageDeck).evaluate().isEmpty ? find.byType(StageMarks) : find.byType(StageDeck);
      final pictures = tester.getRect(waiting);
      for (final button in buttons) {
        expect(button.overlaps(pictures), isFalse, reason: '$button over $pictures');
        expect(button.right, lessThanOrEqualTo(width));
      }
      expect(buttons.first.overlaps(buttons.last), isFalse);
    });
  }

  testWidgets('a single title needs neither pictures nor marks', (tester) async {
    await pump(tester, const Size(1280, 720), of: [items.first]);
    expect(find.byType(StageDeck), findsNothing);
    expect(find.byType(StageMarks), findsNothing);
  });

  testWidgets('the pages turn by themselves only while they should', (tester) async {
    final stage = StageRotation(dwell: const Duration(seconds: 1));
    stage.update(count: 3, running: true);
    await tester.pump(const Duration(milliseconds: 1100));
    expect(stage.index.value, 1);

    stage.update(count: 3, running: false);
    await tester.pump(const Duration(seconds: 5));
    expect(stage.index.value, 1);

    stage
      ..show(2)
      ..update(count: 2, running: false);
    expect(stage.index.value, 0);
    stage.dispose();
  });
}
