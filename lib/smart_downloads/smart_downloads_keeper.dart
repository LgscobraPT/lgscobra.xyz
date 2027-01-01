import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/offline_mode_provider.dart';
import '../screens/video_player_screen.dart';
import '../utils/platform_detector.dart';
import '../utils/watch_state_notifier.dart';
import 'smart_downloads.dart';

/// Whether this is a device someone takes along.
bool get isDeviceToTakeAlong =>
    (Platform.isAndroid || Platform.isIOS) && !PlatformDetector.isTV() && !PlatformDetector.isAutomotive();

/// Gives [SmartDownloads] its moments: when the app comes to the front, when
/// there is Wi-Fi again, after an episode.
class SmartDownloadsKeeper extends StatefulWidget {
  const SmartDownloadsKeeper({super.key, required this.child});

  final Widget child;

  @override
  State<SmartDownloadsKeeper> createState() => _SmartDownloadsKeeperState();
}

class _SmartDownloadsKeeperState extends State<SmartDownloadsKeeper> with WidgetsBindingObserver {
  static const _every = Duration(minutes: 15);

  /// The start of the app has better things to load.
  static const _afterStart = Duration(seconds: 10);
  static const _afterReturn = Duration(seconds: 4);

  /// The server hears of it at about the same time.
  static const _afterEpisode = Duration(seconds: 8);
  static const _whilePlaying = Duration(minutes: 1);

  late final SmartDownloads _downloads = context.read<SmartDownloads>();
  late final OfflineModeProvider _network = context.read<OfflineModeProvider>();
  // Cancelled in dispose.
  // ignore: cancel_subscriptions
  StreamSubscription<WatchStateEvent>? _watched;
  Timer? _next;
  DateTime? _nextAt;
  late (bool, bool) _line = _lineNow;

  (bool, bool) get _lineNow => (_network.hasWifiOrEthernet, _network.isOffline);

  @override
  void initState() {
    super.initState();
    if (!isDeviceToTakeAlong) return;
    WidgetsBinding.instance.addObserver(this);
    _network.addListener(_networkChanged);
    _watched = WatchStateNotifier().stream.listen((event) {
      if (event.changeType != WatchStateChangeType.progressUpdate) _checkIn(_afterEpisode);
    });
    _checkIn(_afterStart);
  }

  @override
  void dispose() {
    _next?.cancel();
    if (_watched case final watched?) {
      unawaited(watched.cancel());
      WidgetsBinding.instance.removeObserver(this);
      _network.removeListener(_networkChanged);
    }
    super.dispose();
  }

  void _networkChanged() {
    final line = _lineNow;
    if (line == _line) return;
    _line = line;
    _checkIn(const Duration(seconds: 2));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkIn(_afterReturn);
  }

  /// Checks after [delay], or sooner if that was planned already.
  void _checkIn(Duration delay) {
    final at = DateTime.now().add(delay);
    if (_nextAt?.isBefore(at) ?? false) return;
    _next?.cancel();
    _nextAt = at;
    _next = Timer(delay, () => unawaited(_check()));
  }

  Future<void> _check() async {
    _nextAt = null;
    await _downloads.check();
    if (!mounted) return;
    _checkIn(VideoPlayerScreenState.activeGlobalKey == null ? _every : _whilePlaying);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
