part of '../../jellyfin_client.dart';

/// Everything the active profile has watched (see [WatchDiary]).
///
/// The server keeps the last date of a title, not one for every time it was
/// watched, and only while the title is in the library.
mixin _JellyfinYearReviewMethods on _JellyfinClientInternals, _JellyfinViewerMethods, _JellyfinShelfMethods {
  static const _diaryPage = 500;
  static const _mostRows = 20000;
  static const _idsAtOnce = 80;
  static const _requestsAtOnce = 6;
  static const _diaryTimeout = Duration(seconds: 30);

  Future<WatchDiary> fetchWatchDiary() async {
    final history = ViewerHistory.active;
    final List<Map<String, dynamic>> rows;
    if (history == null) {
      final (played, started) = await (_diaryRows('IsPlayed'), _diaryRows('IsResumable')).wait;
      rows = [...played, ...started];
    } else {
      await history.pull(this, force: true);
      rows = await _diaryRowsById([
        for (final MapEntry(:key, :value) in history.entries.entries)
          if (value.played || value.positionMs > 0) key,
      ]);
    }
    final genres = await _seriesGenres({for (final row in rows) ?row['SeriesId'] as String?});
    return WatchDiary([for (final row in rows) ?_watchedTitle(row, history, genres)]);
  }

  /// Whether there is anything to look back on, without reading all of it.
  Future<bool> hasWatchedAnything() async {
    final history = ViewerHistory.active;
    if (history != null) return history.entries.values.any((title) => title.played);
    final response = await _http.get(
      '/Items',
      queryParameters: {..._diaryQuery, 'Filters': 'IsPlayed', 'Limit': '1'},
      timeout: _diaryTimeout,
    );
    throwIfHttpError(response);
    return _JellyfinViewerMethods._viewerItems(response.data).isNotEmpty;
  }

  /// Items by id, for showing the titles a review or a profile names.
  Future<Map<String, MediaItem>> fetchTitles(List<String> ids) async {
    if (ids.isEmpty) return const {};
    final rows = await _rowsById(ids);
    return {for (final MapEntry(:key, :value) in rows.entries) key: ?_mapItem(value)};
  }

  Map<String, String> get _diaryQuery => {
    'userId': connection.userId,
    'Recursive': 'true',
    'IncludeItemTypes': 'Movie,Episode',
    'Fields': 'Genres',
    'EnableImages': 'false',
    'EnableTotalRecordCount': 'false',
  };

  Future<List<Map<String, dynamic>>> _diaryRows(String filter) async {
    final rows = <Map<String, dynamic>>[];
    while (rows.length < _mostRows) {
      final response = await _http.get(
        '/Items',
        queryParameters: {
          ..._diaryQuery,
          'Filters': filter,
          'SortBy': 'DatePlayed,SortName',
          'SortOrder': 'Descending',
          'StartIndex': '${rows.length}',
          'Limit': '$_diaryPage',
        },
        timeout: _diaryTimeout,
      );
      throwIfHttpError(response);
      final page = _JellyfinViewerMethods._viewerItems(response.data);
      rows.addAll(page);
      if (page.length < _diaryPage) break;
    }
    return rows;
  }

  Future<List<Map<String, dynamic>>> _diaryRowsById(List<String> ids, {String types = 'Movie,Episode'}) async {
    final requests = [
      for (var start = 0; start < ids.length; start += _idsAtOnce) ids.skip(start).take(_idsAtOnce).join(','),
    ];
    final rows = <Map<String, dynamic>>[];
    for (var start = 0; start < requests.length; start += _requestsAtOnce) {
      final pages = await Future.wait([
        for (final joined in requests.skip(start).take(_requestsAtOnce))
          _http.get(
            '/Items',
            queryParameters: {..._diaryQuery, 'IncludeItemTypes': types, 'Ids': joined},
            timeout: _diaryTimeout,
          ),
      ]);
      for (final page in pages) {
        throwIfHttpError(page);
        rows.addAll(_JellyfinViewerMethods._viewerItems(page.data));
      }
    }
    return rows;
  }

  /// Episodes rarely name a genre of their own.
  Future<Map<String, List<String>>> _seriesGenres(Set<String> seriesIds) async => {
    for (final row in await _diaryRowsById(seriesIds.toList(), types: 'Series'))
      if (row['Id'] case final String id) id: _genresOf(row),
  };

  static List<String> _genresOf(Map<String, dynamic> row) =>
      (row['Genres'] as List? ?? const []).whereType<String>().toList();

  static WatchedTitle? _watchedTitle(
    Map<String, dynamic> row,
    ViewerHistory? history,
    Map<String, List<String>> seriesGenres,
  ) {
    if (row case {'Id': final String id, 'Name': final String name}) {
      final account = row['UserData'] is Map<String, dynamic> ? row['UserData'] as Map<String, dynamic> : const {};
      final own = history?.entries[id];
      if (history != null && own == null) return null;
      final seriesId = row['SeriesId'] as String?;
      final genres = _genresOf(row);
      Duration ticks(Object? value) => Duration(microseconds: ((value as num?) ?? 0) ~/ 10);
      return WatchedTitle(
        id: id,
        name: name,
        kind: row['Type'] == 'Episode' ? MediaKind.episode : MediaKind.movie,
        runtime: ticks(row['RunTimeTicks']),
        finished: own?.played ?? account['Played'] == true,
        position: own == null ? ticks(account['PlaybackPositionTicks']) : Duration(milliseconds: own.positionMs),
        at: own == null
            ? DateTime.tryParse(account['LastPlayedDate'] as String? ?? '')?.toLocal()
            : DateTime.fromMillisecondsSinceEpoch(own.at),
        year: (row['ProductionYear'] as num?)?.toInt(),
        plays: own?.plays ?? (account['PlayCount'] as num?)?.toInt() ?? 1,
        // Favourites belong to the account, so they say nothing about a viewer.
        favorite: own == null && account['IsFavorite'] == true,
        rating: (row['CommunityRating'] as num?)?.toDouble(),
        genres: genres.isEmpty ? seriesGenres[seriesId] ?? const [] : genres,
        seriesId: seriesId,
        seriesName: row['SeriesName'] as String?,
        season: (row['ParentIndexNumber'] as num?)?.toInt(),
        number: (row['IndexNumber'] as num?)?.toInt(),
      );
    }
    return null;
  }
}
