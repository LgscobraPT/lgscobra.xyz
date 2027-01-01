import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/subtitle_sync/subtitle_cues.dart';
import 'package:plezy/subtitle_sync/subtitle_matcher.dart';

import 'made_up_film.dart';

void main() {
  final film = MadeUpFilm();
  final three = [
    for (final start in [100.0, 600.0, 1100.0]) film.voices(start),
  ];
  final all = [for (var start = 0.0; start < film.seconds; start += 90) film.voices(start)];

  List<SubtitleCue> moved(double Function(double time) when) => [
    for (final line in film.lines)
      if (when(line.start) >= 0) (start: when(line.start), end: when(line.end)),
  ];

  for (final late in [0.0, 2.4, -7.3, 41.0]) {
    test('finds lines that are $late s late', () {
      final match = matchSubtitles(moved((time) => time + late), three)!;
      expect(match.isSure, isTrue);
      expect(match.fit.isSteady, isTrue);
      expect(match.fit.delayAt(0), closeTo(-late, 0.15));
    });
  }

  test('finds lines made for another speed', () {
    final match = matchSubtitles(moved((time) => (time - 3) * 23.976 / 25), all)!;
    expect(match.isSure, isTrue);
    for (final time in [200.0, 800.0, 1400.0]) {
      expect(match.fit.shownAt((time - 3) * 23.976 / 25), closeTo(time, 0.2));
    }
  });

  test('finds lines that jump halfway', () {
    final match = matchSubtitles(moved((time) => time < 700 ? time + 2 : time + 9), all)!;
    expect(match.isSure, isTrue);
    expect(match.fit.pieces, hasLength(2));
    expect(match.fit.delayAt(300), closeTo(-2, 0.15));
    expect(match.fit.delayAt(1200), closeTo(-9, 0.15));
    expect(match.fit.pieces.last.from, closeTo(700, 20));
  });

  test('is not sure about another film', () {
    for (final seed in [2, 3, 4]) {
      final match = matchSubtitles(MadeUpFilm(seed: seed).lines, three);
      expect(match?.isSure ?? false, isFalse, reason: 'film $seed');
    }
  });

  test('is not sure with a handful of lines', () {
    expect(matchSubtitles(film.lines.take(8).toList(), three)?.isSure ?? false, isFalse);
    expect(matchSubtitles(const [], three)?.isSure ?? false, isFalse);
  });

  group('where to listen', () {
    test('first around where one is', () {
      final parts = chooseStretches(film.lines, length: film.seconds, count: 3, near: 1200);
      expect(parts, hasLength(3));
      expect(parts.first.start, inInclusiveRange(940, 1410));
      expect({for (final part in parts) part.start ~/ 471}, hasLength(3), reason: 'spread over the film');
    });

    test('all of something short', () {
      expect(chooseStretches(film.lines, length: 60, count: 3), [(start: 0.0, seconds: 60.0)]);
    });

    test('then where it was not yet', () {
      final parts = unheardParts(three, from: 0, to: film.seconds);
      var heard = 3 * 90.0;
      for (final part in parts) {
        heard += part.seconds;
        for (final stretch in three) {
          expect(part.start >= stretch.end - 1 || part.start + part.seconds <= stretch.start + 1, isTrue);
        }
      }
      expect(heard, closeTo(film.seconds, 30));
    });
  });
}
