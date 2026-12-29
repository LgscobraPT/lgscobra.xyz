import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../utils/media_server_http_client.dart';
import 'list_import.dart';

/// Why a person's list could not be read from its site.
enum ListSiteProblem {
  /// No such person, or a list only they can see.
  notFound,

  /// The site did not answer, or not with a list.
  unavailable,
}

class ListSiteException implements Exception {
  const ListSiteException(this.problem);

  final ListSiteProblem problem;
}

/// Sites that show a person's list to anyone who knows their name there.
/// Neither needs a password or a key.
enum ListSite {
  myAnimeList('MyAnimeList'),
  aniList('AniList');

  const ListSite(this.label);

  final String label;

  Future<List<ImportedTitle>> fetch(String userName, {http.Client? client}) async {
    final connection = client ?? httpClient.inner;
    try {
      return await switch (this) {
        ListSite.myAnimeList => _myAnimeList(connection, userName),
        ListSite.aniList => _aniList(connection, userName),
      };
    } on ListSiteException {
      rethrow;
    } catch (_) {
      throw const ListSiteException(ListSiteProblem.unavailable);
    }
  }

  /// The name in a pasted link to a profile or list, or the text itself.
  static String userNameIn(String text) {
    final link = RegExp(
      r'(?:myanimelist\.net/(?:profile|animelist)|anilist\.co/user)/([^/?#\s]+)',
      caseSensitive: false,
    ).firstMatch(text);
    return link == null ? text.trim().replaceFirst('@', '') : Uri.decodeComponent(link[1]!);
  }
}

const _timeout = Duration(seconds: 20);
const _headers = {'User-Agent': 'Mozilla/5.0 (compatible; media player)', 'Accept': 'application/json'};

Never _failed(int statusCode) => throw ListSiteException(switch (statusCode) {
  400 || 401 || 403 || 404 => ListSiteProblem.notFound,
  _ => ListSiteProblem.unavailable,
});

/// What the list page of the website loads, a page of 300 at a time.
Future<List<ImportedTitle>> _myAnimeList(http.Client client, String userName) async {
  const pageSize = 300;
  const mostPages = 40;
  final titles = <ImportedTitle>[];
  for (var page = 0; page < mostPages; page++) {
    final response = await client
        .get(
          Uri.https('myanimelist.net', '/animelist/$userName/load.json', {
            'status': '7',
            'offset': '${page * pageSize}',
          }),
          headers: _headers,
        )
        .timeout(_timeout);
    if (response.statusCode != 200) _failed(response.statusCode);
    final rows = jsonDecode(utf8.decode(response.bodyBytes));
    if (rows is! List) throw const ListSiteException(ListSiteProblem.notFound);
    titles.addAll(readMyAnimeListPage(rows));
    if (rows.length < pageSize) break;
  }
  return titles;
}

const _aniListQuery = r'''
query ($name: String) {
  MediaListCollection(userName: $name, type: ANIME) {
    lists {
      isCustomList
      entries {
        status
        media { id idMal format title { english romaji native } startDate { year } coverImage { large } }
      }
    }
  }
}''';

Future<List<ImportedTitle>> _aniList(http.Client client, String userName) async =>
    readAniListCollection(await askAniList(client, _aniListQuery, {'name': userName}));

/// AniList's answer to [query]. When it has answered enough for now, waits as
/// long as it says, up to [mostWaits] times.
Future<Object?> askAniList(
  http.Client client,
  String query,
  Map<String, Object?> variables, {
  Future<void> Function(Duration) wait = Future.delayed,
  int mostWaits = 0,
}) async {
  for (var waits = 0; ; waits++) {
    final http.Response response;
    try {
      response = await client
          .post(
            Uri.https('graphql.anilist.co', '/'),
            headers: {..._headers, 'Content-Type': 'application/json'},
            body: jsonEncode({'query': query, 'variables': variables}),
          )
          .timeout(_timeout);
    } catch (_) {
      throw const ListSiteException(ListSiteProblem.unavailable);
    }
    if (response.statusCode == 429 && waits < mostWaits) {
      final seconds = int.tryParse(response.headers['retry-after'] ?? '') ?? 60;
      await wait(Duration(seconds: seconds.clamp(1, 90)));
      continue;
    }
    if (response.statusCode != 200) _failed(response.statusCode);
    try {
      return jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw const ListSiteException(ListSiteProblem.unavailable);
    }
  }
}

/// What the search box of MyAnimeList suggests for [name], the best first.
Future<List<Map<String, dynamic>>> searchMyAnimeList(http.Client client, String name) async {
  const mostSuggestions = 6;
  final Object? json;
  try {
    final response = await client
        .get(
          Uri.https('myanimelist.net', '/search/prefix.json', {'type': 'anime', 'keyword': name, 'v': '1'}),
          headers: _headers,
        )
        .timeout(_timeout);
    if (response.statusCode != 200) throw const ListSiteException(ListSiteProblem.unavailable);
    json = jsonDecode(utf8.decode(response.bodyBytes));
  } on ListSiteException {
    rethrow;
  } catch (_) {
    throw const ListSiteException(ListSiteProblem.unavailable);
  }
  return [
    if (json case {'categories': final List<dynamic> categories})
      for (final category in categories.whereType<Map<String, dynamic>>())
        for (final item in (category['items'] as List? ?? const []).whereType<Map<String, dynamic>>())
          if (item['id'] is int) item,
  ].take(mostSuggestions).toList();
}
