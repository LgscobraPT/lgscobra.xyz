part of '../../jellyfin_client.dart';

/// Every title with what searching on this device takes (see
/// [SearchTitlesSource]).
mixin _JellyfinSearchMethods on _JellyfinClientInternals, _JellyfinViewerMethods, _JellyfinShelfMethods
    implements SearchTitlesSource {
  static const _mostSearched = 6000;

  /// Milliseconds.
  static const _longestStretch = 6;

  @override
  Future<List<SearchTitle>> fetchSearchTitles(List<MediaLibrary> libraries) async {
    await ViewerHistory.active?.pull(this);
    final (trends, pages) = await (
      WorldTrends.current(),
      Future.wait([
        for (final library in libraries)
          _fetchRows('/Items', {
            'userId': connection.userId,
            'ParentId': library.id,
            'Recursive': 'true',
            'IncludeItemTypes': 'Movie,Series',
            'Fields': 'Genres,OriginalTitle',
            'Limit': '$_mostSearched',
            // One of each: a list this long is no place for spare pictures.
            'EnableImageTypes': 'Primary,Backdrop,Logo',
            'ImageTypeLimit': '1',
            'EnableTotalRecordCount': 'false',
          }).then((rows) => (library: library, rows: rows)),
      ]),
    ).wait;
    final titles = <SearchTitle>[];
    final sinceBreak = Stopwatch()..start();
    for (final (:library, :rows) in pages) {
      for (final row in rows.map(ViewerHistory.overlay)) {
        // Thousands of titles at once would hold up what is moving on screen.
        if (sinceBreak.elapsedMilliseconds >= _longestStretch) {
          await Future<void>.delayed(Duration.zero);
          sinceBreak.reset();
        }
        final item = _mapItem(row);
        if (item == null) continue;
        titles.add(
          SearchTitle(
            item.copyWith(libraryId: library.id, libraryTitle: library.title),
            genres: [for (final genre in item.genres ?? const <String>[]) commonServerName(genre)],
            reads: trends.readsOf(names: [?item.title, ?item.originalTitle], kind: item.kind, year: item.year),
          ),
        );
      }
    }
    return titles;
  }
}
