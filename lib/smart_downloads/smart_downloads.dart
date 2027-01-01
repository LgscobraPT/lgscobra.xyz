import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../media/episodes_ahead.dart';
import '../media/media_item.dart';
import '../mixins/disposable_change_notifier_mixin.dart';
import '../models/download_models.dart';
import '../services/download_manager_service.dart' show AutomaticDownloads;
import '../utils/app_logger.dart';
import '../utils/global_key_utils.dart';
import 'smart_plan.dart';

/// The downloads on this device, as far as [SmartDownloads] may touch them.
abstract interface class EpisodeShelf {
  /// Waits until [downloads] is complete. False when it will not be for now,
  /// and then nothing may be concluded from it.
  Future<bool> whenLoaded();
  bool get isLoaded;

  Map<String, DownloadProgress> get downloads;

  /// Series that have a download rule of their own.
  bool hasRule(MediaItem episode);

  /// A full device stopped all downloads.
  bool get stoppedForSpace;

  /// Keys someone asked for although they were here already.
  Stream<String> get askedFor;

  /// Keys whose download went away, whoever did it.
  Stream<String> get removed;

  Future<bool> fetch(MediaItem episode);
  Future<void> remove(String key);
  Future<void> pause(String key);
  Future<void> resume(String key);
  Future<void> retry(String key);

  /// Forgets what it got of it and how it was told to wait.
  Future<void> startOver(String key);

  /// What is left on the device, where that can be known.
  Future<int?> freeBytes();

  /// Whether the next episodes may come over mobile data was changed.
  Future<void> lineRulesChanged();
}

enum SmartLine { wifi, mobile, none }

/// Why episodes that are missing do not come now.
enum SmartHold { nothing, wifi, server, limit, device }

/// A series with episodes ready or on their way.
@immutable
class SmartSeries {
  const SmartSeries({required this.id, required this.title});

  final String id;
  final String title;
}

/// Keeps the next episodes of everything one profile watches on this device
/// and takes those away again that were watched.
///
/// It only ever deletes what it fetched itself. An episode someone downloaded
/// by hand, or asked for after it was here, is theirs.
class SmartDownloads extends ChangeNotifier with DisposableChangeNotifierMixin {
  SmartDownloads({
    required this.profileId,
    required this._prefs,
    required this._shelf,
    required this._source,
    required this._line,
    required this._isWatching,
    this._now = DateTime.now,
  }) {
    _read(_prefs.getString(_keyOf(profileId)));
    _subscriptions = [_shelf.askedFor.listen(_askedFor), _shelf.removed.listen(_removedBySomeone)];
  }

  final String profileId;
  final SharedPreferencesWithCache _prefs;
  final EpisodeShelf _shelf;
  final EpisodesAheadSource? Function() _source;
  final SmartLine Function() _line;

  /// While something plays the line and the storage belong to it.
  final bool Function() _isWatching;
  final DateTime Function() _now;
  late final List<StreamSubscription<String>> _subscriptions;

  static const perSeriesChoices = [1, 3, 5, 10];

  /// In GB, null for no limit.
  static const limitChoices = <int?>[5, 10, 20, 50, null];
  static const gigabyte = 1024 * 1024 * 1024;

  static const _prefsPrefix = 'smart_downloads_';
  static const _mostSeries = 8;
  static const _mostThrownOut = 200;

  /// A series nobody went on with for this long is not being watched.
  static const _watchedWithin = Duration(days: 60);
  static const _tryAgainAfter = Duration(hours: 3);

  static String _keyOf(String profileId) => '$_prefsPrefix$profileId';

  bool _isOn = false;
  int _perSeries = 3;
  int? _limit = 10;
  bool _mobileData = false;
  Map<String, String> _leftOut = {};
  List<String> _thrownOut = [];
  Map<String, HeldEpisode> _held = {};
  List<SmartSeries> _series = const [];
  SmartHold _hold = SmartHold.nothing;
  bool _checked = false;

  bool get isOn => _isOn;
  int get perSeries => _perSeries;
  int? get limitInGigabytes => _limit;
  bool get mobileData => _mobileData;

  /// What is on the device or on its way, by key.
  Map<String, HeldEpisode> get held => Map.unmodifiable(_held);

