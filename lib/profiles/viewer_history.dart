import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/app_logger.dart';

/// Small key/value rows the signed-in account keeps on its own server, so a
/// viewer finds the same profiles and history on every device.
abstract interface class ViewerStore {
  Future<Map<String, String>> readViewerRow(String rowId);
  Future<void> writeViewerRow(String rowId, Map<String, String> values);
}

/// Where one title stands for one viewer.
@immutable
class WatchEntry {
  const WatchEntry({
    required this.positionMs,
    required this.played,
    required this.at,
    this.seriesId,
    this.seasonId,
    int? plays,
  }) : plays = plays ?? (played ? 1 : 0);

  final int positionMs;
  final bool played;

  /// Epoch milliseconds of the last change; the newer entry wins a merge.
  final int at;
  final String? seriesId;
  final String? seasonId;

  /// How often it was watched to the end.
  final int plays;

  List<Object?> toJson() => [positionMs, played ? 1 : 0, at, seriesId, seasonId, if (plays > 1) plays];

  static WatchEntry? fromJson(Object? json) {
    if (json is! List || json.length < 3) return null;
    final [position, played, at, ...] = json;
    if (position is! num || at is! num) return null;
    return WatchEntry(
      positionMs: position.toInt(),
      played: played == 1 || played == true,
      at: at.toInt(),
      seriesId: json.length > 3 ? json[3] as String? : null,
      seasonId: json.length > 4 ? json[4] as String? : null,
      plays: json.length > 5 ? (json[5] as num?)?.toInt() : null,
    );
  }
}

/// Watch history of a viewer profile.
///
/// The server keeps one history per account. The profile made at sign-in uses
/// it directly; every further profile on the account ([isViewer]) keeps its
/// own here, laid over the server's answers as they are read
/// ([overlay]) and never written into the account's own state.
class ViewerHistory {
  ViewerHistory._(this.profileId, this._entries);

  static const _idPrefix = 'viewer-';
  static const _prefsPrefix = 'viewer_history_';
  static const _maxEntries = 4000;

  /// Playback reports every few seconds; the server hears of it less often.
  static const _pushWhilePlaying = Duration(seconds: 60);
  static const _pushAfterMark = Duration(seconds: 3);
  static const _pullEvery = Duration(seconds: 45);

  /// Resume rules, as on the server: below the first the title counts as not
  /// started, above the second as finished.
  static const _startedFraction = 0.05;
  static const _finishedFraction = 0.90;

  /// History of the active profile, or null while it is the account's own.
  static ViewerHistory? get active => _active;
  static ViewerHistory? _active;
  static SharedPreferencesWithCache? _prefs;

  static String newProfileId(String uuid) => '$_idPrefix$uuid';
  static bool isViewer(String? profileId) => profileId != null && profileId.startsWith(_idPrefix);
  static String rowIdFor(String profileId) => 'history-$profileId';

  static void attach(SharedPreferencesWithCache prefs) => _prefs = prefs;

  /// Follows the active profile. Synchronous, so nothing is read from the
  /// server under the wrong history.
  static void select(String? profileId) {
    if (_active?.profileId == profileId) return;
    final leaving = _active;
    if (leaving != null) unawaited(leaving.flush());
    _active = isViewer(profileId)
        ? ViewerHistory._(profileId!, _decode(_prefs?.getString('$_prefsPrefix$profileId')))
        : null;
  }

  /// Drops every history kept on this device, as on signing out.
  static Future<void> forgetAll() async {
    _active?._pushTimer?.cancel();
    _active = null;
    final prefs = _prefs;
    if (prefs == null) return;
    for (final key in prefs.keys.where((key) => key.startsWith(_prefsPrefix)).toList()) {
      await prefs.remove(key);
    }
  }

  static Future<void> forget(String profileId) async {
    if (_active?.profileId == profileId) _active = null;
    await _prefs?.remove('$_prefsPrefix$profileId');
  }

  @visibleForTesting
  static void debugReset() {
    _active?._pushTimer?.cancel();
    _active = null;
    _prefs = null;
  }

  final String profileId;
  final Map<String, WatchEntry> _entries;
  ViewerStore? _store;
  Timer? _pushTimer;
  bool _dirty = false;
  DateTime? _pulledAt;
  Future<void>? _pulling;

  /// Series and season of episodes seen in server answers: a playback report
  /// names the episode alone.
  final LinkedHashMap<String, ({String? seriesId, String? seasonId})> _lineage = LinkedHashMap();

