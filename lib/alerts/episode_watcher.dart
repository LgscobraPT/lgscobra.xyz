import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../media/library_change_event.dart';
import '../media/media_kind.dart';
import '../navigation/profile_navigation_scope.dart';
import '../profiles/active_profile_provider.dart';
import '../providers/multi_server_provider.dart';
import '../screens/video_player_screen.dart';
import '../services/deep_links/deep_link.dart';
import '../services/jellyfin_client.dart';
import '../services/settings_service.dart';
import '../services/storage_service.dart';
import '../utils/app_logger.dart';
import '../utils/library_content_notifier.dart';
import '../utils/platform_detector.dart';
import '../utils/snackbar_helper.dart';
import '../watchlist/library_titles.dart';
import '../watchlist/watchlist.dart';
import 'background_check.dart';
import 'episode_alerts.dart';

/// Looks for new episodes while the app is open and tells about them: in the
/// app when it is in front, with a notification of the system when it is not.
class EpisodeWatcher extends StatefulWidget {
  const EpisodeWatcher({super.key, required this.child});

  final Widget child;

  @override
  State<EpisodeWatcher> createState() => _EpisodeWatcherState();
}

class _EpisodeWatcherState extends State<EpisodeWatcher> with WidgetsBindingObserver {
  static const _every = Duration(minutes: 30);

  /// The start of the app has better things to load.
  static const _afterStart = Duration(seconds: 12);

  /// A download often brings several episodes, one after the other.
  static const _afterChange = Duration(seconds: 40);

  late final EpisodeAlerts _alerts = context.read<EpisodeAlerts>();
  late final Watchlist _list = context.read<Watchlist>();
  late final MultiServerProvider _servers = context.read<MultiServerProvider>();
  late final ValueNotifier<bool> _enabled = SettingsService.instance.listenable(SettingsService.episodeAlerts);
  // Cancelled in dispose.
  // ignore: cancel_subscriptions
  StreamSubscription<LibraryChangeEvent>? _changes;
  Timer? _next;
  DateTime? _nextAt;
  bool _checking = false;
  Set<String> _wanted = const {};

  @override
  void initState() {
    super.initState();
    if (SettingsService.instanceOrNull == null) return;
    WidgetsBinding.instance.addObserver(this);
    _wanted = _series();
    _list.addListener(_listChanged);
    _enabled.addListener(_enabledChanged);
    _changes = LibraryContentNotifier().stream.listen((event) {
      if (event.itemsAdded || event.itemsUpdated) _checkIn(_afterChange);
    });
    _checkIn(_afterStart);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _next?.cancel();
    if (_changes case final changes?) {
      unawaited(changes.cancel());
      _list.removeListener(_listChanged);
      _enabled.removeListener(_enabledChanged);
    }
    super.dispose();
  }

  Set<String> _series() => {
    for (final entry in _list.entries)
      if (entry.kind == MediaKind.show) entry.titleKey,
  };

  /// A series put on the list has to be known before its next episode comes.
  void _listChanged() {
    final wanted = _series();
    if (wanted.difference(_wanted).isNotEmpty) _checkIn(_afterStart);
    _wanted = wanted;
  }

  void _enabledChanged() {
    if (_enabled.value) {
      _checkIn(Duration.zero);
    } else {
      _next?.cancel();
      _nextAt = null;
      unawaited(BackgroundCheck.stop(context.read<StorageService>().prefs));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !Platform.isAndroid) return;
    // The timer slept with the app, and the check in the background may have
    // found something.
    unawaited(_alerts.reload());
    _checkIn(const Duration(seconds: 5));
  }

  /// Checks after [delay], or sooner if that was planned already.
  void _checkIn(Duration delay) {
    if (!_enabled.value) return;
    final at = DateTime.now().add(delay);
    if (_nextAt?.isBefore(at) ?? false) return;
    _next?.cancel();
    _nextAt = at;
    _next = Timer(delay, () => unawaited(_check()));
  }

  bool get _inFront => WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  Future<void> _check() async {
    _nextAt = null;
    if (!mounted || _checking) return;
    // A phone puts the app to sleep; from there on it is the background check.
    if (!PlatformDetector.isDesktopOS() && !_inFront) return;
    final client = _servers.serverManager.visibleOnlineClients.values.whereType<JellyfinClient>().firstOrNull;
    if (client == null) {
      _checkIn(const Duration(minutes: 1));
      return;
    }
    _checking = true;
    try {
      final serverTitles = context.read<ServerTitles>();
      final storage = context.read<StorageService>();
      final profile = context.read<ActiveProfileProvider>().active;
      if (Platform.isAndroid) await _alerts.reload();
      // A device new to this account has no list until it asks for it.
      await _list.sync();
      final library = await serverTitles.load(again: true);
      if (library == null) return;
      final found = await _alerts.check(wanted: _list.entries, library: library, source: client);
      if (!mounted) return;
      if (_wanted.isNotEmpty && profile != null) {
        await BackgroundCheck.plan(storage.prefs, profile: profile, connection: client.connection);
      }
      if (found.isNotEmpty) _tell(found, client);
    } catch (error, stackTrace) {
      appLogger.w('New episodes could not be looked for', error: error, stackTrace: stackTrace);
    } finally {
      _checking = false;
      if (mounted) _checkIn(_every);
    }
  }

  void _tell(List<EpisodeAlert> found, JellyfinClient client) {
    if (!_inFront) {
      final profile = context.read<ActiveProfileProvider>().active;
      if (profile == null) return;
      unawaited(
        notifyOf(
          found,
          linkTo: (alert) => TitleLink(serverId: client.serverId, itemId: alert.seriesId, profile: profile.id),
          private: profile.isPinProtected,
        ),
      );
      return;
    }
    // A film is not the moment; the mark on the watchlist stays.
    if (VideoPlayerScreenState.activeGlobalKey != null) return;
    showMainSnackBar(found.length == 1 ? '${found.single.title}: ${found.single.text}' : summaryOf(found));
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
