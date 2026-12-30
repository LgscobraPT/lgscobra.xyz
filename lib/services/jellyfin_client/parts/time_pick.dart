part of '../../jellyfin_client.dart';

/// How long everything takes, to pick something that ends on time (see
/// [TimedTitlesSource]).
mixin _JellyfinTimePickMethods on _JellyfinClientInternals, _JellyfinViewerMethods, _JellyfinShelfMethods
    implements TimedTitlesSource {
  static const _mostTimed = 6000;

  @override
  Future<List<TimedTitle>> fetchTimedTitles(List<String> libraryIds) async {
    await ViewerHistory.active?.pull(this);
    final pages = await Future.wait([
      for (final libraryId in libraryIds)
        _fetchRows('/Items', {
          'userId': connection.userId,
          'ParentId': libraryId,
          'Recursive': 'true',
          'IncludeItemTypes': 'Movie,Series',
          'Fields': 'Genres',
          'Limit': '$_mostTimed',
          'EnableImages': 'false',
          'EnableTotalRecordCount': 'false',
        }),
    ]);
    return [for (final row in pages.expand((rows) => rows).map(ViewerHistory.overlay)) ?_timedTitle(row)];
  }

  static TimedTitle? _timedTitle(Map<String, dynamic> row) {
    if (row case {'Id': final String id, 'Name': final String name}) {
      final seen = row['UserData'] is Map<String, dynamic> ? row['UserData'] as Map<String, dynamic> : const {};
      Duration ticks(Object? value) => Duration(microseconds: ((value as num?) ?? 0) ~/ 10);
      return TimedTitle(
        id: id,
        name: name,
        kind: row['Type'] == 'Series' ? MediaKind.show : MediaKind.movie,
        length: ticks(row['RunTimeTicks']),
        position: ticks(seen['PlaybackPositionTicks']),
        watched: seen['Played'] == true,
        rating: (row['CommunityRating'] as num?)?.toDouble(),
        year: (row['ProductionYear'] as num?)?.toInt(),
        genres: (row['Genres'] as List? ?? const []).whereType<String>().toList(),
      );
    }
    return null;
  }

  @override
  Future<List<MediaItem>> fetchTimedItems(List<String> ids) async {
    final rows = await _rowsById(ids, fields: '$_hubRowFields,Genres');
    return [
      for (final id in ids)
        if (rows[id] case final row?) ?_mapItem(row),
    ];
  }

  @override
  Future<MediaItem?> fetchEpisodeToPlay(String seriesId) async {
    final next = await _safeFetchItemsArray('/Shows/NextUp', {
      'seriesId': seriesId,
      'userId': connection.userId,
      'Limit': '1',
      'Fields': _episodeRowFields,
      ...jellyfinImageQueryParameters,
    });
    return next.isEmpty ? null : _mapItem(next.first);
  }
}
