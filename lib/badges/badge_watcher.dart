import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../profiles/viewer_history.dart';
import '../providers/multi_server_provider.dart';
import '../screens/video_player_screen.dart';
import '../services/jellyfin_client.dart';
import '../services/settings_service.dart';
import '../utils/app_logger.dart';
import '../utils/watch_state_notifier.dart';
import '../watch_together/providers/watch_together_provider.dart';
import '../watchlist/request_desk.dart';
import 'badge_case.dart';
import 'badge_finder.dart';
import 'badge_kind.dart';

/// Notices what earns a badge while the app is open.
///
/// Most of it is in the history, which is gone through some time after the
/// start and again after something was watched. What happens in Watch Together
/// and on the Requests page is counted as it happens.
class BadgeWatcher extends StatefulWidget {
  const BadgeWatcher({super.key, required this.child});

  final Widget child;

  @override
  State<BadgeWatcher> createState() => _BadgeWatcherState();
}

class _BadgeWatcherState extends State<BadgeWatcher> {
  /// The start of the app has better things to load.
  static const _afterStart = Duration(seconds: 20);

  /// The server hears of the end of a film a little later than the app does.
  static const _afterWatching = Duration(seconds: 15);
  static const _whilePlaying = Duration(seconds: 30);

  /// Watched elsewhere: found out about once in a while.
  static const _every = Duration(hours: 12);

  /// The server was away, or in the middle of something.
  static const _afterFailure = Duration(minutes: 10);

  /// Being in a room for a moment is not watching together.
  static const _together = Duration(minutes: 10);

  static const _company = 2;
  static const _crowd = 5;

  /// Two people have to have had a say, or it was no vote.
  static const _leastVoters = 2;

  static const _fromHistory = {
    BadgeKind.seasonInADay,
    BadgeKind.tripleBill,
    BadgeKind.nightOwl,
    BadgeKind.earlyBird,
    BadgeKind.lightsOn,
    BadgeKind.ironBladder,
    BadgeKind.olderThanTv,
    BadgeKind.eatsAnything,
    BadgeKind.popcornForDinner,
    BadgeKind.nowWhat,
    BadgeKind.finishItTomorrow,
    BadgeKind.theUsual,
    BadgeKind.hidingFromTheFamily,
  };

  late final BadgeCase _badges = context.read<BadgeCase>();
  late final WatchTogetherProvider _room = context.read<WatchTogetherProvider>();
  late final RequestDesk _desk = context.read<RequestDesk>();
  late final MultiServerProvider _servers = context.read<MultiServerProvider>();
  final Set<String> _ruledOut = {};

  // Cancelled in dispose.
  // ignore: cancel_subscriptions
  StreamSubscription<WatchStateEvent>? _watched;
  Timer? _next;
  DateTime? _nextAt;
  bool _checking = false;
  bool _somethingNew = false;
  int _asked = 0;

  /// Run while the room watches something with enough people in it.
  final Map<BadgeKind, Timer> _sitting = {};

  @override
  void initState() {
    super.initState();
    if (SettingsService.instanceOrNull == null) return;
    _asked = _desk.asked;
    _desk.addListener(_deskChanged);
    _room.addListener(_roomChanged);
    _watched = WatchStateNotifier().stream.listen((event) {
      if (event.changeType == WatchStateChangeType.removedFromContinueWatching) return;
      _somethingNew = true;
      _checkIn(_afterWatching);
    });
    _checkIn(_afterStart);
  }

  @override
  void dispose() {
    _next?.cancel();
    for (final timer in _sitting.values) {
      timer.cancel();
    }
    if (_watched case final watched?) {
      unawaited(watched.cancel());
      _desk.removeListener(_deskChanged);
      _room.removeListener(_roomChanged);
    }
    super.dispose();
  }

  void _deskChanged() {
    final asked = _desk.asked;
    if (asked > _asked) _badges.count(BadgeKind.makeAWish, by: asked - _asked);
    _asked = asked;
  }

  void _roomChanged() {
    final people = _room.hasMedia ? _room.participantCount : 0;
    _sit(BadgeKind.inGoodCompany, people >= _company);
    _sit(BadgeKind.likeSardines, people >= _crowd);

    final vote = _room.movieNight;
    if (_badges.has(BadgeKind.toldYouSo) || !vote.isDecided || vote.voted.length < _leastVoters) return;
    final winner = vote.winner;
    // Whose idea it was: someone who suggests what is there only votes for it.
    if (winner != null && vote.suggested(winner)) _badges.award(BadgeKind.toldYouSo, title: winner.item?.title);
  }

  void _sit(BadgeKind kind, bool enough) {
    if (!enough || _badges.has(kind)) {
      _sitting.remove(kind)?.cancel();
      return;
    }
    _sitting[kind] ??= Timer(_together, () {
      _sitting.remove(kind);
      _badges.award(kind, title: _room.media?.title);
    });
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
    if (!mounted || _checking) return;
    // A film is not the moment.
    if (VideoPlayerScreenState.activeGlobalKey != null) return _checkIn(_whilePlaying);
    final client = _servers.serverManager.visibleOnlineClients.values.whereType<JellyfinClient>().firstOrNull;
    if (client == null) return _checkIn(const Duration(minutes: 2));
    _checking = true;
    var next = _afterFailure;
    try {
      _badges.countEarlierAnswers(SettingsService.instance.read(SettingsService.answeredTitles).length);
      // What was earned on another device is no news here.
      if (!await _badges.sync() || !mounted) return;
      final checkedAt = _badges.checkedAt;
      if (!_somethingNew && checkedAt != null && DateTime.now().difference(checkedAt) < _every) {
        next = _every;
        return;
      }
      _somethingNew = false;
      await _goThroughHistory(client);
      await _countRequests();
      if (mounted) _badges.checked();
      next = _every;
    } catch (error, stackTrace) {
      _somethingNew = true;
      appLogger.w('Badges could not be looked for', error: error, stackTrace: stackTrace);
    } finally {
      _checking = false;
      if (mounted) _checkIn(next);
    }
  }

  Future<void> _goThroughHistory(JellyfinClient client) async {
    final wanted = _fromHistory.where((kind) => !_badges.has(kind)).toSet();
    if (wanted.isEmpty) return;
    final finder = BadgeFinder(
      await client.fetchWatchDiary(),
      progressOf: client.fetchSeriesProgress,
      ruledOut: _ruledOut,
    );
    final found = await finder.find(wanted);
    if (!mounted) return;
    _badges.awardAll(found);
    finder.counts.forEach(_badges.reached);
  }

  /// Those from before there were badges. Jellyseerr knows the account, not who
  /// of its profiles it was, so they go to the one made at sign-in.
  Future<void> _countRequests() async {
    const kind = BadgeKind.makeAWish;
    if (_badges.has(kind) || !_desk.isConnected || ViewerHistory.isViewer(_badges.profileId)) return;
    try {
      final requests = (await _desk.ownRequests()).items.length;
      if (mounted && requests > _badges.countOf(kind)) _badges.reached(kind, requests);
    } catch (error) {
      appLogger.d('Badges: no requests to count', error: error);
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
