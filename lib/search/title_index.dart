import 'dart:math' as math;

import 'package:unorm_dart/unorm_dart.dart';

import '../media/media_item.dart';
import '../media/title_copies.dart';
import '../trailers/trailer_finder.dart';

final RegExp _marks = RegExp(r'\p{M}+', unicode: true);
final RegExp _apostrophes = RegExp("['\u2018\u2019\u02BC`]");
final RegExp _breaks = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

/// Letters that come apart into no plain letter and a mark.
const Map<String, String> _letters = {'ø': 'o', 'ł': 'l', 'đ': 'd', 'ß': 'ss', 'æ': 'ae', 'œ': 'oe', '&': ' and '};
final RegExp _odd = RegExp('[${_letters.keys.join()}]');

/// "I", "V" and "X" by themselves are as often a word as a number.
const Map<String, String> _numbers = {
  ...{'ii': '2', 'iii': '3', 'iv': '4', 'vi': '6', 'vii': '7', 'viii': '8', 'ix': '9'},
  ...{'two': '2', 'three': '3', 'four': '4', 'five': '5', 'six': '6', 'seven': '7', 'eight': '8'},
};

/// Say nothing about which title is meant.
const Set<String> _fillers = {
  ...{'the', 'a', 'an', 'of', 'and', 'to', 'in', 'on'},
  ...{'o', 'os', 'as', 'um', 'uma', 'de', 'do', 'da', 'dos', 'das', 'e', 'em', 'no', 'na'},
};

/// [text] as people type it: no capitals, no accents, no punctuation.
String foldWords(String text) {
  final plain = nfkd(
    text.toLowerCase(),
  ).replaceAll(_marks, '').replaceAllMapped(_odd, (match) => _letters[match[0]]!).replaceAll(_apostrophes, '');
  return plain.replaceAll(_breaks, ' ').trim();
}

/// The words of [text], and once more with its numbers as digits where that
/// makes a difference: "rocky 2" is "Rocky II".
List<List<String>> _readingsOf(String text) {
  final folded = foldWords(text);
  final words = folded.isEmpty ? const <String>[] : folded.split(' ');
  return [
    words,
    if (words.any(_numbers.containsKey)) [for (final word in words) _numbers[word] ?? word],
  ];
}

/// How many letters have to be added, left out, changed or swapped with their
/// neighbour to get from [typed] to [word], or with [begun] to how [word]
/// begins. Gives up above [most].
int lettersApart(String typed, String word, {bool begun = false, int most = 3}) {
  if (typed.length - word.length > most || (!begun && word.length - typed.length > most)) return most + 1;
  var before = <int>[];
  var above = List<int>.generate(word.length + 1, (column) => column);
  for (var row = 1; row <= typed.length; row++) {
    final line = List<int>.filled(word.length + 1, row);
    var least = row;
    for (var column = 1; column <= word.length; column++) {
      final same = typed.codeUnitAt(row - 1) == word.codeUnitAt(column - 1);
      var cost = math.min(math.min(above[column] + 1, line[column - 1] + 1), above[column - 1] + (same ? 0 : 1));
      if (row > 1 &&
          column > 1 &&
          typed.codeUnitAt(row - 1) == word.codeUnitAt(column - 2) &&
          typed.codeUnitAt(row - 2) == word.codeUnitAt(column - 1)) {
        cost = math.min(cost, before[column - 2] + 1);
      }
      line[column] = cost;
      least = math.min(least, cost);
    }
    if (least > most) return most + 1;
    before = above;
    above = line;
  }
  return begun ? above.reduce(math.min) : above.last;
}

/// Slips forgiven in a word of this length.
int _forgiven(int length) => length < 4
    ? 0
    : length < 8
    ? 1
    : 2;

class _Name {
  _Name(this.words) : text = words.join(' '), joined = words.join() {
    initials = {
      for (final kept in [words, words.where((word) => !_fillers.contains(word))])
        if (kept.length > 2) kept.map((word) => word[0]).join(),
    };
  }

  static List<_Name> of(Iterable<String> names) => [for (final words in names.expand(_readingsOf)) _Name(words)];

  final List<String> words;
  final String text;
  final String joined;

  /// "got" and "lotr", with and without the small words.
  late final Set<String> initials;
}

/// What was typed, ready to be compared with names.
class SearchText {
  SearchText(String typed) : _readings = _Name.of([typed]);

  final List<_Name> _readings;

  bool get isEmpty => _readings.first.words.isEmpty;

  /// Enough letters to tell one name from most others.
  bool get isLong => _readings.first.joined.length > 6;

  /// From this much on, all that was typed is in the name.
  static const whole = 700.0;

  /// The name is what was typed, or begins with it.
  static const begins = 880.0;

  /// The name is what was typed.
  static const exact = 985.0;

  /// From 0 to 1000: how sure it is that [name] is meant.
  double fits(String? name) => name == null || name.isEmpty ? 0 : _best(_Name.of([name]));

