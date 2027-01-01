import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/calendar/airing.dart';
import 'package:plezy/screens/calendar/day_picture.dart';
import 'package:plezy/theme/mono_theme.dart';

import '../test_helpers/prefs.dart';

void main() {
  setUp(resetSharedPreferencesForTest);

  Future<void> show(WidgetTester tester, String cover) => tester.pumpWidget(
    MaterialApp(
      theme: monoTheme(MonoPalette.dark),
      home: DayPicture(
        anime: CalendarAnime(id: cover.length, title: cover, state: AnimeState.airing, cover: cover),
        scene: null,
        open: 0,
        light: 1,
        openSize: const Size(700, 500),
        coverWidth: 240,
        melt: 40,
      ),
    ),
  );

  List<String?> covers(WidgetTester tester) => [
    for (final image in tester.widgetList<CoverImage>(find.byType(CoverImage))) image.cover,
  ];

  testWidgets('the cover before stays below the next one, so that a day is never empty', (tester) async {
    const first = 'https://example.org/1.jpg', second = 'https://example.org/22.jpg';
    await show(tester, first);
    expect(covers(tester), [first]);
    final shown = tester.element(find.byType(CoverImage));

    await show(tester, second);
    expect(covers(tester), [first, second]);
    expect(tester.element(find.byType(CoverImage).first), same(shown));

    // Only ever one of them, also on the way back.
    await show(tester, first);
    expect(covers(tester), [second, first]);
    await tester.pumpWidget(const SizedBox());
  });
}
