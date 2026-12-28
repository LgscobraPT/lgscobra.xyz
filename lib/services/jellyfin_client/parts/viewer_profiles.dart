part of '../../jellyfin_client.dart';

/// A picture offered for a profile.
typedef AvatarChoice = ({String name, String imageUrl});

/// Rows and reports for a viewer profile, which keeps its own history over the
/// account's (see [ViewerHistory]), and the artwork the app shows where no
/// one is signed in.
mixin _JellyfinViewerMethods on _JellyfinClientInternals implements ViewerStore {
  Map<String, String> get _viewerRowQuery => {'userId': connection.userId, 'client': JellyfinDisplayPreferences.client};

  @override
  Future<Map<String, String>> readViewerRow(String rowId) async {
    final response = await _http.get(
      MediaBrowserPaths.displayPreferences(rowId),
      queryParameters: _viewerRowQuery,
      timeout: const Duration(seconds: 6),
    );
    throwIfHttpError(response);
    final prefs = response.data is Map<String, dynamic> ? response.data['CustomPrefs'] : null;
    return {
      if (prefs is Map)
        for (final MapEntry(:key, :value) in prefs.entries)
          if (key is String && value is String) key: value,
    };
  }

  @override
  Future<void> writeViewerRow(String rowId, Map<String, String> values) async {
    final response = await _http.post(
      MediaBrowserPaths.displayPreferences(rowId),
      queryParameters: _viewerRowQuery,
      body: {'Id': rowId, 'Client': JellyfinDisplayPreferences.client, 'CustomPrefs': values},
    );
    throwIfHttpError(response);
  }

  /// The active viewer's answer to a playback-shelf request, or null when
  /// [path] is none, or the account's own history is the one to show.
  @override
  Future<List<Map<String, dynamic>>?> _viewerRows(
    String path,
    Map<String, dynamic> query, {
    AbortController? abort,
  }) async {
    final history = ViewerHistory.active;
    if (history == null) return null;
    final isResume = path == paths.resumeItems;
    if (!isResume && path != '/Shows/NextUp') return null;
    await history.pull(this);

    final start = int.tryParse('${query['StartIndex'] ?? ''}') ?? 0;
    final limit = int.tryParse('${query['Limit'] ?? ''}') ?? 20;
    final parentId = query['ParentId'] as String?;
    final fields = query['Fields'] as String?;
    if (isResume) {
      final ids = history.resumable.skip(start).take(limit).toList();
      return _viewerItemsById(ids, fields: fields, parentId: parentId, abort: abort);
    }

    if (query['seriesId'] case final String seriesId) {
      final row = await _viewerOnDeck(history, seriesId, fields: fields, abort: abort);
      return [?row];
    }
    final series = history.startedSeries.skip(start).take(math.min(limit, 16));
    final rows = await Future.wait([
      for (final entry in series) _viewerNextEpisode(history, entry, fields: fields, abort: abort),
    ]);
    final next = rows.whereType<Map<String, dynamic>>().toList();
    if (parentId == null || next.isEmpty) return next;
    // Episodes do not name their library, so ask which of them are in it.
    final inLibrary = await _viewerItemsById(
      [for (final row in next) row['Id'] as String],
      parentId: parentId,
      abort: abort,
    );
    final ids = {for (final row in inLibrary) row['Id']};
    return next.where((row) => ids.contains(row['Id'])).toList();
  }

  Future<List<Map<String, dynamic>>> _viewerItemsById(
    List<String> ids, {
    String? fields,
    String? parentId,
    AbortController? abort,
  }) async {
    if (ids.isEmpty) return const [];
    final response = await _http.get(
      '/Items',
      queryParameters: {
        'userId': connection.userId,
        'Ids': ids.join(','),
        'ParentId': ?parentId,
        'Recursive': 'true',
        'IncludeItemTypes': 'Movie,Episode,Video,MusicVideo',
        'Fields': ?fields,
        'EnableTotalRecordCount': 'false',
        ...jellyfinImageQueryParameters,
      },
      abort: abort,
    );
    throwIfHttpError(response);
    final byId = {for (final row in _viewerItems(response.data)) row['Id']: row};
    // The server answers in its own order; the shelf is latest first.
    return [for (final id in ids) ?byId[id]];
  }

  Future<Map<String, dynamic>?> _viewerNextEpisode(
    ViewerHistory history,
    ({String seriesId, String episodeId, int at}) series, {
    String? fields,
    AbortController? abort,
  }) async {
    final response = await _http.get(
      '/Shows/${Uri.encodeComponent(series.seriesId)}/Episodes',
      queryParameters: {
        'userId': connection.userId,
        'StartItemId': series.episodeId,
        'Limit': '8',
        'IsMissing': 'false',
        'Fields': ?fields,
        ...jellyfinImageQueryParameters,
      },
      abort: abort,
    );
    if (response.statusCode >= 400) return null;
    for (final row in _viewerItems(response.data).skip(1)) {
      if (history[row['Id'] as String]?.played ?? false) continue;
      return {...row, ViewerHistory.lastPlayedKey: ViewerHistory.isoDate(series.at)};
    }
    return null;
  }

  /// What the detail page's Play button starts: the episode under way, else
  /// the one after the last finished, else the first.
  Future<Map<String, dynamic>?> _viewerOnDeck(
    ViewerHistory history,
    String seriesId, {
    String? fields,
    AbortController? abort,
  }) async {
    if (history.resumableIn(seriesId) case final episodeId?) {
      final rows = await _viewerItemsById([episodeId], fields: fields, abort: abort);
      if (rows.isNotEmpty) return rows.first;
    }
    final last = history.startedSeries.where((entry) => entry.seriesId == seriesId).firstOrNull;
    if (last != null) {
      final next = await _viewerNextEpisode(history, last, fields: fields, abort: abort);
      if (next != null) return next;
    }
    final response = await _http.get(
      '/Items',
      queryParameters: {
        'userId': connection.userId,
        'ParentId': seriesId,
        'Recursive': 'true',
        'IncludeItemTypes': 'Episode',
        // Specials are season 0 and would sort first.
        'ParentIndexNumber': '1',
        'IsMissing': 'false',
        'SortBy': 'ParentIndexNumber,IndexNumber',
        'Limit': '1',
        'Fields': ?fields,
        ...jellyfinImageQueryParameters,
      },
      abort: abort,
    );
    throwIfHttpError(response);
    return _viewerItems(response.data).firstOrNull;
  }

  @override
  Future<void> _markForViewer(ViewerHistory history, MediaItem item, {required bool played}) async {
    if (item.kind != MediaKind.show && item.kind != MediaKind.season) {
      history.mark(item.id, played: played, seriesId: item.grandparentId, seasonId: item.parentId);
      return;
    }
    final response = await _http.get(
      '/Items',
      queryParameters: {
        'userId': connection.userId,
        'ParentId': item.id,
        'Recursive': 'true',
        'IncludeItemTypes': 'Episode',
        'IsMissing': 'false',
        'EnableUserData': 'false',
        'EnableImages': 'false',
      },
    );
    throwIfHttpError(response);
    for (final row in _viewerItems(response.data)) {
      final id = row['Id'];
      if (id is! String) continue;
      history.mark(id, played: played, seriesId: row['SeriesId'] as String?, seasonId: row['SeasonId'] as String?);
    }
  }

  /// Keeps a transcode alive without telling the server how far the viewer
  /// got, which it would file under the account.
  @override
  Future<void> _pingPlaySession(String? playSessionId) async {
    if (playSessionId == null) return;
    await _http.post('/Sessions/Playing/Ping', queryParameters: {'playSessionId': playSessionId});
  }

  /// Lets whoever shows [code] sign in as this account.
  Future<void> approveQuickConnect(String code) async {
    final response = await _http.post(
      '/QuickConnect/Authorize',
      queryParameters: {'code': code, 'userId': connection.userId},
    );
    throwIfHttpError(response);
  }

  /// Ids of films and series with a poster, newest and random mixed.
  Future<List<String>> fetchPosterIds({int count = 48}) async {
    Future<List<Map<String, dynamic>>> pick(String type, String sortBy) async {
      final response = await _http.get(
        '/Items',
        queryParameters: {
          'userId': connection.userId,
          'Recursive': 'true',
          'IncludeItemTypes': type,
          'ImageTypes': 'Primary',
          'SortBy': sortBy,
          'SortOrder': 'Descending',
          'Limit': '${count ~/ 2}',
          'EnableUserData': 'false',
          'EnableTotalRecordCount': 'false',
        },
      );
      throwIfHttpError(response);
      return _viewerItems(response.data);
    }

    final (movies, series) = await (pick('Movie', 'CommunityRating'), pick('Series', 'CommunityRating')).wait;
    final ids = <String>[];
    for (var i = 0; i < math.max(movies.length, series.length); i++) {
      if (movies.elementAtOrNull(i)?['Id'] case final String id) ids.add(id);
      if (series.elementAtOrNull(i)?['Id'] case final String id) ids.add(id);
    }
    return ids;
  }

  /// Pictures a profile can wear: the faces of the library's best rated
  /// titles, named after the part they play, and the titles' own posters.
  Future<({List<AvatarChoice> characters, List<AvatarChoice> titles})> fetchAvatarChoices({int count = 60}) async {
    final response = await _http.get(
      '/Items',
      queryParameters: {
        'userId': connection.userId,
        'Recursive': 'true',
        'IncludeItemTypes': 'Movie,Series',
        'ImageTypes': 'Primary',
        'Fields': 'People',
        'SortBy': 'CommunityRating',
        'SortOrder': 'Descending',
        'Limit': '$count',
        'EnableUserData': 'false',
        'EnableTotalRecordCount': 'false',
      },
    );
    throwIfHttpError(response);
    final titles = <AvatarChoice>[];
    final characters = <String, AvatarChoice>{};
    String picture(String id) => publicImageUrl(connection.baseUrl, id, height: 360);
    for (final row in _viewerItems(response.data)) {
      final id = row['Id'];
      if (id is! String) continue;
      titles.add((name: '${row['Name'] ?? ''}', imageUrl: picture(id)));
      final cast = (row['People'] as List? ?? const []).whereType<Map<String, dynamic>>().where(
        (person) => person['Type'] == 'Actor' && person['PrimaryImageTag'] != null,
      );
      for (final person in cast.take(2)) {
        final personId = person['Id'];
        if (personId is! String) continue;
        final role = person['Role'];
        final name = role is String && role.isNotEmpty ? role : '${person['Name'] ?? ''}';
        characters.putIfAbsent(personId, () => (name: name, imageUrl: picture(personId)));
      }
    }
    return (characters: characters.values.toList(), titles: titles);
  }

  Future<Map<String, dynamic>> _brandingOptions() async {
    final response = await _http.get('/System/Configuration/branding');
    throwIfHttpError(response);
    return response.data is Map<String, dynamic> ? response.data as Map<String, dynamic> : const {};
  }

  /// Publishes [posterIds] for the sign-in page of every device, as a comment
  /// in the server's custom CSS: the one text a server hands out before
  /// sign-in. An empty list takes it back. Administrators only.
  Future<void> shareSignInPosters(List<String> posterIds) async {
    final options = await _brandingOptions();
    final response = await _http.post(
      '/System/Configuration/branding',
      body: {...options, 'CustomCss': SignInPosters.writeTo(options['CustomCss'] as String? ?? '', posterIds)},
    );
    throwIfHttpError(response);
  }

  static List<Map<String, dynamic>> _viewerItems(Object? data) {
    final items = data is Map<String, dynamic> ? data['Items'] : data;
    return items is List ? items.whereType<Map<String, dynamic>>().toList() : const [];
  }
}
