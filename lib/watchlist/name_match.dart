import 'dart:math' as math;

import '../media/media_kind.dart';
import 'list_import.dart';
import 'watchlist_entry.dart';

/// A name as someone typed it, without what they noted around it.
class WrittenName {
  factory WrittenName(String written) {
    var text = written.trim();
    int? year;
    for (var before = ''; before != text;) {
      before = text;
      for (final note in _notes) {
        final match = note.firstMatch(text);
        if (match == null || plainTitle(text.substring(0, match.start)).isEmpty) continue;
        year ??= int.tryParse(RegExp(r'\b(?:19[5-9]|20[0-4])\d\b').firstMatch(match[0]!)?[0] ?? '');
        text = text.substring(0, match.start).trim();
      }
    }
    return WrittenName._(text, year);
  }

  WrittenName._(this.text, this.year) : words = _wordsOf(text);

  final String text;

  /// Tells a remake from the original.
  final int? year;
  final List<String> words;

  late final String folded = words.join();

  /// What to ask a site for, the best question first.
  late final List<String> questions = {
    text,
    text.split(RegExp(r'\s+[-–—|]\s*|\s*[|]\s+')).first.trim(),
    if (words.length > 1) words.take(words.length - 1).join(' '),
  }.where((question) => question.length > 1 || question == text).toList();

  /// The same for a name written without its spaces, as "chainsawman": every
  /// way to cut it in two, or in three for "onepunchman". Empty for a name with
  /// spaces, or too short or long for it.
  List<String> cutIn(int parts) {
    if (words.length != 1 || !_latin.hasMatch(folded) || folded.length < 7 || folded.length > 20) return const [];
    return [
      for (var first = 2; first <= folded.length - 2; first++)
        if (parts == 2)
          '${folded.substring(0, first)} ${folded.substring(first)}'
        else
          for (var second = first + 2; second <= folded.length - 3; second++)
            '${folded.substring(0, first)} ${folded.substring(first, second)} ${folded.substring(second)}',
    ];
  }

  /// Years, scores, episodes, seasons and remarks behind a name. A season is
  /// part of its series here, as it is on the server.
  static final _notes = [
    RegExp(r'\s*(?:\([^()]*\)|\[[^\[\]]*\])$'),
    RegExp(r'\s*[★☆⭐✓✔✅❌❤️]+$', unicode: true),
    RegExp(r'\s*[-–—:,]?\s+\d{1,2}(?:[.,]\d+)?\s*/\s*(?:5|10|100)$'),
    RegExp(r'\s*[-–—:,]?\s+\d{1,4}\s*/\s*\d{1,4}$'),
    RegExp(r'\s+[-–—:]\s*\d{1,2}(?:[.,]\d+)?$'),
    RegExp(
      r'[\s,:–—-]+(?:ep|eps|episode|episodes|epis[oó]dios?|cap|cap[ií]tulos?)\.?\s*\d+(?:\s*[-–/]\s*\d+)?$',
      caseSensitive: false,
    ),
    RegExp(r'[\s,:–—-]+\d+\s*(?:ep|eps|episodes|epis[oó]dios?)$', caseSensitive: false),
    RegExp(r'[\s,:–—-]+(?:s|t)\d{1,2}(?:\s*e\d+)?(?:\s*[-–,&+]\s*(?:s|t)?\d{1,2})*$', caseSensitive: false),
    RegExp(
      r'[\s,:–—-]+(?:seasons?|temporadas?)\s*\d{1,2}(?:\s*(?:[-–,&+]|and|to|e|a)\s*\d{1,2})*$',
      caseSensitive: false,
    ),
    RegExp(r'[\s,:–—-]+\d{1,2}(?:st|nd|rd|th|ª|º|a)?\s*(?:seasons?|temporadas?)$', caseSensitive: false),
    RegExp(r'[\s,:–—-]+(?:all seasons|todas as temporadas)$', caseSensitive: false),
    RegExp(r'\s+(?:19[5-9]|20[0-4])\d$'),
    RegExp(
      r'[\s,:–—-]+(?:watched|watching|finished|completed|dropped|ongoing|dub|sub|dubbed|subbed|visto|acabado|terminado)$',
      caseSensitive: false,
    ),
  ];
}

