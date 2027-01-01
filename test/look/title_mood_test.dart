import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/look/picture_tones.dart';
import 'package:plezy/look/title_mood.dart';

const _cold = PictureTones(ground: Tone(0.2, 0.05, 250), accent: Tone(0.5, 0.12, 250), second: Tone(0.5, 0.1, 250));
const _warm = PictureTones(ground: Tone(0.3, 0.06, 60), accent: Tone(0.7, 0.16, 60), second: Tone(0.5, 0.1, 60));

void main() {
  test('every kind of title has its own mood', () {
    // Genres as TMDB gives them for the title in the comment.
    final titles = <(List<String>, TitleMood)>[
      (['Adventure', 'Drama', 'Science Fiction'], TitleMood.space), // Interstellar
      (['Action', 'Adventure', 'War'], TitleMood.fire), // 1917
      (['Crime', 'Drama', 'Thriller'], TitleMood.night), // Se7en
      (['Horror', 'Thriller'], TitleMood.dread), // The Shining
      (['Comedy', 'Drama', 'Romance', 'Music'], TitleMood.tender), // La La Land
      (['Comedy', 'Adventure'], TitleMood.playful), // Barbie
      (['Animation', 'Sci-Fi & Fantasy', 'Action & Adventure', 'Drama'], TitleMood.wonder), // Arcane
      (['Documentary'], TitleMood.real),
      (['History', 'Drama'], TitleMood.real),
      ([], TitleMood.real),
    ];
    for (final (genres, mood) in titles) {
      expect(TitleMood.of(genres), mood, reason: '$genres');
    }
  });

  test('understands genres in the language of the server', () {
    expect(TitleMood.of(['Terror']), TitleMood.dread);
    expect(TitleMood.of(['Ficção científica']), TitleMood.space);
  });

  test('throws no confetti over a body', () {
    // Parasite.
    expect(TitleMood.of(['Comedy', 'Thriller', 'Drama']), isNot(TitleMood.playful));
  });

  test('lets the picture break a tie', () {
    const genres = ['Action', 'Science Fiction'];
    expect(TitleMood.of(genres, tones: _warm), isNot(TitleMood.of(genres, tones: _cold)));
  });

  group('anime', () {
    test('has petals, unless it is darker than that', () {
      expect(
        TitleMood.of(['Animation', 'Action & Adventure', 'Sci-Fi & Fantasy'], isAnime: true),
        TitleMood.anime, // Demon Slayer
      );
      expect(TitleMood.of(['Animation', 'Romance', 'Drama'], isAnime: true), TitleMood.anime); // Your Name
      expect(TitleMood.of(const [], isAnime: true), TitleMood.anime);
      expect(TitleMood.of(['Animation', 'Science Fiction', 'Action'], isAnime: true), TitleMood.space); // Akira
      expect(TitleMood.of(['Crime', 'Mystery', 'Animation'], isAnime: true), TitleMood.night); // Monster
    });

    test('is known by its name at home where no library says so', () {
      expect(TitleMood.isJapaneseAnimation(['Animation', 'Family'], '千と千尋の神隠し'), isTrue);
      expect(TitleMood.isJapaneseAnimation(['Animation', 'Family'], 'Toy Story'), isFalse);
      expect(TitleMood.isJapaneseAnimation(['Animation'], null), isFalse);
      // Seven Samurai.
      expect(TitleMood.isJapaneseAnimation(['Action', 'Drama'], '七人の侍'), isFalse);
    });
  });
}
