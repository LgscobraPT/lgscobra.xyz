part of '../../jellyfin_client.dart';

/// What the active profile will watch next (see [EpisodesAheadSource]).
mixin _JellyfinEpisodesAheadMethods on _JellyfinClientInternals, _JellyfinShelfMethods, _JellyfinBrowseMethods
    implements EpisodesAheadSource {
  static const _titlesAsked = 40;

  /// Specials and second halves of one file are left out of what comes back.
  static const _spareEpisodes = 6;
  static const _seriesAtOnce = 3;

  @override
  Future<List<SeriesAhead>> fetchEpisodesAhead({
    required int perSeries,
    required int mostSeries,
    required DateTime since,
    Set<String> excludedLibraryIds = const {},
  }) async {
    final oldest = since.millisecondsSinceEpoch ~/ 1000;
    final current = <String, MediaItem>{};
    for (final item in await fetchContinueWatching(count: _titlesAsked, excludedLibraryIds: excludedLibraryIds)) {
      final seriesId = item.grandparentId;
      if (item.kind != MediaKind.episode || seriesId == null || (item.lastViewedAt ?? 0) < oldest) continue;
      if (current.length == mostSeries && !current.containsKey(seriesId)) continue;
      current.putIfAbsent(seriesId, () => item);
    }

    final series = <SeriesAhead>[];
    final wanted = current.entries.toList();
    for (var start = 0; start < wanted.length; start += _seriesAtOnce) {
      series.addAll(
        await Future.wait([
          for (final MapEntry(key: seriesId, value: episode) in wanted.skip(start).take(_seriesAtOnce))
            _episodesFrom(
              seriesId,
              episode,
              perSeries,
            ).then((episodes) => SeriesAhead(id: seriesId, title: episode.grandparentTitle ?? '', episodes: episodes)),
        ]),
      );
    }
    return series;
  }

  Future<List<MediaItem>> _episodesFrom(String seriesId, MediaItem first, int count) async {
    final rows = await _fetchRows('/Shows/${Uri.encodeComponent(seriesId)}/Episodes', {
      'userId': connection.userId,
      'StartItemId': first.id,
      'Limit': '${count + _spareEpisodes}',
      'IsMissing': 'false',
      'IsVirtualUnaired': 'false',
      'Fields': _episodeRowFields,
      ...jellyfinImageQueryParameters,
    });
    final episodes = <MediaItem>[];
    final fromSpecial = isSpecialSeasonNumber(first.parentIndex);
    for (final episode in _mapItems(rows.where((row) => row['LocationType'] != 'Virtual'))) {
      if (episodes.length == count) break;
      if (!episode.isUnwatchedOrInProgress) continue;
      if (!fromSpecial && isSpecialSeasonNumber(episode.parentIndex)) continue;
      if (episodes.isNotEmpty && episodes.last.sharesFileWith(episode)) continue;
      episodes.add(episode);
    }
    return episodes;
  }

  @override
  Future<Set<String>> fetchFinished(List<String> episodeIds) async {
    final finished = <String>{};
    const perRequest = _JellyfinShelfMethods._idsPerRequest;
    for (var start = 0; start < episodeIds.length; start += perRequest) {
      final ids = episodeIds.skip(start).take(perRequest);
      final rows = await _fetchRows('/Items', {
        'userId': connection.userId,
        'Ids': ids.join(','),
        'EnableImages': 'false',
        'EnableTotalRecordCount': 'false',
      });
      finished.addAll(_mapItems(rows).where((item) => !item.isUnwatchedOrInProgress).map((item) => item.id));
    }
    return finished;
  }
}
