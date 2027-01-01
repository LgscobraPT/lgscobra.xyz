import '../media/media_item.dart';
import '../media/media_item_types.dart';
import '../media/media_source_info.dart';
import '../mpv/mpv.dart';
import '../trailers/trailer_finder.dart' show isAnimeTitle;
import '../utils/language_codes.dart';
import '../utils/subtitle_forced_semantics.dart';

/// Kinds of titles people like to hear in different languages.
enum TitleKind {
  anime,
  animation,
  movie,
  series;

  static TitleKind? named(Object? name) => values.where((kind) => kind.name == name).firstOrNull;
}

/// What about a title decides how it is heard.
class TitleTraits {
  const TitleTraits(this.kind, {this.original});

  /// Of a film or a series. Its episodes say neither their genres nor where
  /// they are from.
  factory TitleTraits.of(MediaItem title) {
    final original = _originalLanguage(title);
    final drawn = title.genres?.any(_animationGenres.contains) ?? false;
    final kind = isAnimeTitle(title) || (drawn && original == 'ja')
        ? TitleKind.anime
        : drawn
        ? TitleKind.animation
        : title.isMovie
        ? TitleKind.movie
        : TitleKind.series;
    return TitleTraits(kind, original: original ?? (kind == TitleKind.anime ? 'ja' : null));
  }

  final TitleKind kind;

  /// The language it was made in, where that is certain.
  final String? original;

  static const _animationGenres = {'Animation', 'Animação', 'Animación', 'Zeichentrick', 'Animazione'};

  static final _scripts = <(RegExp, String)>[
    (RegExp('[\u3040-\u30ff]'), 'ja'),
    (RegExp('[\uac00-\ud7af]'), 'ko'),
    (RegExp('[\u0e00-\u0e7f]'), 'th'),
    (RegExp('[\u0900-\u097f]'), 'hi'),
    (RegExp('[\u0590-\u05ff]'), 'he'),
    (RegExp('[\u0370-\u03ff]'), 'el'),
  ];

  /// Countries where nearly everything is made in one language, by name and
  /// by code: a server gives either.
  static const _countries = {
    'en': {
      'United States of America', 'United States', 'USA', 'US', 'United Kingdom', 'UK', 'GB', 'Australia', 'AU', //
      'New Zealand', 'NZ', 'Ireland', 'IE',
    },
    'ja': {'Japan', 'JP'},
    'ko': {'South Korea', 'Korea', 'KR'},
    'fr': {'France', 'FR'},
    'es': {
      'Spain', 'ES', 'Mexico', 'MX', 'Argentina', 'AR', 'Colombia', 'CO', 'Chile', 'CL', //
    },
    'pt': {'Portugal', 'PT', 'Brazil', 'BR'},
    'de': {'Germany', 'DE', 'Austria', 'AT'},
    'it': {'Italy', 'IT'},
    'zh': {'China', 'CN', 'Taiwan', 'TW'},
    'da': {'Denmark', 'DK'},
    'sv': {'Sweden', 'SE'},
    'no': {'Norway', 'NO'},
    'pl': {'Poland', 'PL'},
    'tr': {'Turkey', 'TR'},
    'ru': {'Russia', 'RU'},
    'th': {'Thailand', 'TH'},
  };

  static String? _originalLanguage(MediaItem title) {
    final name = title.originalTitle;
    if (name != null) {
      for (final (script, language) in _scripts) {
        if (script.hasMatch(name)) return language;
      }
    }
    String? language;
    for (final country in title.countries ?? const <String>[]) {
      final spoken = _countries.entries.where((e) => e.value.contains(country)).firstOrNull?.key;
      // Made together by two countries: it could be in either language.
      if (spoken == null || (language != null && spoken != language)) return null;
      language = spoken;
    }
    return language;
  }

  Map<String, Object?> toJson() => {'kind': kind.name, 'original': ?original};

  static TitleTraits? fromJson(Object? json) => switch (json) {
    {'kind': final String name} when TitleKind.named(name) != null => TitleTraits(
      TitleKind.named(name)!,
      original: switch (json) {
        {'original': final String original} => original,
        _ => null,
      },
    ),
    _ => null,
  };
}

/// What a track is for, besides its language.
enum TrackUse {
  everyone,

  /// Subtitles for signs, songs and the odd foreign word only.
  signs,

  /// Subtitles that also write the sounds down.
  deaf,

  /// Sound that also tells what is seen.
  described,
}

/// A language someone wants to hear or read, and what matters besides it.
class TrackTaste {
  const TrackTaste(this.language, {this.region, this.use = TrackUse.everyone});

  /// No subtitles at all.
  static const off = TrackTaste('off');

  /// Whatever the title was made in.
  static const original = TrackTaste('original');

  /// Subtitles for signs alone, in whatever language has them.
  static const onlySigns = TrackTaste('any', use: TrackUse.signs);

  /// Two letters, where the language has them.
  final String language;

  /// Where it is spoken like that, such as `BR`, for the languages that
  /// differ enough to be dubbed twice.
  final String? region;
  final TrackUse use;

  bool get isOff => language == off.language;
  bool get isOriginal => language == original.language;
  bool get isSigns => use == TrackUse.signs;

  /// The sound [track] holds, or null where it names no language, or is
  /// people talking over the film.
  static TrackTaste? ofAudio(AudioTrack track) => _audio(track.language, track.title);

  static TrackTaste? ofAudioRow(MediaAudioTrack row) =>
      _audio(row.languageCode ?? row.language, row.title ?? row.displayTitle);

