import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/tracks/habit_notice.dart';
import 'package:plezy/tracks/track_taste.dart';

import '../test_helpers/theme.dart';

void main() {
  setUp(() => LocaleSettings.setLocaleSync(AppLocale.en));

  Future<ValueNotifier<HabitNews?>> pump(WidgetTester tester) async {
    final news = ValueNotifier<HabitNews?>(null);
    addTearDown(news.dispose);
    await tester.pumpWidget(
      InputModeTracker(
        child: MaterialApp(
          theme: ThemeData(extensions: const [testMonoTokens]),
          home: Scaffold(body: HabitNotice(news: news)),
        ),
      ),
    );
    return news;
  }

  testWidgets('says what is new for a moment', (tester) async {
    final news = await pump(tester);
    expect(find.text('From now on'), findsNothing);
    news.value = HabitNews(TitleKind.anime, 'Anime in Japanese', onlyHere: () {});
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Anime in Japanese'), findsOneWidget);
    await tester.pump(const Duration(seconds: 7));
    await tester.pumpAndSettle();
    expect(find.text('Anime in Japanese'), findsNothing);
    expect(news.value, isNull);
  });

  testWidgets('one press keeps it to this title', (tester) async {
    final news = await pump(tester);
    var kept = 0;
    news.value = HabitNews(TitleKind.anime, 'Anime in Japanese', onlyHere: () => kept++);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Only this one'));
    await tester.pumpAndSettle();
    expect(kept, 1);
    expect(find.text('Anime in Japanese'), findsNothing);
  });

  testWidgets('goes at once when it is no longer so', (tester) async {
    final news = await pump(tester);
    news.value = HabitNews(TitleKind.anime, 'Anime in Japanese', onlyHere: () {});
    await tester.pumpAndSettle();
    news.value = null;
    await tester.pumpAndSettle();
    expect(find.text('Anime in Japanese'), findsNothing);
  });
}
