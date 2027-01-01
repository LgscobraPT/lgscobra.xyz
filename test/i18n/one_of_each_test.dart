import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';

void main() {
  test('one hour, one film and one episode are not told as many', () async {
    final en = await AppLocale.en.build();
    expect(en.yearReview.hoursWatched(n: 1), 'hour watched');
    expect(en.yearReview.hoursWatched(n: 2), 'hours watched');
    expect(en.yearReview.minutesWatched(n: 1), 'minute watched');
    expect(en.people.films(n: 1), 'film');
    expect(en.people.films(n: 0), 'films');
    expect(en.people.episodes(n: 1), 'episode');
    expect(en.people.allSeen(n: 1), isNot(contains('1')));
    expect(en.people.allSeen(n: 8), contains('8'));

    final pt = await AppLocale.ptPt.build();
    expect(pt.yearReview.hoursWatched(n: 1), 'hora vista');
    expect(pt.people.films(n: 1), 'filme');
    expect(pt.people.episodes(n: 3), 'episódios');
  });

  test('every language can tell all of them', () async {
    for (final locale in AppLocale.values) {
      final t = await locale.build();
      for (final n in [0, 1, 2, 5, 21, 22]) {
        for (final words in [
          t.yearReview.hoursWatched(n: n),
          t.yearReview.minutesWatched(n: n),
          t.people.films(n: n),
          t.people.episodes(n: n),
          t.people.allSeen(n: n),
        ]) {
          expect(words.trim(), isNotEmpty, reason: '$n in ${locale.languageTag}');
        }
      }
    }
  });
}
