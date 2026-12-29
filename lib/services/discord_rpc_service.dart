import 'dart:async';

import 'package:clock/clock.dart';
import 'package:dart_discord_presence/dart_discord_presence.dart';
import 'package:flutter/foundation.dart';

import '../app_config.dart';
import '../i18n/strings.g.dart';
import '../media/media_item.dart';
import '../media/media_kind.dart';
import '../media/playback_timeline.dart';
import '../utils/app_logger.dart';
import '../utils/formatters.dart';
import '../utils/platform_detector.dart';
import 'base_shared_preferences_service.dart';
import 'settings_service.dart';

final _serverImage = RegExp(r'/Items/([^/?#]+)/Images/([A-Za-z]+)');

/// Where Discord fetches the picture at [path], or null when it is not one of
/// the server's. The server hands pictures out to anyone who knows the id.
/// Everyone who sees the status can read this address, so it is built anew
/// rather than taken from [path], which can carry the viewer's token.
@visibleForTesting
String? discordPictureUrl(String? path) {
  final match = path == null ? null : _serverImage.firstMatch(path);
  if (match == null) return null;
  return '$fixedServerUrl/Items/${match[1]}/Images/${match[2]}?maxHeight=768&quality=85&format=Jpg';
}

/// The room friends can join from the status. [code] is null while the room
/// takes nobody in.
typedef DiscordWatchRoom = ({String? code});

/// Service that manages Discord Rich Presence integration.
///
/// Desktop only (Windows, macOS, Linux). Shows a "Watching" activity for
/// video, also while it is paused or nothing is on yet, and a "Listening"
/// activity for music tracks. Gracefully handles Discord not running.
class DiscordRPCService {
  static const _offeredKey = 'discord_status_offered';

  /// Discord cuts off longer lines and refuses the card.
  static const _maxLineLength = 128;

  /// How far the card may be off before it is corrected: seeks, and waiting
  /// for the server.
  static const _maxDrift = Duration(seconds: 5);

  /// Discord takes five updates in twenty seconds.
  static const _correctionInterval = Duration(seconds: 4);

  static DiscordRPCService? _instance;
  static DiscordRPCService? _testingInstance;
  static DiscordRPCService get instance => _testingInstance ?? (_instance ??= DiscordRPCService._());

  /// Routes [instance] to [service] so playback engines under test publish
  /// to a [forTesting] service instead of the real IPC singleton.
  @visibleForTesting
  static void debugOverrideInstance(DiscordRPCService? service) {
    _testingInstance = service;
  }

  DiscordRPC? _rpc;
  bool _isConnected = false;
  bool _isEnabled = false;
  bool _isInitialized = false;
  bool get isEnabled => _isEnabled;
  bool get isConnected => _isConnected;
  MediaItem? _currentMetadata;
  DateTime? _playbackStartTime;
  final PlaybackTimeline _timeline = PlaybackTimeline();
  double _playbackSpeed = 1.0;
  Timer? _reconnectTimer;
  Timer? _correctionTimer;
  DateTime? _lastPresenceUpdate;
  DiscordWatchRoom? _room;

  /// What the card says: when the title ends or, paused, where it stands.
  DateTime? _publishedEnd;
  Duration? _publishedPosition;
  StreamSubscription<void>? _readySubscription;
  StreamSubscription<void>? _disconnectedSubscription;
  StreamSubscription<dynamic>? _errorSubscription;

  DiscordRPCService._() : _rpcFactory = DiscordRPC.new;

  /// Standalone instance for tests; [rpcFactory] supplies fake clients so no
  /// IPC connection is attempted.
  @visibleForTesting
  DiscordRPCService.forTesting({required this._rpcFactory});

  final DiscordRPC Function() _rpcFactory;

  static bool get isAvailable =>
      discordApplicationId.isNotEmpty && PlatformDetector.isDesktopOS() && DiscordRPC.isAvailable;

  /// Whether this person is still to be asked about showing their status;
  /// asking counts, whatever the answer.
  static Future<bool> claimOffer() async {
    if (!isAvailable) return false;
    final prefs = await BaseSharedPreferencesService.sharedCache();
    if (prefs.getBool(_offeredKey) ?? false) return false;
    await prefs.setBool(_offeredKey, true);
    return !(await SettingsService.getInstance()).read(SettingsService.enableDiscordRPC);
  }