  WatchEntry? operator [](String itemId) => _entries[itemId];

  /// Every title with a place in the history, by item id.
  late final Map<String, WatchEntry> entries = UnmodifiableMapView(_entries);

  /// Titles stopped part-way, latest first.
  List<String> get resumable => _latestFirst((entry) => entry.positionMs > 0).map((e) => e.key).toList();

  Iterable<MapEntry<String, WatchEntry>> _latestFirst(bool Function(WatchEntry entry) test) =>
      _entries.entries.where((e) => test(e.value)).toList()..sort((a, b) => b.value.at.compareTo(a.value.at));

  /// Each series the viewer finished an episode of, latest first, with that
  /// episode. A series they are in the middle of an episode of is left out:
  /// it is already among [resumable].
  List<({String seriesId, String episodeId, int at})> get startedSeries {
    final latest = <String, MapEntry<String, WatchEntry>>{};
    for (final entry in _latestFirst((entry) => entry.seriesId != null && (entry.played || entry.positionMs > 0))) {
      latest.putIfAbsent(entry.value.seriesId!, () => entry);
    }
    return [
      for (final MapEntry(key: seriesId, value: entry) in latest.entries)
        if (entry.value.positionMs == 0) (seriesId: seriesId, episodeId: entry.key, at: entry.value.at),
    ];
  }

  String? resumableIn(String seriesId) =>
      _latestFirst((entry) => entry.seriesId == seriesId && entry.positionMs > 0).firstOrNull?.key;

  void report(String itemId, {required Duration position, Duration? duration}) {
    final previous = _entries[itemId];
    final total = duration?.inMilliseconds ?? 0;
    final fraction = total > 0 ? position.inMilliseconds / total : null;
    final finished = fraction != null && fraction >= _finishedFraction;
    final started = fraction == null ? position > const Duration(minutes: 1) : fraction >= _startedFraction;
    // Opened by mistake, most likely: nothing about it has changed.
    if (!finished && !started && (previous?.positionMs ?? 0) == 0) return;
    _put(
      itemId,
      positionMs: finished || !started ? 0 : position.inMilliseconds,
      played: finished || (previous?.played ?? false),
      // Reports go on through the credits; only the first past the line counts.
      finishedAgain: finished && (previous?.played ?? false) && previous!.positionMs > 0,
      pushIn: _pushWhilePlaying,
    );
  }

  void mark(String itemId, {required bool played, String? seriesId, String? seasonId}) {
    if (seriesId != null || seasonId != null) _remember(itemId, seriesId, seasonId);
    _put(itemId, positionMs: 0, played: played, pushIn: _pushAfterMark);
  }

  /// The viewer goes back to [position], however far it was played.
  void putBack(String itemId, {required Duration position, required bool played, String? seriesId, String? seasonId}) {
    if (seriesId != null || seasonId != null) _remember(itemId, seriesId, seasonId);
    _put(itemId, positionMs: position.inMilliseconds, played: played, pushIn: _pushAfterMark);
  }

  void _put(
    String itemId, {
    required int positionMs,
    required bool played,
    required Duration pushIn,
    bool finishedAgain = false,
  }) {
    final previous = _entries[itemId];
    final lineage = _lineage[itemId];
    _entries[itemId] = WatchEntry(
      positionMs: positionMs,
      played: played,
      at: DateTime.now().millisecondsSinceEpoch,
      seriesId: lineage?.seriesId ?? previous?.seriesId,
      seasonId: lineage?.seasonId ?? previous?.seasonId,
      plays: played ? math.max(previous?.plays ?? 0, 1) + (finishedAgain ? 1 : 0) : 0,
    );
    unawaited(_saveOnDevice());
    _pushSoon(pushIn);
  }

  void _pushSoon(Duration delay) {
    _dirty = true;
    _pushTimer ??= Timer(delay, () => unawaited(flush()));
  }

  Future<void> _saveOnDevice() async => _prefs?.setString('$_prefsPrefix$profileId', _encode());

  void _remember(String itemId, String? seriesId, String? seasonId) {
    _lineage.remove(itemId);
    _lineage[itemId] = (seriesId: seriesId, seasonId: seasonId);
    if (_lineage.length > 4000) _lineage.remove(_lineage.keys.first);
  }