  double _best(List<_Name> names) {
    var best = 0.0;
    for (final typed in _readings) {
      for (final name in names) {
        best = math.max(best, _Fit(typed, name).score);
      }
    }
    return best;
  }
}

class _Fit {
  _Fit(_Name typed, this.name) : words = typed.words, text = typed.text, joined = typed.joined;

  final List<String> words;
  final String text;
  final String joined;
  final _Name name;

  double get score {
    if (words.isEmpty || name.words.isEmpty) return 0;
    if (name.text == text) return 1000;
    // "spiderman" and "Spider-Man", "walle" and "WALL·E".
    if (name.joined == joined) return SearchText.exact;
    final closeness = text.length / math.max(text.length, name.text.length);
    if (name.text.startsWith(text)) return 910 + 50 * closeness;
    if (joined.length > 2 && name.joined.startsWith(joined)) return SearchText.begins + 25 * closeness;
    if (_holdsAll()) {
      // Without its article it still begins with what was typed.
      final opens = name.words.indexOf(words.first) == name.words.indexWhere((word) => !_fillers.contains(word));
      return (opens ? 850 : 800) + 30 * closeness;
    }
    if (joined.length > 2 && name.initials.contains(joined)) return 780;
    if (joined.length > 3 && name.joined.contains(joined)) return SearchText.whole + 40 * closeness;
    return _nearly(closeness);
  }

  /// Every word is in the name, in any order; the last may be half typed.
  bool _holdsAll() {
    final left = List.of(name.words);
    for (final (place, word) in words.indexed) {
      final last = place == words.length - 1;
      var at = left.indexOf(word);
      if (at < 0 && last && word.length > 1) at = left.indexWhere((own) => own.startsWith(word));
      if (at < 0) return false;
      left.removeAt(at);
    }
    return true;
  }

  /// The name with its slips of the finger forgiven.
  double _nearly(double closeness) {
    if (joined.length < 4) return 0;
    // As one word first, where a missing space is no slip.
    final slips = math.min(_forgiven(joined.length), 2);
    final whole = lettersApart(joined, name.joined, begun: joined.length > 5, most: slips);
    if (whole <= slips) return 640 - 40.0 * whole + 40 * closeness;

    var total = 0;
    var certain = 0;
    for (final (place, word) in words.indexed) {
      final allowed = _forgiven(word.length);
      final begun = place == words.length - 1 && word.length > 3;
      var least = allowed + 1;
      for (final own in name.words) {
        least = math.min(least, lettersApart(word, own, begun: begun, most: allowed));
        if (least == 0) break;
      }
      if (least > allowed) return 0;
      total += least;
      if (!_fillers.contains(word)) certain += word.length - least;
    }
    return certain < 3 ? 0 : 560 - 40.0 * total + 40 * closeness;
  }
}

/// A film or series on the server, ready to be searched for.
class SearchTitle {
  SearchTitle(this.item, {required List<String> genres, this.reads = 0})
    : genres = List.unmodifiable(genres),
      anime = isAnimeTitle(item),
      _names = _Name.of({?item.title, ?item.originalTitle});

  final MediaItem item;

  /// By their common English name, in lower case.
  final List<String> genres;
  final bool anime;

  /// How often the world is reading about it.
  final int reads;

  final List<_Name> _names;

  double fits(SearchText text) => text._best(_names);

  /// Tells two titles apart that fit about as well.
  late final double weight = math.min(item.rating ?? 5.5, 8.5) + math.min(math.log(1 + reads) / math.ln10, 7) * 0.6;
}

typedef TitleFind = ({SearchTitle title, double fit});

/// Every film and series on the server, on this device, so that an answer is
/// there with the letter that asks for it.
class TitleIndex {
  TitleIndex(Iterable<SearchTitle> titles) : titles = List.unmodifiable(titles);

  final List<SearchTitle> titles;

  late final Map<String, SearchTitle> _byId = {for (final title in titles) title.item.id: title};

  SearchTitle? operator [](String id) => _byId[id];

  /// Titles that [text] may mean, best first. Those that only nearly fit are
  /// left out as soon as one really does.
  List<TitleFind> find(SearchText text, {int limit = 60}) {
    if (text.isEmpty) return const [];
    final found = <TitleFind>[];
    var sure = false;
    for (final title in titles) {
      final fit = title.fits(text);
      if (fit <= 0) continue;
      if (fit >= SearchText.whole) sure = true;
      found.add((title: title, fit: fit));
    }
    if (sure) found.removeWhere((find) => find.fit < SearchText.whole);
    // Within a few points the better known one is the likelier one.
    double rank(TitleFind find) => find.fit + find.title.weight * 3;
    found.sort((a, b) => rank(b).compareTo(rank(a)));
    final seen = <(String, int?, Object)>{};
    return [
      for (final find in found)
        // The same film can be in two libraries.
        if (seen.add((foldTitle(find.title.item.title ?? ''), find.title.item.year, find.title.item.kind))) find,
    ].take(limit).toList();
  }
}
