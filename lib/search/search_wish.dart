import 'package:flutter/foundation.dart';

import '../i18n/server_names.dart';
import '../media/media_kind.dart';
import '../media/time_pick.dart';
import 'title_index.dart';

/// One thing that was asked for in words, such as "from the 90s".
@immutable
sealed class WishPart {
  const WishPart();

  bool fits(SearchTitle title);
}

enum WantedKind { movie, show, anime }

class KindWish extends WishPart {
  const KindWish(this.kind);

  final WantedKind kind;

  /// As everywhere in the app, anime is no ordinary series.
  @override
  bool fits(SearchTitle title) => switch (kind) {
    WantedKind.movie => title.item.kind == MediaKind.movie,
    WantedKind.show => title.item.kind == MediaKind.show && !title.anime,
    WantedKind.anime => title.anime,
  };
}

/// A genre by its common English name, in lower case.
class GenreWish extends WishPart {
  const GenreWish(this.genre);

  final String genre;

  /// Series have genres that films have not: "Action & Adventure" is both.
  static const _within = {
    'action': {'action & adventure'},
    'adventure': {'action & adventure'},
    'science fiction': {'sci-fi & fantasy'},
    'fantasy': {'sci-fi & fantasy'},
    'war': {'war & politics'},
    'family': {'kids'},
  };

  @override
  bool fits(SearchTitle title) =>
      title.genres.contains(genre) || title.genres.any((_within[genre] ?? const {}).contains);
}

/// "Something to laugh".
class MoodWish extends WishPart {
  const MoodWish(this.mood);

  final Mood mood;

  @override
  bool fits(SearchTitle title) => mood.suits(title.genres) != null;
}

class YearsWish extends WishPart {
  const YearsWish({this.from, this.to});

  const YearsWish.decade(int first) : from = first, to = first + 9;

  final int? from;
  final int? to;

  /// The first year of the decade it is, or null when it is none.
  int? get decade => from != null && to == from! + 9 && from! % 10 == 0 ? from : null;

  @override
  bool fits(SearchTitle title) {
    final year = title.item.year;
    return year != null && year >= (from ?? year) && year <= (to ?? year);
  }
}

/// Of a film, or of an episode.
class LengthWish extends WishPart {
  const LengthWish({this.least, this.most});

  final Duration? least;
  final Duration? most;

  @override
  bool fits(SearchTitle title) {
    final length = Duration(milliseconds: title.item.durationMs ?? 0);
    return length > Duration.zero && length >= (least ?? length) && length <= (most ?? length);
  }
}

class UnseenWish extends WishPart {
  const UnseenWish();

  @override
  bool fits(SearchTitle title) => !title.item.isWatched && !title.item.hasActiveProgress;
}

class BestWish extends WishPart {
  const BestWish();

  static const _from = 7.8;

  @override
  bool fits(SearchTitle title) => (title.item.rating ?? 0) >= _from;
}

/// "Like Interstellar": the title is in what is left of the words.
class LikeWish extends WishPart {
  const LikeWish();

  @override
  bool fits(SearchTitle title) => true;
}

/// [part], and which letters of the text asked for it.
typedef WishWords = ({WishPart part, int start, int end});

/// What someone wants to see, read from the words they typed in English or
/// Portuguese: "comedies from the 90s", "filmes de terror por ver".
///
/// Whatever is no wish stays behind as [rest]: a name, most of the time.
class SearchWish {
  const SearchWish._(this.text, this.parts, this.rest);

  static const none = SearchWish._('', [], '');

  factory SearchWish.of(String text, {DateTime? now}) => _WishReader(text, now ?? DateTime.now()).read();

  final String text;
  final List<WishWords> parts;
  final String rest;

  bool get isEmpty => parts.isEmpty;
  bool get asksForAlike => parts.any((words) => words.part is LikeWish);

  bool fits(SearchTitle title) => parts.every((words) => words.part.fits(title));

  /// The text without what asked for [part].
  String without(WishWords part) {
    final before = text.substring(0, part.start).trimRight();
    final after = text.substring(part.end).trimLeft();
    final left = [before, after].where((side) => side.isNotEmpty).join(' ');
    // What only led up to it leads nowhere now.
    final shorter = SearchWish.of(left);
    return shorter.isEmpty && shorter.rest.isEmpty ? '' : left;
  }

