import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/screens/people/page/person_year.dart';

void main() {
  test('the longest run of days, over months and the clock change', () {
    List<({DateTime day, Duration watched})> days(List<DateTime> days) => [
      for (final day in days) (day: day, watched: const Duration(hours: 1)),
    ];
    expect(PersonYear.longestRun(const []), 0);
    expect(PersonYear.longestRun(days([DateTime(2026, 5, 1)])), 1);
    expect(
      PersonYear.longestRun(
        days([
          DateTime(2026, 1, 1),
          DateTime(2026, 1, 2),
          DateTime(2026, 1, 4),
          for (var day = 27; day <= 34; day++) DateTime(2026, 3, day),
          DateTime(2026, 10, 24),
          DateTime(2026, 10, 25),
          DateTime(2026, 10, 26),
        ]),
      ),
      8,
    );
  });
}
