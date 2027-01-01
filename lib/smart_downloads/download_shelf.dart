import 'package:flutter/services.dart';

import '../media/episodes_ahead.dart';
import '../media/ids.dart';
import '../media/media_item.dart';
import '../media/media_server_client.dart';
import '../models/download_models.dart';
import '../providers/download_provider.dart';
import '../services/download_storage_service.dart';
import '../services/settings_service.dart';
import '../utils/app_logger.dart';
import '../utils/deletion_notifier.dart';
import '../utils/device_channel.dart';
import 'smart_downloads.dart';

/// The real downloads of one profile.
class DownloadShelf implements EpisodeShelf {
  const DownloadShelf({required this.profileId, required this._downloads, required this._client});

  final String profileId;
  final DownloadProvider _downloads;
  final MediaServerClient? Function() _client;

  @override
  Future<bool> whenLoaded() => _downloads.whenLoadedFor(profileId);

  @override
  bool get isLoaded => _downloads.isLoadedFor(profileId);

  @override
  Map<String, DownloadProgress> get downloads => _downloads.downloads;

  @override
  bool hasRule(MediaItem episode) {
    final server = ServerId(episode.serverId!);
    return [
      episode.grandparentId,
      episode.parentId,
    ].nonNulls.any((id) => _downloads.hasSyncRule(_downloads.syncRuleKeyFor(server, id)));
  }

  @override
  bool get stoppedForSpace => _downloads.downloadsStoppedForSpace;

  @override
  Stream<String> get askedFor => _downloads.askedFor;

  @override
  Stream<String> get removed =>
      DeletionNotifier().stream.where((event) => event.isDownloadOnly).map((event) => event.globalKey);

  @override
  Future<bool> fetch(MediaItem episode) async {
    final client = _client();
    if (client == null) return false;
    return _downloads.queueAutomaticDownload(episode, client, mediaIndex: episode.lightestVersion);
  }

  @override
  Future<void> remove(String key) => switch (_downloads.getProgress(key)?.status) {
    null || DownloadStatus.completed => _downloads.deleteDownload(key),
    _ => _downloads.cancelDownload(key),
  };

  @override
  Future<void> pause(String key) => _downloads.pauseDownload(key);

  @override
  Future<void> resume(String key) async {
    if (_client() case final client?) await _downloads.resumeDownload(key, client);
  }

  @override
  Future<void> retry(String key) async {
    if (_client() case final client?) await _downloads.retryDownload(key, client);
  }

  @override
  Future<void> startOver(String key) async {
    if (_client() case final client?) await _downloads.startOverDownload(key, client);
  }

  @override
  Future<int?> freeBytes() async {
    final storage = DownloadStorageService.instance;
    // A folder picked by hand can be on a card the app only reaches through
    // the system.
    if (storage.isUsingSaf) return null;
    try {
      final folder = await storage.getDownloadsDirectory();
      return await deviceChannel.invokeMethod<int>('getFreeSpace', folder.path);
    } on MissingPluginException {
      return null;
    } catch (error, stackTrace) {
      appLogger.w('Free space could not be read', error: error, stackTrace: stackTrace);
      return null;
    }
  }

  @override
  Future<void> lineRulesChanged() =>
      _downloads.applyDownloadOnWifiOnly(SettingsService.instance.read(SettingsService.downloadOnWifiOnly));
}