  /// The series being watched, latest first, without those left out.
  List<SmartSeries> get series => [
    for (final one in _series)
      if (!_leftOut.containsKey(one.id)) one,
  ];

  /// Series nobody wants here, by name.
  Map<String, String> get leftOut => Map.unmodifiable(_leftOut);

  SmartHold get hold => _hold;

  /// Whether it knows since the start of the app where the profile stands.
  bool get checked => _checked;

  bool get isBusy => _running != null;

  void _read(String? text) {
    if (text == null) return;
    try {
      final json = jsonDecode(text) as Map<String, dynamic>;
      _isOn = json['on'] == true;
      _perSeries = json['per'] as int? ?? _perSeries;
      _limit = json.containsKey('limit') ? json['limit'] as int? : _limit;
      _mobileData = json['mobile'] == true;
      _leftOut = (json['left'] as Map? ?? const {}).cast<String, String>();
      _thrownOut = (json['out'] as List? ?? const []).cast<String>();
      _held = {
        for (final MapEntry(:key, :value) in (json['held'] as Map<String, dynamic>? ?? const {}).entries)
          key: ?HeldEpisode.fromJson(value),
      };
      _series = [
        for (final one in (json['series'] as List? ?? const []).cast<Map<String, dynamic>>())
          SmartSeries(id: one['id'] as String, title: one['t'] as String),
      ];
    } catch (error, stackTrace) {
      appLogger.w('Smart downloads could not be read', error: error, stackTrace: stackTrace);
    }
  }

  Future<void> _save() => _prefs.setString(
    _keyOf(profileId),
    jsonEncode({
      'on': _isOn,
      'per': _perSeries,
      'limit': _limit,
      'mobile': _mobileData,
      'left': _leftOut,
      'out': _thrownOut,
      'held': _held,
      'series': [
        for (final one in _series) {'id': one.id, 't': one.title},
      ],
    }),
  );

  Future<void> _change(void Function() change, {bool line = false}) async {
    change();
    safeNotifyListeners();
    await _save();
    if (line) await _shelf.lineRulesChanged();
    await check();
  }

  Future<void> turnOn() => _change(() => _isOn = true, line: true);

  /// What is there stays there, until [clear].
  Future<void> turnOff() async {
    _isOn = false;
    safeNotifyListeners();
    await _save();
    await _running;
    for (final key in _unfinished) {
      await _take(key);
    }
    await _save();
    await _shelf.lineRulesChanged();
    safeNotifyListeners();
  }

  Future<void> setPerSeries(int count) => _change(() => _perSeries = count);

  Future<void> setLimit(int? gigabytes) => _change(() => _limit = gigabytes);

  Future<void> setMobileData(bool allowed) => _change(() => _mobileData = allowed, line: true);

  /// Its episodes go at once, they come back with [takeIn].
  Future<void> leaveOut(SmartSeries one) => _change(() => _leftOut = {..._leftOut, one.id: one.title});

  Future<void> takeIn(String seriesId) => _change(() => _leftOut = {..._leftOut}..remove(seriesId));

  /// The episode stays until someone deletes it.
  Future<void> keep(String key) async {
    _letGo(key);
    await _save();
    await check();
  }

  /// Takes everything off the device that it put there.
  Future<void> clear() async {
    await _running;
    for (final key in _held.keys.toList()) {
      await _take(key);
    }
    await _save();
    safeNotifyListeners();
  }

  void _letGo(String key) {
    if (_held.remove(key) == null) return;
    safeNotifyListeners();
    unawaited(_save());
  }

  void _askedFor(String key) {
    final isParked = _held[key]?.parked ?? false;
    _letGo(key);
    // Whoever asks for it now does not want to wait for Wi-Fi.
    if (isParked) unawaited(_shelf.startOver(key));
  }

  final _taking = <String>{};

  void _removedBySomeone(String key) {
    if (_taking.contains(key) || _held.remove(key) == null) return;
    // It would be back in a minute.
    _thrownOut = [..._thrownOut.skip(math.max(0, _thrownOut.length + 1 - _mostThrownOut)), key];
    safeNotifyListeners();
    unawaited(_save());
  }

