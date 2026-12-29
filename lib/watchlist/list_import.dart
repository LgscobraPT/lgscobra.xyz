import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import '../media/media_kind.dart';
import '../models/catalog/catalog_item.dart';
import '../models/trackers/fribb_mapping_row.dart';
import 'watchlist_entry.dart';

/// Where a title stands on the site it comes from.
enum ListStatus { planned, watching, paused, dropped, completed }

/// A title read from another site's list.
typedef ImportedTitle = ({WatchlistEntry title, ListStatus status});

/// The file is none of the lists the app can read.
class UnreadableListException implements Exception {
  const UnreadableListException();
}

/// Reads a list exported from another site: MyAnimeList (.xml or .xml.gz),
/// IMDb and Letterboxd (.csv, or Letterboxd's whole .zip), Trakt (.json), and
/// any other .csv with a column for the title.
List<ImportedTitle> readListFile(Uint8List bytes) {
  try {
    return _readListFile(bytes);
  } on UnreadableListException {
    rethrow;
  } catch (_) {
    throw const UnreadableListException();
  }
}

/// More than any list, and little enough to unpack a file that lies about
/// its size.
const _mostBytes = 64 * 1024 * 1024;

List<ImportedTitle> _readListFile(Uint8List bytes) {
  if (bytes.length > _mostBytes) throw const UnreadableListException();
  if (bytes.length > 4 && bytes[0] == 0x1f && bytes[1] == 0x8b) {
    // The last four bytes of a gzip file are the size of what is inside.
    final size = ByteData.sublistView(bytes, bytes.length - 4).getUint32(0, Endian.little);
    if (size > _mostBytes) throw const UnreadableListException();
    return _readText(const GZipDecoder().decodeBytes(bytes));
  }
  if (bytes.length > 4 && bytes[0] == 0x50 && bytes[1] == 0x4b) {
    final files = ZipDecoder().decodeBytes(bytes).files.where((file) => file.isFile).toList();
    final list =
        files.where((file) => RegExp('watchlist', caseSensitive: false).hasMatch(file.name)).firstOrNull ??
        (files.length == 1 ? files.single : null);
    if (list == null || list.size > _mostBytes) throw const UnreadableListException();
    return _readText(list.readBytes() ?? const []);
  }
  return _readText(bytes);
}

/// The text of a file, whichever way its editor wrote the letters.
String decodeListText(List<int> bytes) {
  final text = bytes.length > 2 && bytes[0] == 0xff && bytes[1] == 0xfe
      ? String.fromCharCodes(
          Uint16List.sublistView(Uint8List.fromList(bytes.sublist(2, bytes.length - bytes.length % 2))),
        )
      : _utf8OrLatin(bytes);
  return text.replaceFirst('\u{feff}', '').trimLeft();
}

/// Older editors write one byte for each letter.
String _utf8OrLatin(List<int> bytes) {
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return latin1.decode(bytes);
  }
}

List<ImportedTitle> _readText(List<int> bytes) {
  final text = decodeListText(bytes);
  if (text.startsWith('<')) return readMyAnimeListXml(text);
  if (text.startsWith('[') || text.startsWith('{')) return readTraktJson(jsonDecode(text));
  return readCsvList(text);
}

String? _text(Object? value) {
  final text = value == null ? '' : '$value'.trim();
  return text.isEmpty ? null : text;
}

int? _number(Object? value) {
  final number = value is num ? value.toInt() : int.tryParse('${value ?? ''}'.trim());
  return number != null && number > 0 ? number : null;
}

ListStatus _statusNamed(String? name) => switch (name?.toLowerCase().replaceAll(RegExp('[^a-z]'), '')) {
  'watching' || 'current' || 'repeating' || 'rewatching' => ListStatus.watching,
  'completed' || 'watched' => ListStatus.completed,
  'onhold' || 'paused' || 'hold' => ListStatus.paused,
  'dropped' => ListStatus.dropped,
  _ => ListStatus.planned,
};

/// MyAnimeList's own export.
List<ImportedTitle> readMyAnimeListXml(String text) {
  final root = XmlDocument.parse(text).rootElement;
  if (root.name.local != 'myanimelist') throw const UnreadableListException();
  return [
    for (final anime in root.findElements('anime'))
      if (_text(anime.getElement('series_title')?.innerText) case final title?)
        if (_animeKind(anime.getElement('series_type')?.innerText) case final kind?)
          (
            title: WatchlistEntry(
              kind: kind,
              title: title,
              ids: CatalogItemIds(mal: _number(anime.getElement('series_animedb_id')?.innerText)),
              anime: true,
            ),
            status: _statusNamed(switch (_text(anime.getElement('my_status')?.innerText)) {
              '1' => 'watching',
              '2' => 'completed',
              '3' => 'on hold',
              '4' => 'dropped',
              final name => name,
            }),
          ),
  ];
}

