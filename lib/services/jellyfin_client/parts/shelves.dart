part of '../../jellyfin_client.dart';

/// Rows picked from everything a library holds (see [ShelfSource]).
mixin _JellyfinShelfMethods on _JellyfinClientInternals
    implements ShelfSource, LibraryTitlesSource, EpisodeSource, OwnedEpisodesSource {
  static const _knownFor = Duration(hours: 2);
  static const _mostTitles = 6000;
  static const _idsPerRequest = 80;
  static const _episodesPerRequest = 5000;

  final Map<String, ({DateTime at, Future<List<ShelfTitle>> titles})> _shelfTitles = {};

  /// Every film and series of a library, with just enough to choose from.
  Future<List<ShelfTitle>> _titlesOf(String libraryId) {
    final now = DateTime.now();
    final known = _shelfTitles[libraryId];
    if (known != null && now.difference(known.at).abs() < _knownFor) return known.titles;
    final titles = _fetchTitlesOf(libraryId);
    _shelfTitles[libraryId] = (at: now, titles: titles);
    titles.ignore();
    // A failure is not worth keeping for hours.
    titles.then<void>((_) {}, onError: (_) => _shelfTitles.remove(libraryId));
    return titles;
  }

  Future<List<ShelfTitle>> _fetchTitlesOf(String libraryId) async {
    final response = await _http.get(
      '/Items',
      queryParameters: {
        'userId': connection.userId,
        'ParentId': libraryId,
        'Recursive': 'true',
        'IncludeItemTypes': 'Movie,Series',
        'Fields': 'Genres,OriginalTitle',
        'SortBy': 'DateCreated',
        'SortOrder': 'Descending',
        'Limit': '$_mostTitles',
        'EnableImages': 'false',
        'EnableUserData': 'false',
        'EnableTotalRecordCount': 'false',
      },
      timeout: const Duration(seconds: 12),
    );
    throwIfHttpError(response);
    final data = response.data;
    final rows = data is Map<String, dynamic> ? data['Items'] : null;
    return [
      for (final row in (rows is List ? rows : const []).whereType<Map<String, dynamic>>())
        if (row case {'Id': final String id, 'Name': final String name})
          ShelfTitle(
            id: id,
            names: [name, if (row['OriginalTitle'] case final String original) original],
            kind: row['Type'] == 'Series' ? MediaKind.show : MediaKind.movie,
            year: (row['ProductionYear'] as num?)?.toInt(),
            rating: (row['CommunityRating'] as num?)?.toDouble(),
            released: DateTime.tryParse(row['PremiereDate'] as String? ?? ''),
            genres: [
              for (final genre in (row['GenreItems'] as List? ?? const []).whereType<Map<String, dynamic>>())
                if (genre case {'Id': final String id, 'Name': final String name}) (id: id, name: name),
            ],
          ),
    ];
  }

  @override
  Future<List<LibraryTitle>> fetchLibraryTitles() async {
    final response = await _http.get(
      '/Items',
      queryParameters: {
        'userId': connection.userId,
        'Recursive': 'true',
        'IncludeItemTypes': 'Movie,Series',
        'Fields': 'ProviderIds,OriginalTitle',
        'EnableImages': 'false',
        'EnableUserData': 'false',
        'EnableTotalRecordCount': 'false',
      },
      timeout: const Duration(seconds: 20),
    );
    throwIfHttpError(response);
    final data = response.data;
    final rows = data is Map<String, dynamic> ? data['Items'] : null;
    return [
      for (final row in (rows is List ? rows : const []).whereType<Map<String, dynamic>>())
        if (row case {'Id': final String id, 'Name': final String name})
          LibraryTitle(
            id: id,
            kind: row['Type'] == 'Series' ? MediaKind.show : MediaKind.movie,
            names: [name, if (row['OriginalTitle'] case final String original) original],
            year: (row['ProductionYear'] as num?)?.toInt(),
            ids: libraryIdsOf((row['ProviderIds'] as Map?)?.cast<String, Object?>() ?? const {}),
            saga: librarySagaOf((row['ProviderIds'] as Map?)?.cast<String, Object?>() ?? const {}),
          ),
    ];
  }

  @override
  Future<List<MediaItem>> fetchTitlesById(List<String> ids) async {
    final rows = await _rowsById(ids, also: 'Genres');
    return [
      for (final id in ids)
        if (rows[id] case final row?) ?_mapItem(row),
    ];
  }

  @override
  Future<Map<String, String>> fetchSeriesMarks(List<String> seriesIds) async {
    final marks = <String, String>{};
    for (var start = 0; start < seriesIds.length; start += _idsPerRequest) {
      final rows = await _fetchRows('/Items', {
        'userId': connection.userId,
        'Ids': seriesIds.skip(start).take(_idsPerRequest).join(','),
        // The count alone misses one episode replacing another. The date alone
        // misses files older than the newest one: it is the file's own.
        'Fields': 'RecursiveItemCount,DateLastMediaAdded',
        'EnableImages': 'false',
        'EnableTotalRecordCount': 'false',
      });
      for (final row in rows) {
        if (row['Id'] case final String id) marks[id] = '${row['RecursiveItemCount']}/${row['DateLastMediaAdded']}';
      }
    }
    return marks;
  }

  @override
  Future<List<ServerEpisode>> fetchEpisodesOf(String seriesId) async {
    final rows = await _fetchRows('/Shows/$seriesId/Episodes', {
      'userId': connection.userId,
      'isMissing': 'false',
      'enableImages': 'false',
      'enableUserData': 'false',
    });
    return [
      for (final row in rows)
        if (row['LocationType'] != 'Virtual') ?_serverEpisode(row),
    ];
  }

  @override
  Future<Map<String, OwnedEpisodes>> fetchOwnedEpisodes() async {
    final owned = <String, OwnedEpisodes>{};
    for (var start = 0; ; start += _episodesPerRequest) {
      final rows = await _fetchRows('/Items', {
        'userId': connection.userId,
        'Recursive': 'true',
        'IncludeItemTypes': 'Episode',
        'IsMissing': 'false',
        'SortBy': 'DateCreated,SortName',
        'StartIndex': '$start',
        'Limit': '$_episodesPerRequest',
        'EnableImages': 'false',
        'EnableUserData': 'false',
        'EnableTotalRecordCount': 'false',
      }, patience: const Duration(seconds: 45));
      for (final row in rows) {
        if (row case {'SeriesId': final String series} when row['LocationType'] != 'Virtual') {
          if (_serverEpisode(row) case final episode?) (owned[series] ??= OwnedEpisodes()).add(episode);
        }
      }
      if (rows.length < _episodesPerRequest) return owned;
    }
  }

  static ServerEpisode? _serverEpisode(Map<String, dynamic> row) => switch (row['Id']) {
    final String id => ServerEpisode(
      id: id,
      season: (row['ParentIndexNumber'] as num?)?.toInt(),
      number: (row['IndexNumber'] as num?)?.toInt(),
      lastNumber: (row['IndexNumberEnd'] as num?)?.toInt(),
      aired: switch (DateTime.tryParse('${row['PremiereDate']}')) {
        // A date without a zone that means anything.
        final day? => DateTime.utc(day.year, day.month, day.day),
        null => null,
      },
    ),
    _ => null,
  };

  Future<List<Map<String, dynamic>>> _fetchRows(
    String path,
    Map<String, String> query, {
    Duration patience = const Duration(seconds: 20),
  }) async {
    final response = await _http.get(path, queryParameters: query, timeout: patience);
    throwIfHttpError(response);
    final data = response.data;
    final rows = data is Map<String, dynamic> ? data['Items'] : null;
    if (rows is! List) throw const FormatException('The server sent no list');
    return rows.whereType<Map<String, dynamic>>().toList();
  }

  Future<Map<String, Map<String, dynamic>>> _rowsById(List<String> ids, {String? also}) async {
    final pages = await Future.wait([
      for (var start = 0; start < ids.length; start += _idsPerRequest)
        _safeFetchItemsArray('/Items', {
          'userId': connection.userId,
          'Ids': ids.skip(start).take(_idsPerRequest).join(','),
          'Fields': [_hubRowFields, ?also].join(','),
          'EnableTotalRecordCount': 'false',
          ...jellyfinImageQueryParameters,
        }),
    ]);
    return {for (final row in pages.expand((page) => page)) row['Id'] as String: row};
  }

  @override
  Future<List<MediaHub>> fetchShelves(
    List<String> libraryIds, {
    int maxGenres = 12,
    int limit = defaultHubPreviewLimit,
  }) async {
    if (libraryIds.isEmpty) return const [];
    try {
      final (libraries, trends) = await (Future.wait(libraryIds.map(_titlesOf)), WorldTrends.current()).wait;
      final titles = {for (final title in libraries.expand((titles) => titles)) title.id: title}.values.toList();
      if (titles.isEmpty) return const [];

      final now = DateTime.now();
      final popular = pickPopular(
        titles,
        readsOf: (title) => trends.readsOf(names: title.names, kind: title.kind, year: title.year),
        now: now,
        limit: limit,
      );
      final genres = pickGenres(titles, now: now, maxGenres: maxGenres, limit: limit);
      // With only a few of them known to be, the row does not claim it.
      final isTrending = popular.trending >= 5;
      final featured = isTrending ? popular.titles.take(popular.trending).toList() : popular.titles;

      final rows = await _rowsById(
        {
          for (final title in featured) title.id,
          for (final genre in genres)
            for (final title in genre.titles) title.id,
        }.toList(),
      );
      final scope = libraryIds.length == 1 ? 'library.${libraryIds.single}' : 'home';
      MediaHub shelf(String suffix, String Function() name, List<ShelfTitle> titles, {bool more = false}) {
        final items = [
          for (final title in titles)
            if (rows[title.id] case final row?) ?_mapItem(row),
        ];
        return MediaHub(
          id: '$scope.$suffix',
          identifier: '$scope.$suffix',
          title: name(),
          titleBuilder: name,
          type: 'mixed',
          items: items,
          size: items.length,
          more: more,
          serverId: serverId,
          serverName: serverName,
        );
      }

      return [
        shelf(kPopularShelf, () => isTrending ? t.cinema.popularNow : t.cinema.highlights, featured),
        for (final (:genre, :titles, :more) in genres)
          shelf('genre-${genre.id}', () => serverNameInAppLanguage(genre.name), titles, more: more),
      ].where((hub) => hub.items.isNotEmpty).toList();
    } catch (error, stackTrace) {
      appLogger.w('Shelves of $libraryIds unavailable', error: error, stackTrace: stackTrace);
      return const [];
    }
  }
}
