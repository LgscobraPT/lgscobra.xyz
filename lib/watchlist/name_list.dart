import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../media/media_kind.dart';
import '../models/catalog/catalog_item.dart';
import '../utils/app_logger.dart';
import '../utils/media_server_http_client.dart';
import 'list_import.dart';
import 'list_sites.dart';
import 'name_match.dart';
import 'watchlist_entry.dart';

/// More names than anyone types.
const _mostNames = 1000;

/// The names in a plain text file with one on each line, as written in
/// Notepad. Null when the file is something else, for [readListFile] to read.
List<String>? readNameList(Uint8List bytes) {
  if (bytes.length > 1024 * 1024) return null;
  final text = decodeListText(bytes);
  // No text file holds these; pictures, archives and documents do.
  if (text.contains(RegExp('[\u0000-\u0008\u000e-\u001f]'))) return null;
  if (text.startsWith(RegExp(r'[<{]|\[\s*[{\]]'))) return null;
  try {
    readCsvList(text);
    return null;
  } on UnreadableListException {
    // No column for a title: not a spreadsheet.
  }
  var lines = [
    for (final line in const LineSplitter().convert(text))
      if (line.trim().isNotEmpty) line.trim(),
  ];
  if (_areCounted(lines)) lines = [for (final line in lines) line.replaceFirst(_count, '')];
  final names = <String, String>{};
  for (final line in lines) {
    // "To watch:" is a heading.
    if (line.endsWith(':')) continue;
    final several = severalNames(line);
    for (final part in several.length > 3 ? several : [line]) {
      final name = part.replaceFirst(_bullet, '').trim();
      final folded = plainTitle(name);
      if (folded.isNotEmpty) names.putIfAbsent(folded, () => name);
    }
  }
  return names.values.take(_mostNames).toList();
}

/// The bullet, box or number people put in front of a name.
final _bullet = RegExp(
  r'^(?:[-*•–—>~+✓✔✅☐☑]+\s*|\[[ xX]?\]\s*|#?\d{1,3}\s*[.)]\s+|\d{1,3}[.)](?=\p{L})|#\d{1,3}\s+|\d{1,3}\s+[-–—:]\s+)+',
  unicode: true,
);
final _count = RegExp(r'^#?(\d{1,4})[\s.):–—-]+');

/// Whether the lines count up, "1 Naruto", "2 Bleach": then the numbers are
/// not a part of the names, as in "86" or "91 Days".
bool _areCounted(List<String> lines) {
  if (lines.length < 3) return false;
  final numbers = [for (final line in lines) int.tryParse(_count.firstMatch(line)?[1] ?? '')];
  var steps = 0;
  for (var i = 1; i < numbers.length; i++) {
    if (numbers[i] != null && numbers[i - 1] != null && numbers[i] == numbers[i - 1]! + 1) steps++;
  }
  return steps >= (lines.length - 1) * 0.7;
}

/// The names on a line that holds several, else the line itself.
List<String> severalNames(String line) => [
  for (final part in line.split(RegExp(r'\s*[,;\t|•]\s*|\s+[/+]\s+')))
    // A score or a count of episodes is no name.
    if (part.contains(RegExp(r'\p{L}', unicode: true))) part.trim(),
];

/// What the names of a list turned out to be: the titles, the names of which
/// only a part fits with what was taken for them, and the names nobody knows.
typedef FoundNames = ({
  List<ImportedTitle> titles,
  List<({String name, WatchlistEntry title})> guessed,
  List<String> unknown,
});

/// Finds out which anime, series or film each name means.
///
/// The search of MyAnimeList understands typos and short names, and AniList
/// tells everything its suggestions are called, fifty in one question, so that
/// a suggestion that is something else is noticed. The request page of the
/// server knows films and series that are no anime. What is left is searched
/// on AniList, which answers only thirty of those a minute.
class NameFinder {
  NameFinder({this.search, http.Client? client, this.wait = Future.delayed, this.onProgress})
    : _client = client ?? httpClient.inner;

  /// Null while the request page is not connected.
  final Future<List<CatalogItem>> Function(String name)? search;
  final http.Client _client;
  final Future<void> Function(Duration) wait;

  /// Called with how many names have been dealt with.
  final void Function(int done)? onProgress;

  static const _together = 40;
  static const _atOnce = 4;
  static const _perDetails = 50;
  static const _perSearch = 10;
  static const _mostWaits = 3;

  /// Each takes a handful of questions.
  static const _mostCuts = 40;

  /// Of the names nobody else knew. Three minutes' worth.
  static const _mostSearches = 90;

  final _known = <int, KnownAnime>{};
  var _answered = false;
  var _myAnimeListFailures = 0;