/// Null for what is neither a film nor a series.
MediaKind? _animeKind(String? type) => switch (type?.trim().toLowerCase().replaceAll('_', ' ')) {
  'movie' => MediaKind.movie,
  'music' || 'pv' || 'cm' => null,
  _ => MediaKind.show,
};

/// One page of the list MyAnimeList's website loads for a person.
List<ImportedTitle> readMyAnimeListPage(Object? json) => [
  if (json is List)
    for (final row in json.whereType<Map<String, dynamic>>())
      if (_text(row['anime_title_eng']) ?? _text(row['anime_title']) case final title?)
        if (_animeKind(row['anime_media_type_string'] as String?) case final kind?)
          (
            title: WatchlistEntry(
              kind: kind,
              title: title,
              year: _malYear(row['anime_start_date_string']),
              ids: CatalogItemIds(mal: _number(row['anime_id'])),
              posterUrl: _malPoster(_text(row['anime_image_path'])),
              anime: true,
            ),
            status: switch (row['status']) {
              1 => ListStatus.watching,
              2 => ListStatus.completed,
              3 => ListStatus.paused,
              4 => ListStatus.dropped,
              _ => ListStatus.planned,
            },
          ),
];

/// One title as the search box of MyAnimeList suggests it.
WatchlistEntry? readMyAnimeListSuggestion(Map<String, dynamic> item) {
  final about = item['payload'];
  final title = _text(item['name']);
  if (title == null || about is! Map) return null;
  final kind = _animeKind(_text(about['media_type']));
  if (kind == null) return null;
  return WatchlistEntry(
    kind: kind,
    title: title,
    year: _number(about['start_year']),
    ids: CatalogItemIds(mal: _number(item['id'])),
    posterUrl: _malPoster(_text(item['image_url'])),
    anime: true,
  );
}

/// Dates there end in a year of two digits.
int? _malYear(Object? date) {
  final match = RegExp(r'^\d{2}-\d{2}-(\d{2}|\d{4})$').firstMatch('$date');
  if (match == null) return null;
  final year = int.parse(match[1]!);
  if (year >= 100) return year;
  return year > (DateTime.now().year + 5) % 100 ? 1900 + year : 2000 + year;
}

/// The whole picture, not the thumbnail the website's list shows.
String? _malPoster(String? url) => url?.replaceFirst(RegExp(r'/r/\d+x\d+/'), '/').replaceFirst(RegExp(r'\?.*$'), '');

/// AniList's answer to a `MediaListCollection` query.
List<ImportedTitle> readAniListCollection(Object? json) => [
  if (json case {'data': {'MediaListCollection': {'lists': final List<dynamic> lists}}})
    for (final list in lists.whereType<Map<String, dynamic>>())
      // Someone's own lists repeat titles of the standard ones.
      if (list['isCustomList'] != true)
        for (final entry in (list['entries'] as List? ?? const []).whereType<Map<String, dynamic>>())
          if (entry['media'] case final Map<String, dynamic> media)
            if (readAniListMedia(media) case final title?)
              (title: title, status: _statusNamed(entry['status'] as String?)),
];

/// One title as AniList describes it.
WatchlistEntry? readAniListMedia(Map<String, dynamic> media) {
  final titles = media['title'];
  final kind = _animeKind(media['format'] as String?);
  if (titles is! Map || kind == null) return null;
  final title = _text(titles['english']) ?? _text(titles['romaji']) ?? _text(titles['native']);
  if (title == null) return null;
  return WatchlistEntry(
    kind: kind,
    title: title,
    year: _number((media['startDate'] as Map?)?['year']),
    ids: CatalogItemIds(mal: _number(media['idMal']), anilist: _number(media['id'])),
    posterUrl: _text((media['coverImage'] as Map?)?['large']),
    anime: true,
  );
}

/// A Trakt list as its API and its export write it.
List<ImportedTitle> readTraktJson(Object? json) {
  if (json is! List) throw const UnreadableListException();
  final titles = <ImportedTitle>[];
  for (final row in json.whereType<Map<String, dynamic>>()) {
    for (final (key, kind) in const [('movie', MediaKind.movie), ('show', MediaKind.show)]) {
      if (row[key] case final Map<String, dynamic> item) {
        final title = _text(item['title']);
        if (title == null) continue;
        final ids = item['ids'] is Map ? item['ids'] as Map : const <String, Object?>{};
        titles.add((
          title: WatchlistEntry(
            kind: kind,
            title: title,
            year: _number(item['year']),
            ids: CatalogItemIds(imdb: _imdb(ids['imdb']), tmdb: _number(ids['tmdb']), tvdb: _number(ids['tvdb'])),
          ),
          status: ListStatus.planned,
        ));
      }
    }
  }
  if (titles.isEmpty && json.isNotEmpty) throw const UnreadableListException();
  return titles;
}

String? _imdb(Object? value) => RegExp(r'tt\d{5,}').stringMatch('${value ?? ''}');

