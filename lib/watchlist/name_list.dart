import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../media/media_kind.dart';
import '../media/title_copies.dart';
import '../models/catalog/catalog_item.dart';
import '../utils/app_logger.dart';
import '../utils/media_server_http_client.dart';
import 'list_import.dart';
import 'list_sites.dart';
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
  final names = <String, String>{};
  for (final line in const LineSplitter().convert(text)) {
    final name = _nameIn(line);
    if (name.isNotEmpty) names.putIfAbsent(foldTitle(name), () => name);
  }
  return names.values.take(_mostNames).toList();
}

/// A line without the bullet, box or number people put in front of a name.
String _nameIn(String line) {
  final name = line.trim().replaceFirst(RegExp(r'^(?:[-*•–]\s+|\[[ xX]?\]\s*|\d{1,3}[.)]\s+)+'), '').trim();
  return foldTitle(name).isEmpty ? '' : name;
}

/// What the names of a list turned out to be.
typedef FoundNames = ({List<ImportedTitle> titles, List<String> unknown});

/// Finds out which anime, series or film each name means.
///
/// The server's request page is asked first, as it has no limit; AniList,
/// which knows the other names an anime goes by but answers only so many
/// questions a minute, gets the rest.
class NameFinder {
  NameFinder({this.search, http.Client? client, this.wait = Future.delayed, this.onProgress})
    : _client = client ?? httpClient.inner;

  /// Null while the request page is not connected.
  final Future<List<CatalogItem>> Function(String name)? search;
  final http.Client _client;
  final Future<void> Function(Duration) wait;

  /// Called with how many names are settled.
  final void Function(int done)? onProgress;

  static const _atOnce = 4;
  static const _perQuestion = 10;
  static const _mostWaits = 3;

  Future<FoundNames> find(List<String> names) async {
    final found = <String, WatchlistEntry>{};
    final others = <String, WatchlistEntry>{};

    final search = this.search;
    if (search != null) {
      for (final group in _inGroups(names, _atOnce)) {
        await Future.wait([
          for (final name in group)
            () async {
              final hits = await _ask(search, name);
              final anime = _sameName(name, hits.where(_isJapanese));
              if (anime != null) {
                found[name] = anime.copyWith(anime: true);
              } else if (_sameName(name, hits) case final other?) {
                others[name] = other;
              }
            }(),
        ]);
        onProgress?.call(found.length);
      }
    }

    final rest = [
      for (final name in names)
        if (!found.containsKey(name)) name,
    ];
    try {
      for (final group in _inGroups(rest, _perQuestion)) {
        final answers = await _askAniList(group);
        for (final (index, name) in group.indexed) {
          final match = bestAnime(name, answers[index]);
          if (match == null) continue;
          // A film or series of exactly that name beats an anime that only
          // resembles it.
          if (match.exact || !others.containsKey(name)) found[name] = match.entry;
        }
        onProgress?.call(found.length);
      }
    } on ListSiteException {
      if (found.isEmpty && others.isEmpty) rethrow;
      appLogger.w('AniList did not answer; some names of the list stay unknown');
    }

    return (
      titles: [
        for (final name in names)
          if (found[name] ?? others[name] case final entry?) (title: entry, status: ListStatus.planned),
      ],
      unknown: [
        for (final name in names)
          if (!found.containsKey(name) && !others.containsKey(name)) name,
      ],
    );
  }

  static Iterable<List<String>> _inGroups(List<String> names, int size) sync* {
    for (var start = 0; start < names.length; start += size) {
      yield names.skip(start).take(size).toList();
    }
  }

  static Future<List<CatalogItem>> _ask(Future<List<CatalogItem>> Function(String) search, String name) async {
    try {
      return await search(name);
    } catch (error) {
      appLogger.d('A name of the list could not be searched', error: error);
      return const [];
    }
  }

  static bool _isJapanese(CatalogItem item) => item.languages?.any((language) => language.startsWith('ja')) ?? false;

  /// Series first: a film with the name of an anime series mostly retells it.
  static WatchlistEntry? _sameName(String name, Iterable<CatalogItem> hits) {
    final wanted = foldTitle(name);
    final same = [
      for (final hit in hits)
        if (foldTitle(hit.title) == wanted || foldTitle(hit.originalTitle ?? '') == wanted) hit,
    ];
    final match = same.where((hit) => hit.kind == MediaKind.show).firstOrNull ?? same.firstOrNull;
    return match == null ? null : WatchlistEntry.fromCatalogItem(match);
  }

  Future<List<List<Map<String, dynamic>>>> _askAniList(List<String> names) async {
    final parameters = [for (final (index, _) in names.indexed) '\$n$index: String'].join(', ');
    final questions = [
      for (final (index, _) in names.indexed)
        'n$index: Page(perPage: 20) { media(search: \$n$index, type: ANIME, sort: SEARCH_MATCH, '
            'format_not_in: [MUSIC]) { id idMal format popularity synonyms title { english romaji native } '
            'startDate { year } coverImage { large } } }',
    ].join(' ');
    final data = await askAniList(
      _client,
      'query ($parameters) { $questions }',
      {for (final (index, name) in names.indexed) 'n$index': name},
      wait: wait,
      mostWaits: _mostWaits,
    );
    return [
      for (final (index, _) in names.indexed)
        if (data case {'data': final Map<String, dynamic> pages})
          [...?((pages['n$index'] as Map?)?['media'] as List?)?.whereType<Map<String, dynamic>>()]
        else
          const [],
    ];
  }
}

/// The anime of a search that [name] means: one called just that, else the
/// best known that is also called so, or whose name starts with it or has it
/// as a part. Null rather than a guess.
({WatchlistEntry entry, bool exact})? bestAnime(String name, List<Map<String, dynamic>> media) {
  final wanted = foldTitle(name);
  final start = '${_words(name)} ';
  ({WatchlistEntry entry, int rank, bool exact, int popularity})? best;
  for (final item in media) {
    final entry = readAniListMedia(item);
    if (entry == null) continue;
    final titles = [...?(item['title'] as Map?)?.values].whereType<String>().toList();
    final synonyms = [...?item['synonyms'] as List?].whereType<String>().toList();
    // Synonyms are what anyone added, some of them the name of a better known
    // anime: they do not outrank a title.
    final alsoCalled = synonyms.any((title) => foldTitle(title) == wanted);
    final rank = titles.any((title) => foldTitle(title) == wanted)
        ? 3
        : alsoCalled || titles.any((title) => '${_words(title)} '.startsWith(start))
        ? 2
        : wanted.length >= 4 && titles.followedBy(synonyms).any((title) => foldTitle(title).contains(wanted))
        ? 1
        : 0;
    if (rank == 0) continue;
    final popularity = item['popularity'] as int? ?? 0;
    if (best == null || rank > best.rank || rank == best.rank && popularity > best.popularity) {
      best = (entry: entry, rank: rank, exact: rank == 3 || alsoCalled, popularity: popularity);
    }
  }
  return best == null ? null : (entry: best.entry, exact: best.exact);
}

String _words(String title) => title.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ').trim();