  Future<FoundNames> find(List<String> names) async {
    final matches = <String, NameMatch>{};
    await _match(names, matches);

    // Several names on one line, or a remark behind a dash. Only now, as names
    // have commas and dashes too.
    final parts = {
      for (final name in names)
        if (!matches.containsKey(name))
          if (severalNames(name) case final several when several.length > 1)
            name: several
          else if (name.split(RegExp(r'\s+[-–—]\s*')) case [final start, _, ...] when plainTitle(start).isNotEmpty)
            name: [start],
    };
    if (parts.isNotEmpty) await _match({for (final several in parts.values) ...several}.toList(), matches);
    if (names.isNotEmpty && !_answered) throw const ListSiteException(ListSiteProblem.unavailable);

    final written = {
      for (final name in names)
        if (parts[name] case final several? when several.any(matches.containsKey)) ...several else name,
    };
    return (
      titles: [
        for (final name in written)
          if (matches[name] case final match?) (title: match.entry, status: ListStatus.planned),
      ],
      guessed: [
        for (final name in written)
          if (matches[name] case final match? when match.guessed) (name: name, title: match.entry),
      ],
      unknown: [
        for (final name in written)
          if (!matches.containsKey(name)) name,
      ],
    );
  }

  Future<void> _match(List<String> names, Map<String, NameMatch> matches) async {
    final doubtful = <String>[];
    var asked = 0;
    for (final group in _inGroups(names, _together)) {
      final written = {for (final name in group) name: WrittenName(name)};
      final suggestions = <String, List<Map<String, dynamic>>>{};
      await _each(group, (name) async => suggestions[name] = await _suggestions(written[name]!.questions));
      await _learn(suggestions.values);
      for (final name in group) {
        final items = suggestions[name]!;
        final match =
            bestAnime(written[name]!, [
              for (final item in items) ?_known[item['id']] ?? KnownAnime.fromMyAnimeList(item),
            ]) ??
            _trusted(items);
        if (match != null) matches[name] = match;
        if (match == null || !match.sure) doubtful.add(name);
      }
      asked += group.length;
      onProgress?.call(asked - doubtful.length);
    }

    await _matchWithoutSpaces(names, matches);
    doubtful.removeWhere((name) => matches[name]?.sure ?? false);

    if (search case final search?) {
      await _each(doubtful, (name) async {
        final match = _bestItem(WrittenName(name), await _ask(search, name), anime: matches[name]);
        if (match != null) matches[name] = match;
      });
    }

    final left = [
      for (final name in doubtful)
        if (!matches.containsKey(name)) name,
    ];
    var done = names.length - left.length;
    onProgress?.call(done);
    for (final group in _inGroups(left.take(_mostSearches).toList(), _perSearch)) {
      try {
        final written = [for (final name in group) WrittenName(name)];
        final answers = await _searchAniList([for (final name in written) name.text]);
        for (final (index, name) in group.indexed) {
          final match = bestAnime(written[index], [for (final media in answers[index]) ?KnownAnime.fromAniList(media)]);
          if (match != null) matches[name] = match;
        }
      } on ListSiteException {
        appLogger.w('AniList did not answer; some names of the list may stay unknown');
        break;
      }
      onProgress?.call(done += group.length);
    }
  }

  Future<void> _matchWithoutSpaces(List<String> names, Map<String, NameMatch> matches) async {
    var cut = 0;
    for (final name in names) {
      final written = WrittenName(name);
      for (final parts in [2, 3]) {
        final match = matches[name];
        final questions = written.cutIn(parts);
        if (questions.isEmpty || (parts == 2 ? match?.exact ?? false : match != null)) break;
        if (++cut > _mostCuts) return;
        final suggestions = <List<Map<String, dynamic>>>[];
        await _each(questions, (question) async => suggestions.add(await _suggestions([question])));
        await _learn(suggestions);
        final better = bestAnime(written, {
          for (final items in suggestions)
            for (final item in items) ?_known[item['id']],
        });
        if (better != null && better.score > (match?.score ?? 0)) matches[name] = better;
      }
    }
  }

  static Iterable<List<String>> _inGroups(List<String> names, int size) sync* {
    for (var start = 0; start < names.length; start += size) {
      yield names.skip(start).take(size).toList();
    }
  }

  /// Runs [action] for every name, a few at the same time.
  static Future<void> _each(List<String> names, Future<void> Function(String name) action) async {
    final queue = names.iterator;
    await Future.wait([
      for (var i = 0; i < _atOnce; i++)
        () async {
          while (queue.moveNext()) {
            await action(queue.current);
          }
        }(),
    ]);
  }