  /// The titles that fit, the better ones and those not seen yet first.
  List<SearchTitle> pick(Iterable<SearchTitle> titles) {
    if (isEmpty) return const [];
    double worth(SearchTitle title) {
      final moods = [
        for (final words in parts)
          if (words.part case MoodWish(:final mood)) mood.suits(title.genres) ?? 0,
      ];
      final mood = moods.fold<double>(0, (sum, suits) => sum + suits);
      return title.weight + mood - (title.item.isWatched ? 1.5 : 0);
    }

    final names = <(String, int?)>{};
    final found = [
      for (final title in titles)
        if (fits(title) && names.add((foldWords(title.item.title ?? ''), title.item.year)))
          (title: title, worth: worth(title)),
    ]..sort((a, b) => b.worth.compareTo(a.worth));
    return [for (final one in found) one.title];
  }
}

class _Word {
  _Word(this.text, this.start, this.end);

  final String text;
  final int start;
  final int end;
}

typedef _Read = ({List<WishPart> parts, int words});

class _WishReader {
  _WishReader(this.text, this.now)
    : words = [
        for (final match in _wordPattern.allMatches(text))
          if (foldWords(match[0]!) case final word when word.isNotEmpty) _Word(word, match.start, match.end),
      ];

  static final _wordPattern = RegExp(r"[\p{L}\p{N}\p{M}'\u2019]+", unicode: true);

  final String text;
  final DateTime now;
  final List<_Word> words;

  SearchWish read() {
    final parts = <WishWords>[];
    final left = <_Word>[];
    var at = 0;
    while (at < words.length) {
      final read = _readAt(at);
      if (read == null) {
        left.add(words[at]);
        at++;
        continue;
      }
      // The words that lead up to a wish belong to it: "from the" 90s.
      var first = at;
      while (left.isNotEmpty && identical(left.last, words[first - 1]) && _leads.contains(left.last.text)) {
        left.removeLast();
        first--;
      }
      final start = words[first].start;
      for (final part in read.parts) {
        parts.add((part: part, start: start, end: words[at + read.words - 1].end));
      }
      at += read.words;
    }
    if (parts.isEmpty) return SearchWish._(text, const [], text.trim());
    // "with" and "by" say that a name follows, and are no part of it.
    while (left.isNotEmpty && _joins.contains(left.first.text)) {
      left.removeAt(0);
    }
    while (left.isNotEmpty && _joins.contains(left.last.text)) {
      left.removeLast();
    }
    return SearchWish._(text, parts, left.isEmpty ? '' : _between(left));
  }

  /// The words as they were typed; what stood between them is gone.
  String _between(List<_Word> left) => [for (final word in left) text.substring(word.start, word.end)].join(' ');

  String? _word(int at) => at < words.length ? words[at].text : null;

  _Read? _readAt(int at) => _readLength(at) ?? _readYears(at) ?? _readPhrase(at);

  _Read? _readPhrase(int at) {
    for (var count = _longestPhrase; count > 0; count--) {
      if (at + count > words.length) continue;
      final phrase = [for (var i = at; i < at + count; i++) words[i].text].join(' ');
      if (_phrases[phrase] case final parts?) {
        // "Like" is a wish only with something to be like.
        if (parts.first is LikeWish && at + count == words.length) continue;
        return (parts: parts, words: count);
      }
    }
    return null;
  }

  static final _time = RegExp(r'^(\d{1,3})(h|hr|hrs|m|min|mins)?(\d{1,2})?(?:m|min)?$');
  static const _hours = {'h', 'hr', 'hrs', 'hour', 'hours', 'hora', 'horas'};
  static const _minutes = {'m', 'min', 'mins', 'minute', 'minutes', 'minuto', 'minutos'};

  static const _most = [
    'less than',
    'shorter than',
    'no more than',
    'up to',
    'under',
    'below',
    'within',
    'max',
    'in',
    ...['com menos de', 'menos de', 'abaixo de', 'no maximo', 'ate', 'em'],
  ];
  static const _least = [
    'more than',
    'longer than',
    'at least',
    'over',
    'above',
    ...['com mais de', 'mais de', 'acima de', 'pelo menos'],
  ];