  /// Initialize the service. Call once at app startup (main.dart).
  Future<void> initialize() async {
    if (!isAvailable) {
      appLogger.d('Discord RPC not available on this platform');
      return;
    }

    if (_isInitialized) return;
    _isInitialized = true;

    final settings = await SettingsService.getInstance();
    _isEnabled = settings.read(SettingsService.enableDiscordRPC);

    if (_isEnabled) {
      await _connect();
    }
  }

  Future<void> setEnabled(bool enabled) async {
    if (_isEnabled == enabled) return;

    _isEnabled = enabled;

    if (enabled) {
      await _connect();
    } else {
      _disconnect();
    }
  }

  /// Start showing presence for media playback.
  Future<void> startPlayback(MediaItem metadata) async {
    _currentMetadata = metadata;
    _playbackStartTime = clock.now();
    _timeline.reset(duration: metadata.durationMs != null ? Duration(milliseconds: metadata.durationMs!) : null);
    _playbackSpeed = 1.0;
    // After the caller's turn: a session that binds paused says so in it.
    await Future<void>.value();
    if (identical(_currentMetadata, metadata)) await _updatePresence();
  }

  /// Update current playback position (for progress bar)
  void updatePosition(Duration position) {
    _timeline.updatePosition(position);
    if (_isConnected && _currentMetadata != null && _hasDrifted) _correct();
  }

  bool get _hasDrifted {
    if (_playbackStartTime == null) {
      final published = _publishedPosition;
      return published != null && (_timeline.position - published).abs() > _maxDrift;
    }
    final published = _publishedEnd;
    final end = _endsAt();
    return published != null && end != null && end.difference(published).abs() > _maxDrift;
  }

  void _correct() {
    if (_correctionTimer?.isActive ?? false) return;
    final last = _lastPresenceUpdate;
    final since = last == null ? _correctionInterval : clock.now().difference(last);
    if (since >= _correctionInterval) {
      unawaited(_updatePresence());
      return;
    }
    _correctionTimer = Timer(_correctionInterval - since, () {
      if (_currentMetadata != null && _hasDrifted) unawaited(_updatePresence());
    });
  }

  /// The Watch Together room this person is in, or null outside one.
  void setRoom(DiscordWatchRoom? room) {
    if (_room == room) return;
    _room = room;
    unawaited(_updatePresence());
  }

  /// Update current playback speed (for accurate remaining time calculation)
  void updatePlaybackSpeed(double speed) {
    if (_playbackSpeed == speed) return;
    _playbackSpeed = speed;
    if (_playbackStartTime != null) unawaited(_updatePresence());
  }

  /// Resume playback (restore timestamp)
  Future<void> resumePlayback() async {
    if (_currentMetadata == null) return;

    _playbackStartTime = clock.now();
    await _updatePresence();
  }

  /// Pause - clear timestamp. A video's card then says where it stands; a
  /// track's is withdrawn (see [_updatePresence]).
  Future<void> pausePlayback() async {
    if (_currentMetadata == null) return;
    _playbackStartTime = null;
    await _updatePresence();
  }

  Future<void> stopPlayback() async {
    if (_currentMetadata == null) return;
    _currentMetadata = null;
    _playbackStartTime = null;
    _playbackSpeed = 1.0;
    await _updatePresence();
  }

  Future<void> _clearPresence() async {
    _publishedEnd = null;
    _publishedPosition = null;
    try {
      await _rpc?.clearPresence();
    } catch (e) {
      appLogger.d('Failed to clear Discord presence', error: e);
    }
  }

  /// Dispose the service (call on app shutdown)
  Future<void> dispose() async {
    _reconnectTimer?.cancel();
    _disconnect();
  }