  Future<void> _take(String key) async {
    _taking.add(key);
    try {
      await _shelf.remove(key);
      _held.remove(key);
    } catch (error, stackTrace) {
      appLogger.w('Episode could not be taken off the device', error: error, stackTrace: stackTrace);
    } finally {
      _taking.remove(key);
    }
  }

  List<String> get _unfinished => [
    for (final key in _held.keys)
      if (_shelf.downloads[key]?.status case final status? when status != DownloadStatus.completed) key,
  ];

  Future<void>? _running;
  bool _again = false;

  /// Looks where the profile stands and brings the device in line with it.
  Future<void> check() {
    if (_running case final running?) {
      _again = true;
      return running;
    }
    return _running = _checkUntilDone().whenComplete(() {
      _running = null;
      safeNotifyListeners();
    });
  }

  Future<void> _checkUntilDone() async {
    do {
      _again = false;
      try {
        await _check();
      } catch (error, stackTrace) {
        _hold = SmartHold.server;
        appLogger.w('Next episodes could not be looked for', error: error, stackTrace: stackTrace);
      }
    } while (_again && _isOn && !isDisposed);
  }

  Future<void> _check() async {
    if (!_isOn || isDisposed || !await _shelf.whenLoaded()) return;
    final line = _line();
    final mayFetch = line == SmartLine.wifi || (line == SmartLine.mobile && _mobileData);
    if (line == SmartLine.mobile && !mayFetch) await _park();
    if (_isWatching()) return;

    final source = _source();
    if (source == null || line == SmartLine.none) {
      _hold = SmartHold.server;
      return;
    }
    safeNotifyListeners();
    final now = _now();
    final ahead = await source.fetchEpisodesAhead(
      perSeries: _perSeries,
      mostSeries: _mostSeries + _leftOut.length,
      since: now.subtract(_watchedWithin),
    );
    final here = {
      for (final MapEntry(:key, :value) in _held.entries)
        if (_shelf.downloads.containsKey(key)) key: value,
    };
    final finished = await _finishedOf(here.keys, source);
    final free = await _freeBytes(here);
    if (!_isOn || isDisposed || !_shelf.isLoaded || _isWatching()) return;

    final series = [
      for (final one in ahead)
        if (one.episodes.firstOrNull case final episode? when !_shelf.hasRule(episode)) one,
    ];
    final plan = SmartPlan.of(
      series: series,
      held: {
        for (final MapEntry(:key, :value) in here.entries)
          if (_held.containsKey(key)) key: value,
      },
      taken: {
        ..._thrownOut,
        for (final key in _shelf.downloads.keys)
          if (!_held.containsKey(key)) key,
      },
      finished: finished,
      leftOut: _leftOut.keys.toSet(),
      now: now,
      limit: switch (_limit) {
        final gigabytes? => gigabytes * gigabyte,
        null => null,
      },
      free: free,
    );
    _series = [for (final one in series) SmartSeries(id: one.id, title: one.title)];
    _checked = true;
    _held.updateAll((key, episode) => plan.next.contains(key) ? episode.copyWith(wantedAt: now) : episode);
    _held.removeWhere((key, episode) => !here.containsKey(key) && now.difference(episode.wantedAt) > _tryAgainAfter);

    for (final key in plan.remove) {
      if (_isWatching() || !_shelf.isLoaded) return;
      await _take(key);
    }
    _hold = switch (plan) {
      _ when !mayFetch && (plan.fetch.isNotEmpty || _unfinished.isNotEmpty) => SmartHold.wifi,
      SmartPlan(deviceFull: true) => SmartHold.device,
      _ when _shelf.stoppedForSpace => SmartHold.device,
      SmartPlan(limitReached: true) => SmartHold.limit,
      _ => SmartHold.nothing,
    };
    if (mayFetch && !_shelf.stoppedForSpace) {
      await _goOn(now);
      await _fetch(plan.fetch, now);
    }
    await _save();
  }

  Future<Set<String>> _finishedOf(Iterable<String> keys, EpisodesAheadSource source) async {
    final ids = {
      for (final key in keys)
        if (parseGlobalKey(key) case final parsed?) parsed.ratingKey: key,
    };
    if (ids.isEmpty) return {};
    return {for (final id in await source.fetchFinished(ids.keys.toList())) ?ids[id]};
  }