  /// [item] as this viewer should see it: the account's watch state replaced
  /// by their own. Favourites stay the account's.
  static Map<String, dynamic> overlay(Map<String, dynamic> item) {
    final own = _active;
    final id = item['Id'];
    if (own == null || id is! String) return item;
    return own._overlay(item, id);
  }

  /// Key a synthesized row carries its series' last play date under.
  static const lastPlayedKey = 'ViewerLastPlayedDate';

  Map<String, dynamic> _overlay(Map<String, dynamic> item, String id) {
    final account = item['UserData'];
    final favorite = account is Map<String, dynamic> ? account['IsFavorite'] : null;
    final type = item['Type'];
    final Map<String, dynamic> own;
    if (type == 'Series' || type == 'Season') {
      final isSeries = type == 'Series';
      final leaves = _entries.values.where((e) => e.played && (isSeries ? e.seriesId : e.seasonId) == id);
      final total = item['RecursiveItemCount'] ?? item['ChildCount'];
      final unplayed = total is num ? (total.toInt() - leaves.length).clamp(0, total.toInt()) : null;
      own = {'Played': unplayed == 0 && leaves.isNotEmpty, 'UnplayedItemCount': ?unplayed, 'PlaybackPositionTicks': 0};
    } else {
      if (type == 'Episode') _remember(id, item['SeriesId'] as String?, item['SeasonId'] as String?);
      final entry = _entries[id];
      own = {
        'Played': entry?.played ?? false,
        'PlayCount': (entry?.played ?? false) ? 1 : 0,
        'PlaybackPositionTicks': (entry?.positionMs ?? 0) * 10000,
        'LastPlayedDate': ?(entry == null ? item[lastPlayedKey] : isoDate(entry.at)),
      };
    }
    return {
      ...item,
      'UserData': {...own, 'IsFavorite': ?favorite},
    };
  }

  static String isoDate(int epochMs) => DateTime.fromMillisecondsSinceEpoch(epochMs, isUtc: true).toIso8601String();

  /// Brings in what other devices recorded, at most every [_pullEvery].
  Future<void> pull(ViewerStore store, {bool force = false}) {
    _store = store;
    final pulledAt = _pulledAt;
    if (!force && pulledAt != null && DateTime.now().difference(pulledAt) < _pullEvery) return Future.value();
    return _pulling ??= _pull(store).whenComplete(() => _pulling = null);
  }

  Future<void> _pull(ViewerStore store) async {
    try {
      final remote = _decode((await store.readViewerRow(rowIdFor(profileId)))['history']);
      _merge(remote);
      _pulledAt = DateTime.now();
      // Watched while the server was out of reach.
      if (_entries.entries.any((e) => e.value.at > (remote[e.key]?.at ?? 0))) _pushSoon(_pushAfterMark);
    } catch (error, stackTrace) {
      appLogger.w('Viewer history could not be read', error: error, stackTrace: stackTrace);
    }
  }

  void _merge(Map<String, WatchEntry> other) {
    for (final MapEntry(:key, :value) in other.entries) {
      final mine = _entries[key];
      if (mine == null || value.at > mine.at) _entries[key] = value;
    }
  }

  /// Saves on the device, then on the server after merging what is there.
  Future<void> flush() async {
    _pushTimer?.cancel();
    _pushTimer = null;
    if (!_dirty) return;
    _dirty = false;
    _prune();
    await _saveOnDevice();
    final store = _store;
    if (store == null) return;
    try {
      final rowId = rowIdFor(profileId);
      _merge(_decode((await store.readViewerRow(rowId))['history']));
      await store.writeViewerRow(rowId, {'history': _encode()});
    } catch (error, stackTrace) {
      _dirty = true;
      appLogger.w('Viewer history could not be saved on the server', error: error, stackTrace: stackTrace);
    }
  }

  void _prune() {
    if (_entries.length <= _maxEntries) return;
    for (final entry in _latestFirst((_) => true).skip(_maxEntries).toList()) {
      _entries.remove(entry.key);
    }
  }

  String _encode() => jsonEncode({for (final e in _entries.entries) e.key: e.value.toJson()});

  static Map<String, WatchEntry> _decode(String? encoded) {
    if (encoded == null || encoded.isEmpty) return {};
    try {
      final json = jsonDecode(encoded);
      if (json is! Map<String, dynamic>) return {};
      return {for (final MapEntry(:key, :value) in json.entries) key: ?WatchEntry.fromJson(value)};
    } on FormatException {
      return {};
    }
  }
}
