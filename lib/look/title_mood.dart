import '../i18n/server_names.dart';
import 'picture_tones.dart';

/// What being in the world of a title feels like. It picks the lettering of
/// the page and what drifts through its picture.
enum TitleMood {
  /// Stars one flies past.
  space('Look Space', size: 0.84, spacing: -0.3),

  /// Embers over a fire.
  fire('Look Fire', size: 1.02, spacing: 0.4),

  /// Rain at night.
  night('Look Night', size: 1.06),

  /// Fog, and a light that fails.
  dread('Look Dread', size: 1.16, spacing: 0.3),

  /// Lights out of focus.
  tender('Look Tender', size: 1.1),

  /// Confetti.
  playful('Look Playful', size: 1.02),

  /// Sparks of magic.
  wonder('Look Wonder', size: 0.94),

  /// Petals in the wind. Anime of every mood has its lettering.
  anime('Look Anime', size: 0.98),

  /// Dust in the beam of a projector.
  real('Look Real', size: 1.06);

  const TitleMood(this.font, {required this.size, this.spacing = 0});

  /// Family in pubspec.yaml, for headings. Letters it lacks, such as Cyrillic
  /// ones, come from the font of the system.
  final String font;

  /// Brings the letters of each font to the same size on the page.
  final double size;
  final double spacing;

  /// The mood of a title with these [genres], in the order the server has them
  /// and in any way it writes them. The picture breaks a tie: an action film is
  /// fire in the desert and a flight in space.
  static TitleMood of(Iterable<String> genres, {bool isAnime = false, PictureTones? tones}) {
    final points = List<double>.filled(values.length, 0);
    void add(Map<TitleMood, double> gains, double share) {
      for (final MapEntry(:key, :value) in gains.entries) {
        points[key.index] += value * share;
      }
    }

    final names = [for (final genre in genres) commonServerName(genre)];
    // What stands first says most.
    var share = 1.0;
    for (final name in names) {
      final gains = _gains[name];
      if (gains == null) continue;
      add(gains, share);
      if (share > 0.45) share -= 0.15;
    }
    // Nobody throws confetti over a body.
    if (names.any(_sinister.contains)) points[playful.index] *= 0.4;
    if (isAnime) {
      // Drama and jokes are petals there; what is darker than that still shows.
      points[anime.index] += 2 + points[playful.index] + points[tender.index];
      points[playful.index] = points[tender.index] = 0;
      for (final mood in const [space, night, dread]) {
        points[mood.index] *= 1.6;
      }
    }
    if (tones != null) {
      final Tone(:hue, :chroma) = tones.accent;
      if (tones.isGrey) {
        add(const {real: 1.2}, 1);
      } else if (hue > 15 && hue < 105 && chroma > 0.08) {
        add(const {fire: 1}, 1);
      } else if (hue > 180 && hue < 300 && tones.ground.light < 0.6) {
        add(const {space: 0.5, night: 0.6}, 1);
      }
    }
    var best = real;
    for (final mood in values) {
      if (points[mood.index] > points[best.index]) best = mood;
    }
    return best;
  }

  /// Whether these [genres] and the name a title has at home make it an anime,
  /// for one that no library or genre of its server calls that.
  static bool isJapaneseAnimation(Iterable<String> genres, String? originalTitle) =>
      originalTitle != null && isAnimation(genres) && _japanese.hasMatch(originalTitle);

  static bool isAnimation(Iterable<String> genres) => genres.any((genre) => commonServerName(genre) == 'animation');

  /// Hiragana, katakana and kanji.
  static final _japanese = RegExp('[\u3040-\u30FF\u4E00-\u9FFF]');

  static const _sinister = {'crime', 'horror', 'thriller', 'war'};

  static const Map<String, Map<TitleMood, double>> _gains = {
    'action': {fire: 2},
    'action & adventure': {fire: 2, wonder: 0.5},
    'adventure': {fire: 1, wonder: 1},
    'animation': {playful: 1.2, wonder: 1},
    'anime': {anime: 1.5},
    'biography': {real: 2.5},
    'comedy': {playful: 2.2},
    'crime': {night: 3},
    'documentary': {real: 5},
    'drama': {tender: 1.2},
    'family': {playful: 2.4},
    'fantasy': {wonder: 3},
    'food': {real: 1},
    'game show': {playful: 2},
    'history': {real: 2.5},
    'horror': {dread: 4},
    'kids': {playful: 3},
    'martial arts': {fire: 2},
    'music': {tender: 1.5, playful: 0.5},
    'musical': {tender: 1.5, playful: 0.8},
    'mystery': {night: 2},
    'news': {real: 2},
    'psychological': {night: 1, dread: 1.5},
    'reality': {playful: 1.5},
    'romance': {tender: 3},
    'school': {playful: 1},
    'sci-fi & fantasy': {space: 1.5, wonder: 2},
    'science fiction': {space: 3},
    'slice of life': {tender: 2},
    'soap': {tender: 2},
    'sport': {fire: 1.5},
    'supernatural': {dread: 1, wonder: 1.5},
    'suspense': {night: 2},
    'thriller': {night: 2},
    'travel': {real: 2},
    'war': {fire: 3},
    'war & politics': {fire: 1.5, real: 1},
    'western': {fire: 3},
  };
}