  static TrackTaste? ofSubtitle(SubtitleTrack track) =>
      _subtitle(track.language, track.title, forced: track.effectiveForced);

  static TrackTaste? ofSubtitleRow(MediaSubtitleTrack row) =>
      _subtitle(row.languageCode ?? row.language, row.title ?? row.displayTitle, forced: row.effectiveForced);

  static TrackTaste? _audio(String? code, String? title) {
    final words = _wordsOf(title);
    if (words.any(_commentary.contains)) return null;
    final described =
        words.any(_described.contains) || (words.contains('audio') && words.any(const {'description', 'ad'}.contains));
    return _spoken(code, words, use: described ? TrackUse.described : TrackUse.everyone);
  }

  static TrackTaste? _subtitle(String? code, String? title, {required bool forced}) {
    final words = _wordsOf(title);
    if (words.any(_commentary.contains)) return null;
    return _spoken(
      code,
      words,
      use: forced || words.any(_signs.contains)
          ? TrackUse.signs
          : words.any(_deaf.contains)
          ? TrackUse.deaf
          : TrackUse.everyone,
    );
  }

  static TrackTaste? _spoken(String? code, Set<String> words, {required TrackUse use}) {
    final parts = (code ?? '').toLowerCase().trim().split(RegExp('[-_]'));
    final brazilian = const {'pob', 'pb'}.contains(parts.first);
    final language = brazilian
        ? 'pt'
        : LanguageCodes.getIso6391Code(parts.first) ?? words.map((word) => _byName[word]).nonNulls.firstOrNull;
    if (language == null || language.isEmpty) return null;
    final named = _regions[language];
    final region = brazilian
        ? 'BR'
        : named?.entries
              .where((e) => parts.skip(1).any((part) => part.toUpperCase() == e.key) || words.any(e.value.contains))
              .firstOrNull
              ?.key;
    return TrackTaste(language, region: region, use: use);
  }

  static Set<String> _wordsOf(String? title) =>
      (title ?? '').toLowerCase().split(RegExp(r'[^\p{L}\p{N}]+', unicode: true)).where((w) => w.isNotEmpty).toSet();

  static const _commentary = {'commentary', 'commentaries', 'comentário', 'comentários', 'comentario', 'comentarios'};
  static const _described = {'descriptive', 'audiodescription', 'audiodescrição', 'audiodescripción'};
  static const _signs = {'signs', 'songs', 'forced', 'forçada', 'forçadas', 'forzados'};
  static const _deaf = {'sdh', 'cc', 'hi', 'hearing'};

  static const _regions = {
    'pt': {
      'BR': {'brazil', 'brasil', 'brazilian', 'brasileiro', 'brasileira', 'ptbr', 'br'},
      'PT': {'portugal', 'european', 'europeu', 'ptpt'},
    },
    'es': {
      'ES': {'spain', 'españa', 'castilian', 'castellano', 'european', 'europeo'},
      '419': {'latin', 'latino', 'latam', 'latinoamericano', 'latinoamérica', 'mexico', 'méxico'},
    },
    'zh': {
      'Hant': {'traditional', 'cht', '繁體', '繁体', '繁體中文', '繁体中文'},
      'Hans': {'simplified', 'chs', '简体', '簡體', '简体中文', '簡體中文'},
    },
  };

  static final Map<String, String> _byName = {
    for (final (:code, :name) in LanguageCodes.getAllLanguages()) name.toLowerCase(): code,
    'português': 'pt',
    'español': 'es',
    'français': 'fr',
    'deutsch': 'de',
    'italiano': 'it',
    '日本語': 'ja',
    '한국어': 'ko',
  };

  /// Whether both ask for the same thing, whatever the region.
  bool isLike(TrackTaste other) =>
      isSigns == other.isSigns &&
      (language == other.language ||
          (isSigns && (language == onlySigns.language || other.language == onlySigns.language)));

  /// How well a track of [other] does for this; null where it does not.
  int? _closeness(TrackTaste? other) {
    if (other == null || !isLike(other)) return null;
    return (region == other.region
            ? 4
            : region == null || other.region == null
            ? 2
            : 0) +
        (use == other.use ? 3 : 0);
  }

  /// The best of [rows] for this, or null where none will do. What the server
  /// [chosen] stays where it does as well as any other.
  T? bestOf<T extends Object>(Iterable<T> rows, TrackTaste? Function(T row) tasteOf, {T? chosen}) {
    T? best;
    var most = -1;
    for (final row in [?chosen, ...rows]) {
      final closeness = _closeness(tasteOf(row));
      if (closeness != null && closeness > most) {
        best = row;
        most = closeness;
      }
    }
    return best;
  }

  /// Such as `ja`, `pt-BR` or `en+signs`.
  String encode() => [language, if (region != null) '-$region', if (use != TrackUse.everyone) '+${use.name}'].join();

  static TrackTaste? decode(Object? encoded) {
    if (encoded is! String || encoded.isEmpty) return null;
    final [spoken, ...rest] = encoded.split('+');
    final [language, ...region] = spoken.split('-');
    if (language.isEmpty) return null;
    return TrackTaste(
      language,
      region: region.firstOrNull,
      use: TrackUse.values.where((use) => use.name == rest.firstOrNull).firstOrNull ?? TrackUse.everyone,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is TrackTaste && other.language == language && other.region == region && other.use == use;

  @override
  int get hashCode => Object.hash(language, region, use);

  @override
  String toString() => encode();
}