  Future<void> _connect() async {
    if (_rpc != null) return;

    // Bound to this attempt's client so deferred continuations (the initialize
    // await and the ready/disconnected listeners) can detect that a
    // disable/enable cycle replaced the client and stand down instead of
    // acting on — or tearing down — the successor.
    DiscordRPC? rpc;
    try {
      rpc = _rpcFactory();
      _rpc = rpc;

      _readySubscription = rpc.onReady.listen((_) async {
        if (!identical(_rpc, rpc)) return; // stale event from a replaced client
        _isConnected = true;
        appLogger.i('Discord RPC connected');

        // Small delay to let Discord stabilize after connection
        await Future.delayed(const Duration(milliseconds: 200));
        // The client may have been replaced while we waited; don't publish
        // presence on the successor's behalf.
        if (!identical(_rpc, rpc)) return;

        await _updatePresence();
      });

      _disconnectedSubscription = rpc.onDisconnected.listen((_) {
        if (!identical(_rpc, rpc)) return; // stale event from a replaced client
        appLogger.i('Discord RPC disconnected');
        // A disposed/lost DiscordRPC cannot be re-initialized and _connect
        // no-ops while _rpc is set — tear the dead client down before arming
        // the reconnect timer so its _connect builds a fresh client.
        _teardownRpc();
        _scheduleReconnect();
      });

      _errorSubscription = rpc.onError.listen((error) {
        appLogger.w('Discord RPC error: $error');
      });

      await rpc.initialize(discordApplicationId);
    } catch (e) {
      appLogger.w('Failed to initialize Discord RPC', error: e);
      // Only clean up when this attempt's client is still current. A stale
      // failure's client was already torn down by whoever replaced it, and
      // _teardownRpc disposes whatever _rpc holds now — the successor.
      if (identical(_rpc, rpc)) {
        _teardownRpc();
        _scheduleReconnect();
      }
    }
  }

  void _disconnect() {
    _reconnectTimer?.cancel();
    _teardownRpc();
  }

  /// Tear down the current client synchronously: cancel the event
  /// subscriptions and dispose the captured client. `_rpc` is nulled at once
  /// so a concurrently armed `_connect` (the reconnect timer's callback)
  /// builds a fresh client instead of bailing on the dead one. The cancel and
  /// dispose futures carry no work this class depends on.
  void _teardownRpc() {
    final rpc = _rpc;
    _rpc = null;
    _isConnected = false;
    _correctionTimer?.cancel();

    unawaited(_readySubscription?.cancel());
    unawaited(_disconnectedSubscription?.cancel());
    unawaited(_errorSubscription?.cancel());
    _readySubscription = null;
    _disconnectedSubscription = null;
    _errorSubscription = null;

    if (rpc == null) return;
    try {
      unawaited(rpc.dispose());
    } catch (e) {
      appLogger.d('Error disposing Discord RPC', error: e);
    }
  }

  void _scheduleReconnect() {
    if (!_isEnabled) return;

    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(const Duration(seconds: 30), () {
      if (_isEnabled && !_isConnected) {
        _connect();
      }
    });
  }

  Future<void> _updatePresence() async {
    final rpc = _rpc;
    if (rpc == null || !_isConnected) return;

    final metadata = _currentMetadata;
    final paused = _playbackStartTime == null;
    // No card for paused music. Discord runs an "elapsed" counter from the
    // activity's creation when no timestamps are sent, so a Listening card
    // reads as still playing, and a paused session can sit in the mini-player
    // for hours. A paused video says that it is paused.
    if (metadata != null && metadata.kind == MediaKind.track && paused) {
      await _clearPresence();
      return;
    }

    final end = _endsAt();
    _lastPresenceUpdate = clock.now();
    _publishedEnd = metadata == null || paused ? null : end;
    _publishedPosition = metadata != null && paused ? _timeline.position : null;
    try {
      await rpc.setPresence(metadata == null ? _idlePresence() : _titlePresence(metadata, end));
    } catch (e) {
      appLogger.d('Failed to update Discord presence', error: e);
    }
  }

  /// The app is open and nothing is on.
  DiscordPresence _idlePresence() => DiscordPresence(
    type: DiscordActivityType.watching,
    details: _line(_room == null ? t.discord.browsing : t.discord.inRoom),
    state: _room?.code == null ? null : _line(t.discord.waitingForFriends),
    statusDisplayType: DiscordStatusDisplayType.name,
    buttons: _buttons(),
  );