/// An anime with everything it is called.
class KnownAnime {
  KnownAnime({required this.entry, required List<String> titles, List<String> synonyms = const [], this.popularity = 0})
    : _titles = [
        for (final title in titles.map(_withoutTag).map(_wordsOf)) ...[
          title,
          // "Seven Deadly Sins".
          if (title.length > 2 && title.first == 'the') title.sublist(1),
        ],
      ],
      _synonyms = [for (final title in synonyms) _wordsOf(_withoutTag(title))];

  static KnownAnime? fromAniList(Map<String, dynamic> media) {
    final entry = readAniListMedia(media);
    if (entry == null) return null;
    return KnownAnime(
      entry: entry,
      titles: [...?(media['title'] as Map?)?.values].whereType<String>().toList(),
      synonyms: [...?media['synonyms'] as List?].whereType<String>().toList(),
      popularity: media['popularity'] as int? ?? 0,
    );
  }

  /// A suggestion of MyAnimeList, which tells only the title in Japan.
  static KnownAnime? fromMyAnimeList(Map<String, dynamic> suggestion) {
    final entry = readMyAnimeListSuggestion(suggestion);
    return entry == null ? null : KnownAnime(entry: entry, titles: [entry.title]);
  }

  final WatchlistEntry entry;
  final int popularity;
  final List<List<String>> _titles;
  final List<List<String>> _synonyms;

  late final Set<String> _allWords = {
    for (final title in _titles.followedBy(_synonyms)) ...title,
    for (final title in _titles) title.map((word) => word[0]).join(),
  };

  /// "Hunter x Hunter (2011)" and "JoJo's Bizarre Adventure (TV)" are called
  /// just that by everyone.
  static String _withoutTag(String title) => title.replaceFirst(RegExp(r'\s*\((?:TV|\d{4})\)$'), '');
}

/// The anime a name means, and how far that can be relied on.
class NameMatch {
  const NameMatch(this.entry, {this.sure = false, this.exact = false, this.guessed = false, this.score = 0});

  final WatchlistEntry entry;

  /// It is called so, and known well enough to be the one meant.
  final bool sure;

  /// The whole name is one of its titles.
  final bool exact;

  /// Only a part of the name fits.
  final bool guessed;
  final double score;
}

const _called = 1.3;
const _alsoCalled = 0.95;
const _startsSo = 0.9;
const _hasIt = 0.8;
const _isTheStart = 0.78;
const _hasTheWords = 0.75;

/// How many people must know an anime of which a name is only a part: anyone
/// would write the whole title of an obscure one.
int _knownBy(double fit) => switch (fit) {
  <= _hasTheWords => 50000,
  <= _hasIt => 5000,
  _ => 0,
};

/// The one of [anime] that [name] means, or null when none is called anything
/// like it. Between two that fit the better known one is meant.
NameMatch? bestAnime(WrittenName name, Iterable<KnownAnime> anime) {
  NameMatch? best;
  for (final candidate in anime) {
    final fit = _fit(name, candidate);
    if (fit == 0 || candidate.popularity < _knownBy(fit)) continue;
    final year = candidate.entry.year;
    final score =
        fit +
        0.15 * math.log(candidate.popularity + 10) / math.ln10 +
        (candidate.entry.kind == MediaKind.show ? 0.05 : 0) +
        (name.year == null || year == null
            ? 0
            : (name.year! - year).abs() <= 1
            ? 0.4
            : -0.3);
    if (best != null && best.score >= score) continue;
    best = NameMatch(
      candidate.entry,
      sure: fit > _hasIt && candidate.popularity >= 2000,
      exact: fit >= _alsoCalled,
      guessed: fit <= _hasIt,
      score: score,
    );
  }
  return best;
}