  static const _spelledHours = {
    ...{'an': 1, 'one': 1, 'two': 2, 'three': 3},
    ...{'uma': 1, 'duas': 2, 'tres': 3},
  };

  /// "Under 90 minutes", "menos de 2 horas", "up to 1h30", "under an hour".
  _Read? _readLength(int at) {
    int? lead(List<String> phrases) {
      for (final phrase in phrases) {
        final parts = phrase.split(' ');
        if (Iterable<int>.generate(parts.length).every((i) => _word(at + i) == parts[i])) return parts.length;
      }
      return null;
    }

    final most = lead(_most);
    final least = most == null ? lead(_least) : null;
    final from = at + (most ?? least ?? 0);
    // Only after "under" and the like: "One Hour Photo" is a film.
    final spelled = from == at || !_hours.contains(_word(from + 1)) ? null : _spelledHours[_word(from)];
    final match = _time.firstMatch(spelled?.toString() ?? _word(from) ?? '');
    if (match == null) return null;
    final number = int.parse(match[1]!);
    var unit = match[2];
    var used = from + 1;
    if (unit == null) {
      final next = _word(used);
      if (next == null || !(_hours.contains(next) || _minutes.contains(next))) return null;
      unit = next;
      used++;
    }
    var length = _hours.contains(unit) ? Duration(hours: number) : Duration(minutes: number);
    if (_hours.contains(unit)) {
      if (match[3] case final minutes?) {
        length += Duration(minutes: int.parse(minutes));
      } else if (const {'and', 'e'}.contains(_word(used)) && const {'half', 'meia'}.contains(_word(used + 1))) {
        length += const Duration(minutes: 30);
        used += 2;
      } else if (int.tryParse(_word(used) ?? '') case final minutes? when minutes < 60) {
        length += Duration(minutes: minutes);
        used++;
        if (_minutes.contains(_word(used))) used++;
      }
    }
    if (length < const Duration(minutes: 5) || length > const Duration(hours: 9)) return null;
    return (parts: [least == null ? LengthWish(most: length) : LengthWish(least: length)], words: used - at);
  }

  static final _fourDigits = RegExp(r'^(?:19|20)\d\d$');
  static final _decade = RegExp(r'^((?:19|20)?\d0)s$');
  static const _decadeWords = {
    ...{'fifties': 1950, 'sixties': 1960, 'seventies': 1970, 'eighties': 1980, 'nineties': 1990},
    ...{'cinquenta': 1950, 'sessenta': 1960, 'setenta': 1970, 'oitenta': 1980, 'noventa': 1990},
  };

  int? _year(int at) => _fourDigits.hasMatch(_word(at) ?? '') ? int.parse(_word(at)!) : null;

  static int _inFull(int year) => year >= 100
      ? year
      : year >= 30
      ? 1900 + year
      : 2000 + year;

  /// "1999", "the 90s", "anos 80", "after 2015", "2010 to 2015".
  _Read? _readYears(int at) {
    final word = _word(at)!;
    if (_decade.firstMatch(word) case final match?) {
      return (parts: [YearsWish.decade(_inFull(int.parse(match[1]!)))], words: 1);
    }
    if (_decadeWords[word] case final first?) return (parts: [YearsWish.decade(first)], words: 1);
    // "Anos 90", "década de 90", "década de noventa".
    if (const {'anos', 'decada'}.contains(word)) {
      final next = _word(at + 1) == 'de' ? at + 2 : at + 1;
      final number = int.tryParse(_word(next) ?? '');
      final first = _decadeWords[_word(next)] ?? (number == null || number % 10 != 0 ? null : _inFull(number));
      if (first != null) return (parts: [YearsWish.decade(first)], words: next + 1 - at);
    }
    if (const {'after', 'since', 'desde'}.contains(word)) {
      if (_year(at + 1) case final year?) {
        return (parts: [YearsWish(from: word == 'after' ? year + 1 : year)], words: 2);
      }
    }
    if (word == 'before' && _year(at + 1) != null) return (parts: [YearsWish(to: _year(at + 1)! - 1)], words: 2);
    if (word == 'antes' && _word(at + 1) == 'de' && _year(at + 2) != null) {
      return (parts: [YearsWish(to: _year(at + 2)! - 1)], words: 3);
    }
    if (word == 'depois' && _word(at + 1) == 'de' && _year(at + 2) != null) {
      return (parts: [YearsWish(from: _year(at + 2)! + 1)], words: 3);
    }
    if (word == 'a' && _word(at + 1) == 'partir' && _word(at + 2) == 'de' && _year(at + 3) != null) {
      return (parts: [YearsWish(from: _year(at + 3))], words: 4);
    }
    if (_year(at) case final year?) {
      if (const {'to', 'and', 'a', 'e', 'ate'}.contains(_word(at + 1))) {
        if (_year(at + 2) case final last? when last > year) {
          return (parts: [YearsWish(from: year, to: last)], words: 3);
        }
      }
      if (_year(at + 1) case final last? when last > year) return (parts: [YearsWish(from: year, to: last)], words: 2);
      return (parts: [YearsWish(from: year, to: year)], words: 1);
    }
    final fixed = switch ((word, _word(at + 1))) {
      ('this', 'year') || ('deste', 'ano') || ('este', 'ano') => YearsWish(from: now.year, to: now.year),
      ('last', 'year') || ('ano', 'passado') => YearsWish(from: now.year - 1, to: now.year - 1),
      _ => null,
    };
    return fixed == null ? null : (parts: [fixed], words: 2);
  }

