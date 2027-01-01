part of '../../jellyfin_client.dart';

/// A few titles by chance (see [RandomTitlesSource]).
mixin _JellyfinRandomTitlesMethods on _JellyfinClientInternals, _JellyfinShelfMethods implements RandomTitlesSource {
  @override
  Future<List<List<MediaItem>>> fetchRandomTitles(List<String> libraryIds, {required int limit}) async {
    final pages = await Future.wait([
      for (final libraryId in libraryIds)
        _fetchRows('/Items', {
          'userId': connection.userId,
          'ParentId': libraryId,
          'Recursive': 'true',
          'IncludeItemTypes': 'Movie,Series',
          'ImageTypes': 'Backdrop',
          'SortBy': 'Random',
          'Limit': '$limit',
          'Fields': '$_hubRowFields,Genres',
          'EnableTotalRecordCount': 'false',
          ...jellyfinImageQueryParameters,
        }),
    ]);
    return [
      for (final rows in pages) [for (final row in rows) ?_mapItem(row)],
    ];
  }
}