  /// What MyAnimeList suggests for the first of [questions] it knows.
  Future<List<Map<String, dynamic>>> _suggestions(List<String> questions) async {
    for (final question in questions) {
      // It is down or has had enough: AniList does it alone.
      if (_myAnimeListFailures > 4) break;
      try {
        final items = await searchMyAnimeList(_client, question);
        _answered = true;
        _myAnimeListFailures = 0;
        if (items.isNotEmpty) return items;
      } on ListSiteException {
        _myAnimeListFailures++;
      }
    }
    return const [];
  }

  /// Asks for everything the suggested anime are called. Without an answer the
  /// name MyAnimeList gave has to do.
  Future<void> _learn(Iterable<List<Map<String, dynamic>>> suggestions) async {
    final missing = {
      for (final items in suggestions)
        for (final item in items)
          if (!_known.containsKey(item['id'])) item['id'] as int,
    }.toList();
    for (var start = 0; start < missing.length; start += _perDetails) {
      try {
        final data = await _aniList(
          'query (\$ids: [Int]) { Page(perPage: $_perDetails) { media(idMal_in: \$ids, type: ANIME) { $_details } } }',
          {'ids': missing.skip(start).take(_perDetails).toList()},
        );
        for (final media in _mediaOf(data, 'Page')) {
          if ((media['idMal'], KnownAnime.fromAniList(media)) case (final int id, final anime?)) _known[id] = anime;
        }
      } on ListSiteException {
        appLogger.w('AniList did not answer; names are compared with fewer titles');
        return;
      }
    }
  }

  /// The first suggestion when it scores high but is only known by a Japanese
  /// title, because AniList did not tell the others.
  NameMatch? _trusted(List<Map<String, dynamic>> items) {
    final first = items.firstOrNull;
    if (first == null || _known.containsKey(first['id']) || (first['es_score'] as num? ?? 0) < 60) return null;
    final entry = readMyAnimeListSuggestion(first);
    return entry == null ? null : NameMatch(entry, guessed: true);
  }

  static const _details =
      'id idMal format popularity synonyms title { english romaji native } startDate { year } coverImage { large }';

  Future<List<List<Map<String, dynamic>>>> _searchAniList(List<String> names) async {
    final parameters = [for (final (index, _) in names.indexed) '\$n$index: String'].join(', ');
    final questions = [
      for (final (index, _) in names.indexed)
        'n$index: Page(perPage: 10) { media(search: \$n$index, type: ANIME, sort: SEARCH_MATCH, '
            'format_not_in: [MUSIC]) { $_details } }',
    ].join(' ');
    final data = await _aniList('query ($parameters) { $questions }', {
      for (final (index, name) in names.indexed) 'n$index': name,
    });
    return [for (final (index, _) in names.indexed) _mediaOf(data, 'n$index')];
  }

  Future<Object?> _aniList(String query, Map<String, Object?> variables) async {
    final data = await askAniList(_client, query, variables, wait: wait, mostWaits: _mostWaits);
    _answered = true;
    return data;
  }

  static List<Map<String, dynamic>> _mediaOf(Object? data, String page) => [
    if (data case {'data': final Map<String, dynamic> pages})
      ...?((pages[page] as Map?)?['media'] as List?)?.whereType<Map<String, dynamic>>(),
  ];

  Future<List<CatalogItem>> _ask(Future<List<CatalogItem>> Function(String) search, String name) async {
    try {
      final hits = await search(WrittenName(name).text);
      _answered = true;
      return hits;
    } catch (error) {
      appLogger.d('A name of the list could not be searched', error: error);
      return const [];
    }
  }

  /// The film or series of the request page that [name] means. One that is no
  /// anime takes the place of an [anime] that only resembles the name when it
  /// is the first thing the page thinks of.
  static NameMatch? _bestItem(WrittenName name, List<CatalogItem> hits, {NameMatch? anime}) {
    bool isCalled(CatalogItem hit) => [hit.title, ?hit.originalTitle].any(
      (title) =>
          plainTitle(title) == name.folded ||
          name.folded.length >= 5 && likeness(plainTitle(title), name.folded) >= 0.85,
    );
    bool isJapanese(CatalogItem hit) => hit.languages?.any((language) => language.startsWith('ja')) ?? false;

    final called = hits.where(isCalled).toList();
    if (name.year case final year? when called.any((hit) => hit.year == year)) {
      called.removeWhere((hit) => hit.year != year);
    }
    // Series first: a film with the name of an anime series mostly retells it.
    final japanese = called.where(isJapanese);
    if (japanese.where((hit) => hit.kind == MediaKind.show).firstOrNull ?? japanese.firstOrNull case final hit?) {
      return NameMatch(WatchlistEntry.fromCatalogItem(hit).copyWith(anime: true));
    }
    final other = anime == null ? called.firstOrNull : hits.take(1).where(isCalled).firstOrNull;
    return other == null ? null : NameMatch(WatchlistEntry.fromCatalogItem(other));
  }
}