  /// Words before a wish that only lead up to it.
  static const _leads = {
    ...{
      'the',
      'a',
      'an',
      'some',
      'any',
      'of',
      'from',
      'for',
      'and',
      'or',
      'that',
      'which',
      'are',
      'is',
      'i',
      'in',
      'to',
    },
    ...{'me', 'something', 'show', 'about', 'very', 'really', 'between'},
    ...{'um', 'uma', 'uns', 'umas', 'o', 'os', 'as', 'de', 'do', 'da', 'dos', 'das', 'e', 'ou', 'que', 'para', 'por'},
    ...{
      'algo',
      'alguma',
      'coisa',
      'mais',
      'com',
      'em',
      'no',
      'na',
      'nos',
      'nas',
      'sobre',
      'muito',
      'entre',
      'ser',
      'sao',
    },
  };

  /// Words beside a name that are no part of it.
  static const _joins = {
    ..._leads,
    ...{'with', 'by', 'starring', 'directed', 'featuring', 'actor', 'actress', 'director', 'movies', 'on'},
    ...{'ator', 'atriz', 'realizador', 'realizado', 'realizada', 'diretor', 'dirigido', 'tem', 'entra'},
  };

  static const _comedy = GenreWish('comedy');
  static const _romance = GenreWish('romance');

