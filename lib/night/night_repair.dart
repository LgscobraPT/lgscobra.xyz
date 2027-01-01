import '../media/ids.dart';
import '../media/media_item.dart';
import '../media/media_server_client.dart';
import '../services/jellyfin_client.dart';
import '../services/offline_watch_sync_service.dart';
import '../utils/app_logger.dart';
import '../utils/watch_state_notifier.dart';
import 'night_watch.dart';

/// Takes back what a night without anybody awake did to the watch history.
///
/// The server marked every episode as watched, so "Continue watching" would
/// offer one that nobody has got to yet.
class NightRepair {
  /// It begins once the last one has been told about, which is [after].
  NightRepair(this.night, {required this._client, this._offline, Future<void>? after})
    : _last = after ?? Future.value();

  final Night night;

  /// Null while there is no server to tell; then it goes to [_offline], which
  /// tells it later.
  final MediaServerClient? _client;
  final OfflineWatchSyncService? _offline;

  /// One after another: a choice can come while the first guess is still on its
  /// way.
  Future<void> _last;

  /// What each title is known to be by now: watched, or not. All but the last
  /// one ran out, which the server takes for watched.
  late final Map<int, bool> _told = {for (var index = 0; index < night.titles.length - 1; index++) index: true};

  /// Everything up to [mark] was seen, and nothing after it.
  Future<void> goBackTo(NightMark mark) => _run(() async {
    // The player may have told about the last one since.
    _told.remove(night.titles.length - 1);
    for (final (index, title) in night.titles.indexed) {
      if (index == mark.title) {
        await _place(title, mark.position);
        _told.remove(index);
      } else {
        // Seen some other time, it stays seen.
        await _mark(index, watched: index < mark.title || title.item.isWatched);
      }
    }
  });

  /// Somebody was awake all along. [last] is where the last title stopped, if
  /// that was before its end.
  Future<void> undo({Duration? last}) => _run(() async {
    final end = night.titles.length - 1;
    for (var index = 0; index < end; index++) {
      await _mark(index, watched: true);
    }
    if (last == null) {
      await _mark(end, watched: true);
    } else {
      await _place(night.titles[end], last);
      _told.remove(end);
    }
  });

  Future<void> _run(Future<void> Function() steps) => _last = _last.then((_) async {
    try {
      await steps();
    } catch (error, stackTrace) {
      appLogger.w('The episodes of the night could not be put back', error: error, stackTrace: stackTrace);
    }
  });

  Future<void> _mark(int index, {required bool watched}) async {
    if (_told[index] == watched) return;
    final item = night.titles[index].item;
    final serverId = item.serverId;
    if (serverId == null) return;
    final client = _client;
    if (client != null) {
      await (watched ? client.markWatched(item) : client.markUnwatched(item));
      WatchStateNotifier().notifyWatched(
        item: item,
        isNowWatched: watched,
        cacheServerId: client.cacheServerId,
        serverAcknowledged: true,
      );
    } else if (watched) {
      await _offline?.queueMarkWatched(serverId: ServerId(serverId), itemId: item.id);
    } else {
      await _offline?.queueMarkUnwatched(serverId: ServerId(serverId), itemId: item.id);
    }
    _told[index] = watched;
  }

  Future<void> _place(NightTitle title, Duration position) async {
    final item = title.item;
    final client = _client;
    final serverId = item.serverId;
    if (serverId == null) return;
    if (client == null) {
      await _offline?.queueMarkUnwatched(serverId: ServerId(serverId), itemId: item.id);
      await _offline?.queueProgressUpdate(
        serverId: ServerId(serverId),
        itemId: item.id,
        viewOffset: position.inMilliseconds,
        duration: item.durationMs,
      );
      return;
    }
    if (client is! JellyfinClient) return;
    await client.putBack(item, position, watched: item.isWatched);
    _tellPages(item, client, position);
  }

  void _tellPages(MediaItem item, MediaServerClient client, Duration position) {
    if (!item.isWatched) {
      WatchStateNotifier().notifyWatched(
        item: item,
        isNowWatched: false,
        cacheServerId: client.cacheServerId,
        serverAcknowledged: true,
      );
    }
    WatchStateNotifier().notifyProgress(
      item: item,
      viewOffset: position.inMilliseconds,
      duration: item.durationMs ?? 0,
      cacheServerId: client.cacheServerId,
      watchedThreshold: client.watchedThreshold,
      serverAcknowledged: true,
    );
  }
}
