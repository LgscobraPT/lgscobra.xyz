part of '../../jellyfin_client.dart';

/// Where the active profile stands in a series (see [SeriesProgressSource]).
mixin _JellyfinSeriesProgressMethods on _JellyfinClientInternals, _JellyfinViewerMethods, _JellyfinShelfMethods
    implements SeriesProgressSource {
  static const _latestEpisodes = 200;

  @override
  Future<SeriesProgress> fetchSeriesProgress(String seriesId) async {
    await ViewerHistory.active?.pull(this);
    final (episodes, series) = await (
      _fetchRows('/Shows/${Uri.encodeComponent(seriesId)}/Episodes', {
        'userId': connection.userId,
        'isMissing': 'false',
        'enableImages': 'false',
      }),
      _fetchRows('/Items', {
        'userId': connection.userId,
        'Ids': seriesId,
        'EnableImages': 'false',
        'EnableTotalRecordCount': 'false',
      }),
    ).wait;
    return SeriesProgress([
      for (final row in episodes.map(ViewerHistory.overlay))
        if (row['LocationType'] != 'Virtual') ?_seriesEpisode(row),
    ], isAiring: series.firstOrNull?['Status'] == 'Continuing');
  }

  @override
  Future<Map<String, List<DateTime>>> fetchEpisodeTimes() async {
    final times = <String, List<DateTime>>{};
    void add(String? seriesId, DateTime? at) {
      if (seriesId != null && at != null) times.putIfAbsent(seriesId, () => []).add(at);
    }

    if (ViewerHistory.active case final history?) {
      await history.pull(this);
      for (final entry in history.entries.values) {
        if (entry.played) add(entry.seriesId, DateTime.fromMillisecondsSinceEpoch(entry.at));
      }
      return times;
    }
    final rows = await _fetchRows('/Items', {
      'userId': connection.userId,
      'Recursive': 'true',
      'IncludeItemTypes': 'Episode',
      'Filters': 'IsPlayed',
      'SortBy': 'DatePlayed',
      'SortOrder': 'Descending',
      'Limit': '$_latestEpisodes',
      'EnableImages': 'false',
      'EnableTotalRecordCount': 'false',
    });
    for (final row in rows) {
      add(row['SeriesId'] as String?, _lastPlayed(row));
    }
    return times;
  }

  static DateTime? _lastPlayed(Map<String, dynamic> row) => switch (row['UserData']) {
    {'LastPlayedDate': final String date} => DateTime.tryParse(date)?.toLocal(),
    _ => null,
  };

  static SeriesEpisode? _seriesEpisode(Map<String, dynamic> row) {
    if (row case {'Id': final String id}) {
      final seen = row['UserData'] is Map<String, dynamic> ? row['UserData'] as Map<String, dynamic> : const {};
      Duration ticks(Object? value) => Duration(microseconds: ((value as num?) ?? 0) ~/ 10);
      return SeriesEpisode(
        id: id,
        season: (row['ParentIndexNumber'] as num?)?.toInt(),
        number: (row['IndexNumber'] as num?)?.toInt(),
        length: ticks(row['RunTimeTicks']),
        position: ticks(seen['PlaybackPositionTicks']),
        played: seen['Played'] == true,
        at: _lastPlayed(row),
      );
    }
    return null;
  }
}