  /// Without the room that episodes on their way still need.
  Future<int?> _freeBytes(Map<String, HeldEpisode> here) async {
    final free = await _shelf.freeBytes();
    if (free == null) return null;
    return _unfinished.fold<int>(free, (left, key) {
      final missing = (here[key]?.bytes ?? 0) - (_shelf.downloads[key]?.downloadedBytes ?? 0);
      return left - (missing > 0 ? missing : 0);
    });
  }

  /// One download runs at a time. An episode that waits for Wi-Fi would hold
  /// up those someone wants now.
  Future<void> _park() async {
    for (final key in _unfinished) {
      final status = _shelf.downloads[key]?.status;
      if (status != DownloadStatus.downloading && status != DownloadStatus.queued) continue;
      await _shelf.pause(key);
      if (_held[key] case final episode?) _held[key] = episode.copyWith(parked: true);
    }
    await _save();
    safeNotifyListeners();
  }

  /// Goes on with what stopped, unless someone paused it.
  Future<void> _goOn(DateTime now) async {
    for (final key in _unfinished) {
      final episode = _held[key];
      if (episode == null) continue;
      switch (_shelf.downloads[key]?.status) {
        case DownloadStatus.paused when episode.parked:
          await _shelf.resume(key);
          _held[key] = episode.copyWith(parked: false);
        case DownloadStatus.failed || DownloadStatus.cancelled || DownloadStatus.partial
            when episode.triedAt == null || now.difference(episode.triedAt!) > _tryAgainAfter:
          _held[key] = episode.copyWith(triedAt: now);
          await _shelf.retry(key);
        default:
      }
    }
  }

  Future<void> _fetch(List<MediaItem> episodes, DateTime now) async {
    for (final episode in episodes) {
      final key = episode.globalKey;
      if (!_isOn || isDisposed || _isWatching() || !_shelf.isLoaded || _shelf.stoppedForSpace) return;
      if (_shelf.downloads.containsKey(key) || _leftOut.containsKey(episode.grandparentId)) continue;
      // Written down first: an episode that arrived without that would pass
      // for one downloaded by hand.
      _held[key] = HeldEpisode(seriesId: episode.grandparentId ?? '', bytes: episode.bytesToTakeAlong, wantedAt: now);
      await _save();
      var queued = false;
      try {
        queued = await _shelf.fetch(episode);
      } catch (error, stackTrace) {
        appLogger.w('Next episode could not be fetched', error: error, stackTrace: stackTrace);
      }
      if (!queued && !_shelf.downloads.containsKey(key)) _held.remove(key);
      safeNotifyListeners();
    }
  }

  @override
  void dispose() {
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    super.dispose();
  }

  static Future<void> forget(SharedPreferencesWithCache prefs, String profileId) => prefs.remove(_keyOf(profileId));

  static Future<void> forgetAll(SharedPreferencesWithCache prefs) async {
    for (final key in prefs.keys.where((key) => key.startsWith(_prefsPrefix)).toList()) {
      await prefs.remove(key);
    }
  }
}

/// What the downloader has to know of them. It works for every profile, and
/// before one is open.
class SmartDownloadsOfAll implements AutomaticDownloads {
  const SmartDownloadsOfAll(this._prefs);

  final SharedPreferencesWithCache? Function() _prefs;

  Iterable<Map<String, dynamic>> get _profiles sync* {
    final prefs = _prefs();
    if (prefs == null) return;
    for (final key in prefs.keys.where((key) => key.startsWith(SmartDownloads._prefsPrefix))) {
      try {
        yield jsonDecode(prefs.getString(key)!) as Map<String, dynamic>;
      } catch (error) {
        appLogger.w('Smart downloads could not be read', error: error);
      }
    }
  }

  @override
  bool contains(String globalKey) =>
      _profiles.any((profile) => (profile['held'] as Map?)?.containsKey(globalKey) ?? false);

  @override
  bool get waitForWifi => _profiles.any((profile) => profile['on'] == true && profile['mobile'] != true);
}