  DiscordPresence _titlePresence(MediaItem metadata, DateTime? end) {
    final picture = discordPictureUrl(_presenceThumbPath(metadata));
    final track = metadata.kind == MediaKind.track;
    return DiscordPresence(
      type: track ? DiscordActivityType.listening : DiscordActivityType.watching,
      details: _line(_buildDetails(metadata)),
      state: _buildState(metadata, end),
      timestamps: _buildTimestamps(end),
      statusDisplayType: DiscordStatusDisplayType.details,
      largeAsset: picture == null ? null : DiscordAsset(url: picture, text: _line(_buildLargeImageText(metadata))),
      buttons: track ? null : _buttons(),
    );
  }

  /// Only other people see buttons on a card, never its owner.
  List<DiscordButton>? _buttons() {
    final code = _room?.code;
    return code == null ? null : [DiscordButton(label: t.discord.join, url: '$roomInvitePageUrl#$code')];
  }

  /// [text] as Discord takes it: 2 to 128 characters, else null.
  static String? _line(String? text, {int max = _maxLineLength}) {
    final trimmed = text?.trim() ?? '';
    if (trimmed.isEmpty) return null;
    if (trimmed.length <= max) return trimmed.padRight(2, '\u200b');
    return '${String.fromCharCodes(trimmed.runes.take(max ~/ 2 - 1))}…';
  }

  /// The image Discord shows: series poster for episodes (falling back to the
  /// episode thumb), album art for tracks — never the artist portrait — and
  /// the item's own poster otherwise.
  String? _presenceThumbPath(MediaItem metadata) {
    if (metadata.kind == MediaKind.track) return metadata.thumbPath;
    return metadata.grandparentThumbPath ?? metadata.thumbPath;
  }

  /// When what is on will be over at this speed; null for an unknown length.
  DateTime? _endsAt() {
    final duration = _timeline.duration;
    if (duration == null || duration <= Duration.zero) return null;
    return clock.now().add((duration - _timeline.position) * (1 / _playbackSpeed));
  }

  /// Timestamps for Discord's progress bar.
  DiscordTimestamps? _buildTimestamps(DateTime? end) {
    final started = _playbackStartTime;
    if (started == null) return null;
    if (end == null) return DiscordTimestamps.started(started);
    return DiscordTimestamps.range(end.subtract(_timeline.duration! * (1 / _playbackSpeed)), end);
  }

  /// Build the main "details" line (first line of presence)
  String _buildDetails(MediaItem metadata) {
    switch (metadata.kind) {
      case MediaKind.movie:
        final year = metadata.year != null ? ' (${metadata.year})' : '';
        return (metadata.title ?? '') + year;

      case MediaKind.episode:
        // Show: "Show Name" or just episode title if no show name
        return metadata.grandparentTitle ?? metadata.title ?? '';

      default:
        return metadata.title ?? '';
    }
  }

  /// The second line: the artist of a track; for a video the episode, and
  /// when it ends or where it is paused.
  String? _buildState(MediaItem metadata, DateTime? end) {
    // Same artist the OS media session shows: the performing artist, album
    // artist as fallback.
    if (metadata.kind == MediaKind.track) return _line(metadata.trackArtistTitle);
    final time = _playbackStartTime == null
        ? t.discord.pausedAt(time: formatDurationTimestamp(_timeline.position))
        : end == null
        ? null
        : t.discord.endsAt(time: formatClockTime(end, is24Hour: PlatformDispatcher.instance.alwaysUse24HourFormat));
    final episode = metadata.kind == MediaKind.episode ? _episodeLabel(metadata) : null;
    if (time == null) return _line(episode);
    // A long episode title gives way to the time.
    final label = _line(episode, max: _maxLineLength - time.length - 3);
    return _line(label == null ? time : '$label · $time');
  }

  /// "S1 E5 - Episode Title"
  String? _episodeLabel(MediaItem metadata) {
    final season = metadata.parentIndex;
    final episode = metadata.index;
    if (season == null || episode == null) return metadata.title;
    final title = metadata.title;
    return title == null || title.isEmpty ? 'S$season E$episode' : 'S$season E$episode - $title';
  }

  /// Hover text for the large image: the album for a track, the series or
  /// title otherwise.
  String _buildLargeImageText(MediaItem metadata) {
    if (metadata.kind == MediaKind.track) {
      return metadata.albumTitle ?? metadata.trackArtistTitle ?? metadata.title ?? '';
    }
    return metadata.grandparentTitle ?? metadata.title ?? '';
  }
}