double _fit(WrittenName name, KnownAnime anime) {
  final wanted = name.folded;
  if (wanted.isEmpty) return 0;
  final phrase = ' ${name.words.join(' ')} ';
  var best = 0.0;
  void atLeast(double fit) => best = math.max(best, fit);

  for (final title in anime._titles) {
    if (title.join() == wanted) return _called;
    // SAO, FMAB, DBZ.
    if (wanted.length >= 2 && title.length > 1 && title.map((word) => word[0]).join() == wanted) atLeast(_alsoCalled);
  }
  for (final title in anime._titles.followedBy(anime._synonyms)) {
    final folded = title.join();
    if (folded.isEmpty) continue;
    if (folded == wanted) atLeast(_alsoCalled);
    if (wanted.length >= 2 && _startsWith(title, name.words)) atLeast(_startsSo);
    if (wanted.length >= 5) {
      if (folded.startsWith(wanted)) atLeast(_startsSo);
      final whole = likeness(wanted, folded);
      if (whole >= 0.8) atLeast(_alsoCalled * whole);
      if (title.length > name.words.length) {
        final start = likeness(wanted, title.take(name.words.length).join());
        if (start >= 0.8) atLeast(_startsSo * start);
      }
    }
    if (title.length > 1 && _startsWith(name.words, title) && folded.length >= wanted.length * 0.6) {
      atLeast(_isTheStart);
    }
    // Written without spaces, as Japanese is.
    if (wanted.length >= 2 && !_latin.hasMatch(wanted) && folded.contains(wanted)) atLeast(_hasIt);
    if (wanted.length >= 4 && ' ${title.join(' ')} '.contains(phrase)) atLeast(_hasIt);
  }
  if (best < _hasTheWords && wanted.length >= 4 && name.words.every((word) => _isAmong(word, anime._allWords))) {
    best = _hasTheWords;
  }
  return best;
}

final _latin = RegExp('[a-z]');

bool _startsWith(List<String> title, List<String> start) {
  if (start.length > title.length) return false;
  for (var i = 0; i < start.length; i++) {
    if (title[i] != start[i]) return false;
  }
  return true;
}

bool _isAmong(String word, Set<String> words) =>
    words.contains(word) || word.length >= 5 && words.any((other) => likeness(word, other) >= 0.8);

/// How alike two words are, from 0 to 1: the part of the longer one that need
/// not be retyped to get the other.
double likeness(String a, String b) {
  final longer = math.max(a.length, b.length);
  if (longer == 0) return 1;
  if ((a.length - b.length).abs() > longer * 0.3) return 0;
  var row = List.generate(b.length + 1, (index) => index);
  for (var i = 1; i <= a.length; i++) {
    final next = List.filled(b.length + 1, i);
    for (var j = 1; j <= b.length; j++) {
      final changed = row[j - 1] + (a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1);
      next[j] = math.min(changed, math.min(row[j], next[j - 1]) + 1);
    }
    row = next;
  }
  return 1 - row.last / longer;
}

/// Letters and digits only, in lower case and without accents, so that
/// "Pokemon" is "Pokémon".
String plainTitle(String title) => _wordsOf(title).join();

List<String> _wordsOf(String title) {
  final plain = StringBuffer();
  for (final rune in title.toLowerCase().runes) {
    final letter = String.fromCharCode(rune);
    plain.write(_plainLetters[letter] ?? letter);
  }
  return [
    for (final word in plain.toString().split(RegExp(r'[^\p{L}\p{N}\p{M}]+', unicode: true)))
      if (word.isNotEmpty) word,
  ];
}

final _plainLetters = {
  for (final MapEntry(:key, :value) in const {
    'a': 'àáâãäåā',
    'c': 'çćč',
    'e': 'èéêëēě',
    'i': 'ìíîïī',
    'n': 'ñń',
    'o': 'òóôõöøō',
    's': 'šś',
    'u': 'ùúûüū',
    'x': '×✕',
    'y': 'ýÿ',
    'z': 'žźż',
    '': "'’‘`´",
    ' and ': '&',
  }.entries)
    for (final letter in value.split('')) letter: key,
};