  static const Map<WishPart, List<String>> _said = {
    KindWish(WantedKind.movie): ['movie', 'movies', 'film', 'films', 'filme', 'filmes', 'longa metragem'],
    KindWish(WantedKind.show): ['series', 'serie', 'shows', 'tv', 'tv show', 'tv shows', 'tv series', 'programas'],
    KindWish(WantedKind.anime): ['anime', 'animes'],
    _comedy: ['comedies', 'comedias', 'comedia', 'comic'],
    GenreWish('drama'): ['drama', 'dramas'],
    GenreWish('thriller'): ['thriller', 'thrillers'],
    GenreWish('western'): ['western', 'westerns', 'faroeste', 'cowboys'],
    // As it was written before 2009, and still is by many.
    GenreWish('action'): ['accao'],
    GenreWish('crime'): ['crime', 'crimes', 'policial', 'policiais', 'mafia', 'gangsters'],
    GenreWish('documentary'): ['documentaries', 'documentarios', 'docs', 'documental'],
    GenreWish('animation'): ['animated', 'cartoon', 'cartoons', 'animado', 'animados', 'desenhos animados'],
    GenreWish('science fiction'): ['scifi', 'sci fi', 'ficcao cientifica', 'ficcao', 'space', 'espaco'],
    GenreWish('mystery'): ['mysteries', 'misterios', 'whodunit'],
    GenreWish('war'): ['guerras'],
    GenreWish('music'): ['musical', 'musicals', 'musicais'],
    _romance: ['romance', 'romances', 'love story', 'love stories', 'historia de amor', 'historias de amor'],
    GenreWish('horror'): ['terror', 'horror'],
    GenreWish('family'): ['familia'],
    MoodWish(Mood.laugh): [
      ...['funny', 'laugh', 'to laugh', 'make me laugh', 'makes me laugh', 'hilarious'],
      ...['rir', 'para rir', 'faz rir', 'fazem rir', 'engracado', 'engracados', 'engracada', 'engracadas', 'divertido'],
    ],
    MoodWish(Mood.cry): [
      ...['sad', 'cry', 'to cry', 'make me cry', 'makes me cry', 'tearjerker'],
      ...['triste', 'tristes', 'chorar', 'para chorar', 'faz chorar', 'fazem chorar'],
    ],
    MoodWish(Mood.scare): [
      ...['scary', 'scare', 'creepy', 'spooky', 'scare me'],
      ...['assustador', 'assustadores', 'susto', 'sustos', 'medo', 'mete medo', 'metem medo', 'para ter medo'],
    ],
    MoodWish(Mood.suspense): ['suspense', 'tense', 'tenso', 'suspenso'],
    MoodWish(Mood.romance): ['romantic', 'romantico', 'romanticos', 'romantica', 'romanticas', 'date night'],
    MoodWish(Mood.family): [
      ...['with the family', 'family night', 'for kids', 'with kids', 'kids'],
      ...['em familia', 'para criancas', 'com os miudos', 'para miudos', 'criancas'],
    ],
    MoodWish(Mood.trueStory): [
      ...['true story', 'true stories', 'based on a true story', 'real story', 'real stories', 'biopic'],
      ...['historia real', 'historias reais', 'factos reais', 'fatos reais', 'baseado em factos reais'],
      ...['baseados em factos reais', 'historia veridica'],
    ],
    LengthWish(most: Duration(minutes: 95)): ['short', 'quick', 'curto', 'curtos', 'curta', 'curtas', 'rapido'],
    LengthWish(least: Duration(minutes: 150)): ['long', 'epic', 'longo', 'longos', 'longa', 'longas'],
    YearsWish(to: 1989): [
      'old',
      'classic',
      'classics',
      'antigo',
      'antigos',
      'antiga',
      'antigas',
      'classico',
      'classicos',
    ],
    BestWish(): [
      ...['best', 'best rated', 'the best', 'top rated', 'highest rated', 'well rated', 'good', 'great'],
      ...['melhor', 'melhores', 'os melhores', 'as melhores', 'bem avaliados', 'bem avaliadas', 'bom', 'bons', 'boas'],
    ],
    UnseenWish(): [
      ...['unseen', 'unwatched', 'not seen', 'not watched', 'not seen yet', 'havent seen', 'i havent seen'],
      ...['havent watched', 'i havent watched', 'havent seen yet', 'i havent seen yet', 'never seen'],
      ...['por ver', 'nao vi', 'que nao vi', 'ainda nao vi', 'que ainda nao vi', 'nunca vi', 'que nunca vi'],
      ...['nao vistos', 'nao vistas'],
    ],
    LikeWish(): [
      ...['like', 'similar to', 'something like', 'more like', 'movies like', 'films like', 'shows like'],
      ...['parecido com', 'parecidos com', 'parecida com', 'parecidas com', 'parecido a', 'semelhante a', 'tipo'],
      ...['do genero de', 'ao estilo de', 'como'],
    ],
  };

  static final Map<String, List<WishPart>> _phrases = {
    // Every genre a server is known to have, in both languages.
    for (final MapEntry(key: word, value: genre) in knownServerGenres.entries) foldWords(word): [GenreWish(genre)],
    for (final MapEntry(key: part, value: phrases) in _said.entries)
      for (final phrase in phrases) phrase: [part],
    for (final phrase in ['new', 'recent', 'newest', 'novo', 'novos', 'nova', 'novas', 'recente', 'recentes'])
      phrase: [YearsWish(from: DateTime.now().year - 1)],
    for (final phrase in ['romcom', 'romcoms', 'rom com', 'rom coms', 'romantic comedy', 'romantic comedies'])
      phrase: const [_comedy, _romance],
    for (final phrase in ['comedia romantica', 'comedias romanticas']) phrase: const [_comedy, _romance],
  };

  static final int _longestPhrase = _phrases.keys.fold(1, (most, phrase) {
    final count = phrase.split(' ').length;
    return count > most ? count : most;
  });
}
