import 'dart:async';

import 'package:plezy/media/episodes_ahead.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_part.dart';
import 'package:plezy/media/media_version.dart';
import 'package:plezy/models/download_models.dart';
import 'package:plezy/smart_downloads/smart_downloads.dart';

import '../test_helpers/media_items.dart';

/// A server with series of twenty episodes of 1 GB each.
class FakeEpisodeServer implements EpisodesAheadSource {
  final Map<String, int> watchedOf = {};
  final Set<String> gone = {};
  int size = SmartDownloads.gigabyte;
  bool down = false;
  Completer<void>? slow;

  MediaItem episode(String series, int number) => testMediaItem(
    id: '$series-$number',
    kind: MediaKind.episode,
    serverId: 'server',
    grandparentId: series,
    grandparentTitle: series,
    parentId: '$series-season',
    parentIndex: 1,
    index: number,
    mediaVersions: [
      MediaVersion(
        id: '$series-$number',
        height: 1080,
        parts: [MediaPart(id: '$series-$number', sizeBytes: size)],
      ),
    ],
  );

  @override
  Future<List<SeriesAhead>> fetchEpisodesAhead({
    required int perSeries,
    required int mostSeries,
    required DateTime since,
    Set<String> excludedLibraryIds = const {},
  }) async {
    await slow?.future;
    if (down) throw Exception('no answer');
    return [
      for (final MapEntry(key: series, value: watched) in watchedOf.entries.take(mostSeries))
        if (!gone.contains(series))
          SeriesAhead(
            id: series,
            title: series,
            episodes: [
              for (var number = watched + 1; number <= 20 && number <= watched + perSeries; number++)
                episode(series, number),
            ],
          ),
    ];
  }

  @override
  Future<Set<String>> fetchFinished(List<String> episodeIds) async => {
    for (final id in episodeIds)
      if (id.split('-') case [final series, final number])
        if (!gone.contains(series) && int.parse(number) <= (watchedOf[series] ?? 0)) id,
  };
}

class FakeShelf implements EpisodeShelf {
  @override
  final Map<String, DownloadProgress> downloads = {};
  final Set<String> ruled = {};
  final List<String> log = [];
  final _askedFor = StreamController<String>.broadcast(sync: true);
  final _removed = StreamController<String>.broadcast(sync: true);
  int? free;

  @override
  bool isLoaded = true;
  @override
  bool stoppedForSpace = false;

  List<String> get names => [for (final key in downloads.keys) key.split(':').last];

  void put(String id, [DownloadStatus status = DownloadStatus.completed]) =>
      downloads['server:$id'] = DownloadProgress(globalKey: 'server:$id', status: status);

  void finishAll() {
    for (final key in downloads.keys.toList()) {
      downloads[key] = downloads[key]!.copyWith(status: DownloadStatus.completed);
    }
  }

  void askFor(String id) => _askedFor.add('server:$id');

  void deleteByHand(String id) {
    downloads.remove('server:$id');
    _removed.add('server:$id');
  }

  @override
  Future<bool> whenLoaded() async => isLoaded;
  @override
  bool hasRule(MediaItem episode) => ruled.contains(episode.grandparentId);
  @override
  Stream<String> get askedFor => _askedFor.stream;
  @override
  Stream<String> get removed => _removed.stream;

  @override
  Future<bool> fetch(MediaItem episode) async {
    log.add('fetch ${episode.id}');
    put(episode.id, DownloadStatus.queued);
    return true;
  }

  @override
  Future<void> remove(String key) async {
    log.add('remove ${key.split(':').last}');
    downloads.remove(key);
    _removed.add(key);
  }

  void _set(String word, String key, DownloadStatus status) {
    log.add('$word ${key.split(':').last}');
    downloads[key] = downloads[key]!.copyWith(status: status);
  }

  @override
  Future<void> pause(String key) async => _set('pause', key, DownloadStatus.paused);
  @override
  Future<void> resume(String key) async => _set('resume', key, DownloadStatus.queued);
  @override
  Future<void> retry(String key) async => _set('retry', key, DownloadStatus.queued);
  @override
  Future<void> startOver(String key) async => _set('start over', key, DownloadStatus.queued);
  @override
  Future<int?> freeBytes() async => free;
  @override
  Future<void> lineRulesChanged() async {}
}
