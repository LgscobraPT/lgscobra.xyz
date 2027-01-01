import 'package:http/http.dart' as http;

import '../media/title_copies.dart';
import '../utils/media_server_http_client.dart';
import '../watchlist/list_sites.dart';
import 'airing.dart';

typedef AiringPage = ({List<CalendarAnime> anime, List<AiringEpisode> episodes});

/// Someone who knows when every episode is first shown in Japan.
abstract interface class AiringSource {
  /// What is known of these anime. With [runningOnly] those that are over are
  /// left out, which takes one question however many there are.
  Future<List<CalendarAnime>> about({List<int> ids, List<int> malIds, bool runningOnly});

  /// Episodes shown from [from] until [to]: of [ids], or of every anime made
  /// in Japan.
  Future<AiringPage> between(DateTime from, DateTime to, {List<int>? ids});

  Future<CalendarAnime?> named(String name, {int? year, required bool movie});
}

/// AniList's public schedule. It needs no account and no key, and answers
/// about thirty questions a minute.
class AniListAiring implements AiringSource {
  AniListAiring({this._client, this._wait = Future.delayed});

  final http.Client? _client;
  final Future<void> Function(Duration) _wait;

  static const _perPage = 50;
  static const _mostPages = 20;
  static const _mostWaits = 3;

  static const _fields = '''
id idMal format status isAdult countryOfOrigin episodes popularity
title { english romaji native } startDate { year month day }
coverImage { extraLarge large color } bannerImage''';

  static const _about =
      '''
query (\$page: Int, \$ids: [Int], \$mal: [Int], \$states: [MediaStatus]) {
  Page(page: \$page, perPage: $_perPage) {
    pageInfo { hasNextPage }
    media(id_in: \$ids, idMal_in: \$mal, status_in: \$states, type: ANIME, sort: ID) {
      $_fields nextAiringEpisode { airingAt episode }
      relations { edges { relationType(version: 2) node { id type } } }
    }
  }
}''';

  static const _schedule =
      '''
query (\$page: Int, \$from: Int, \$to: Int, \$ids: [Int]) {
  Page(page: \$page, perPage: $_perPage) {
    pageInfo { hasNextPage }
    airingSchedules(airingAt_greater: \$from, airingAt_lesser: \$to, mediaId_in: \$ids, sort: TIME) {
      airingAt episode media { $_fields }
    }
  }
}''';

  static const _search =
      '''
query (\$name: String) {
  Page(perPage: 6) { media(search: \$name, type: ANIME, sort: SEARCH_MATCH) { $_fields } }
}''';

  Future<Map<String, dynamic>> _ask(String query, Map<String, Object?> variables) async {
    final answer = await askAniList(
      _client ?? httpClient.inner,
      query,
      {for (final MapEntry(:key, :value) in variables.entries) key: ?value},
      wait: _wait,
      mostWaits: _mostWaits,
    );
    if (answer case {'data': {'Page': final Map<String, dynamic> page}}) return page;
    throw const ListSiteException(ListSiteProblem.unavailable);
  }

  Future<List<Map<String, dynamic>>> _pages(String query, String rows, Map<String, Object?> variables) async {
    final found = <Map<String, dynamic>>[];
    for (var page = 1; page <= _mostPages; page++) {
      final answer = await _ask(query, {...variables, 'page': page});
      found.addAll((answer[rows] as List? ?? const []).whereType<Map<String, dynamic>>());
      if ((answer['pageInfo'] as Map?)?['hasNextPage'] != true) break;
    }
    return found;
  }

  @override
  Future<List<CalendarAnime>> about({
    List<int> ids = const [],
    List<int> malIds = const [],
    bool runningOnly = false,
  }) async {
    final found = <CalendarAnime>[];
    for (final (name, all) in [('ids', ids), ('mal', malIds)]) {
      // Each answer holds a page, so more than that at once saves nothing,
      // unless most of them are going to be left out.
      final atOnce = runningOnly ? 1000 : _perPage;
      for (var start = 0; start < all.length; start += atOnce) {
        final rows = await _pages(_about, 'media', {
          name: all.skip(start).take(atOnce).toList(),
          if (runningOnly) 'states': const ['RELEASING', 'NOT_YET_RELEASED', 'HIATUS'],
        });
        found.addAll(rows.map(CalendarAnime.fromAniList).nonNulls);
      }
    }
    return found;
  }

  @override
  Future<AiringPage> between(DateTime from, DateTime to, {List<int>? ids}) async {
    final anime = <int, CalendarAnime>{};
    final episodes = <AiringEpisode>[];
    final rows = await _pages(_schedule, 'airingSchedules', {
      'from': from.millisecondsSinceEpoch ~/ 1000 - 1,
      'to': to.millisecondsSinceEpoch ~/ 1000,
      'ids': ids,
    });
    for (final row in rows) {
      final media = row['media'];
      if (row case {'airingAt': final int at, 'episode': final int number} when media is Map<String, dynamic>) {
        // Everything there is has more than what Japan shows.
        if (ids == null && (media['isAdult'] == true || media['countryOfOrigin'] != 'JP')) continue;
        final about = CalendarAnime.fromAniList(media);
        if (about == null) continue;
        anime[about.id] = about;
        episodes.add(
          AiringEpisode(
            anime: about.id,
            number: number,
            at: DateTime.fromMillisecondsSinceEpoch(at * 1000, isUtc: true),
          ),
        );
      }
    }
    return (anime: anime.values.toList(), episodes: episodes);
  }

  @override
  Future<CalendarAnime?> named(String name, {int? year, required bool movie}) async {
    final answer = await _ask(_search, {'name': name});
    final found = [
      for (final row in answer['media'] as List? ?? const []) ?CalendarAnime.fromAniList(row),
    ].where((anime) => anime.isMovie == movie).toList();
    final folded = foldTitle(name);
    bool sameYear(CalendarAnime anime) => year == null || anime.start == null || (anime.start!.year - year).abs() <= 1;
    return found.where((anime) => sameYear(anime) && anime.names.any((each) => foldTitle(each) == folded)).firstOrNull;
  }
}