/// A spreadsheet of titles: IMDb's, Letterboxd's, or any with a title column.
List<ImportedTitle> readCsvList(String text) {
  final rows = parseCsv(text);
  if (rows.isEmpty) return const [];
  final columns = {
    for (final (index, name) in rows.first.indexed) name.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), ''): index,
  };
  final hasTitle = ['title', 'name', 'originaltitle'].any(columns.containsKey);
  if (!hasTitle) throw const UnreadableListException();

  return [
    for (final row in rows.skip(1))
      () {
        String? cell(List<String> names) {
          for (final name in names) {
            final index = columns[name];
            if (index != null && index < row.length) {
              if (_text(row[index]) case final value?) return value;
            }
          }
          return null;
        }

        final title = cell(const ['title', 'name', 'originaltitle']);
        final kind = _csvKind(cell(const ['titletype', 'type', 'mediatype', 'kind']));
        if (title == null || kind == null) return null;
        final mal = _number(cell(const ['malid', 'mal', 'idmal', 'seriesanimedbid']));
        final ImportedTitle imported = (
          title: WatchlistEntry(
            kind: kind.kind,
            title: title,
            year: _number(RegExp(r'\d{4}').stringMatch(cell(const ['year', 'releaseyear', 'releasedate']) ?? '')),
            ids: CatalogItemIds(
              imdb: _imdb(cell(const ['const', 'imdbid', 'imdb', 'url'])),
              tmdb: _number(cell(const ['tmdbid', 'tmdb'])),
              tvdb: kind.kind == MediaKind.show ? _number(cell(const ['tvdbid', 'tvdb'])) : null,
              mal: mal,
            ),
            anime: kind.anime || mal != null,
          ),
          status: _statusNamed(cell(const ['status', 'watchlist', 'mystatus'])),
        );
        return imported;
      }(),
  ].nonNulls.toList();
}

/// Null for what is neither a film nor a series. Letterboxd, which has films
/// only, does not say.
({MediaKind kind, bool anime})? _csvKind(String? type) =>
    switch (type?.toLowerCase().replaceAll(RegExp('[^a-z]'), '')) {
      null ||
      'movie' ||
      'film' ||
      'movies' ||
      'tvmovie' ||
      'video' ||
      'short' ||
      'documentary' ||
      'tvspecial' => (kind: MediaKind.movie, anime: false),
      'tv' ||
      'show' ||
      'shows' ||
      'series' ||
      'tvshow' ||
      'tvseries' ||
      'tvminiseries' ||
      'miniseries' => (kind: MediaKind.show, anime: false),
      'anime' => (kind: MediaKind.show, anime: true),
      _ => null,
    };

/// Rows of cells, quoted ones included. The separator is the one the first
/// line uses most.
List<List<String>> parseCsv(String text) {
  final head = text.split('\n').first;
  final separator = [
    ',',
    ';',
    '\t',
  ].reduce((best, next) => next.allMatches(head).length > best.allMatches(head).length ? next : best);
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var quoted = false;
  void endRow() {
    row.add(cell.toString());
    cell.clear();
    if (row.any((value) => value.trim().isNotEmpty)) rows.add(row);
    row = [];
  }

  for (var i = 0; i < text.length; i++) {
    final char = text[i];
    if (quoted) {
      if (char != '"') {
        cell.write(char);
      } else if (i + 1 < text.length && text[i + 1] == '"') {
        cell.write('"');
        i++;
      } else {
        quoted = false;
      }
    } else if (char == '"' && cell.isEmpty) {
      quoted = true;
    } else if (char == separator) {
      row.add(cell.toString());
      cell.clear();
    } else if (char == '\n') {
      endRow();
    } else if (char != '\r') {
      cell.write(char);
    }
  }
  endRow();
  return rows;
}

/// An anime's ids in the databases films and series are filed under, which
/// MyAnimeList and AniList do not name. Seasons of one series all lead to it.
Future<WatchlistEntry> withDatabaseIds(WatchlistEntry entry, Future<FribbMappingRow?> Function(int malId) rowOf) async {
  final mal = entry.ids.mal;
  final row = mal == null ? null : await rowOf(mal);
  if (row == null) return entry;
  final movie = entry.kind == MediaKind.movie;
  return entry.copyWith(
    ids: entry.ids.mergedWith(
      CatalogItemIds(
        imdb: row.imdbIds?.where((id) => id.isNotEmpty).firstOrNull,
        tmdb: row.tmdbIdFor(movie: movie),
        // A film appears there as a special of its series.
        tvdb: movie ? null : row.tvdbId,
        anilist: row.anilistId,
      ),
    ),
  );
}

/// Each title once: seasons that lead to one series are one title here.
List<WatchlistEntry> distinctTitles(Iterable<WatchlistEntry> titles) {
  final lookup = WatchlistLookup<int>();
  final distinct = <WatchlistEntry>[];
  for (final title in titles) {
    final known = lookup.find(title);
    if (known == null) {
      lookup.add(title, distinct.length);
      distinct.add(title);
    } else {
      distinct[known] = distinct[known].filledFrom(title);
      lookup.add(distinct[known], known);
    }
  }
  return distinct;
}
