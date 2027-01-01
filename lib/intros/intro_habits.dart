import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../profiles/viewer_history.dart';
import '../utils/app_logger.dart';
import 'opening_print.dart';

/// What one profile did with the intros of one series.
@immutable
class SeriesIntros {
  const SeriesIntros({this.skips = 0, this.seasons = const {}, this.heard = const [], this.at = 0});

  /// Intros skipped by hand in a row, up to the last one that came by.
  final int skips;

  /// The seasons an intro came by in, for when its sound is not to be had.
  final Set<int> seasons;

  /// The openings that came by, the last one at the end.
  final List<OpeningPrint> heard;

  /// When something last changed here, in milliseconds since 1970.
  final int at;

  /// How many skips in a row it takes.
  static const skipsToLearn = 2;

  /// A series with more openings than this plays its oldest ones again.
  static const _mostHeard = 12;

  bool get alwaysSkipped => skips >= skipsToLearn;

  /// Whether the profile had the chance to hear the opening before. Without
  /// its sound, or none to compare it with, a new season is a new opening.
  bool knows({OpeningPrint? print, int? season}) =>
      print != null && heard.isNotEmpty ? heard.any(print.sameAs) : seasons.contains(season ?? 0);

  SeriesIntros _with({int? skips, int? season, OpeningPrint? print, required int at}) => SeriesIntros(
    skips: skips ?? this.skips,
    seasons: season == null ? seasons : {...seasons, season},
    heard: print == null || heard.any(print.sameAs)
        ? heard
        : [...heard.skip(heard.length >= _mostHeard ? heard.length - _mostHeard + 1 : 0), print],
    at: at,
  );
}

/// Which series a profile always skips the intro of, and the openings it knows.
///
/// Kept on the device and in the account's own rows on the server
/// ([ViewerStore]), so what the phone learned holds on the TV.
class IntroHabits {
  IntroHabits({required this.profileId, required this._prefs, required this._store, DateTime Function()? clock})
    : _clock = clock ?? DateTime.now {
    _series = _decode(_prefs.getString(_prefsKey));
  }

  final String profileId;
  final SharedPreferencesWithCache _prefs;
  final ViewerStore? Function() _store;
  final DateTime Function() _clock;

  static const _prefsPrefix = 'intro_habits_';

  /// An opening is some 400 characters, and all of it is read at each start.
  static const _mostSeries = 120;
  static const _pushDelay = Duration(seconds: 3);
  static const _pullEvery = Duration(seconds: 45);

  String get _prefsKey => '$_prefsPrefix$profileId';

  /// The profile made at sign-in has another id on every device.
  static String rowIdFor(String profileId) => 'intros-${ViewerHistory.isViewer(profileId) ? profileId : 'main'}';

  late Map<String, SeriesIntros> _series;
  Timer? _pushTimer;
  Future<void>? _syncing;
  DateTime? _syncedAt;
  bool _dirty = false;

  SeriesIntros operator [](String seriesId) => _series[seriesId] ?? const SeriesIntros();

  /// The profile skipped an intro by hand.
  void skipped(String seriesId, {int? season, OpeningPrint? print}) {
    final before = this[seriesId];
    final skips = before.skips < 99 ? before.skips + 1 : 99;
    _keep(seriesId, before._with(skips: skips, season: season ?? 0, print: print, at: _now));
  }

  /// An intro played to its end. [byChoice] is false when the app let it play
  /// because it was new, which says nothing about the next one.
  void watched(String seriesId, {int? season, OpeningPrint? print, required bool byChoice}) {
    final before = this[seriesId];
    // Most people never skip anything: there is nothing to keep of them.
    if (before.skips == 0 && before.heard.isEmpty) return;
    _keep(seriesId, before._with(skips: byChoice ? 0 : null, season: season ?? 0, print: print, at: _now));
  }

  /// What the intro just skipped sounds like, which takes a while to find out.
  void heard(String seriesId, OpeningPrint print) {
    final before = this[seriesId];
    final after = before._with(print: print, at: _now);
    if (after.heard.length != before.heard.length || !identical(after.heard, before.heard)) _keep(seriesId, after);
  }

  int get _now => _clock().millisecondsSinceEpoch;

  void _keep(String seriesId, SeriesIntros intros) {
    _series[seriesId] = intros;
    _dirty = true;
    unawaited(_saveOnDevice());
    _pushTimer?.cancel();
    _pushTimer = Timer(_pushDelay, () => unawaited(sync(force: true)));
  }

  Future<void> _saveOnDevice() => _prefs.setString(_prefsKey, _encode(_series));

  /// Exchanges what was learned with the server, at most every [_pullEvery]
  /// unless something here waits to be sent. Being offline only postpones it.
  Future<void> sync({bool force = false}) {
    final syncedAt = _syncedAt;
    if (!force && !_dirty && syncedAt != null && _clock().difference(syncedAt) < _pullEvery) return Future.value();
    return _syncing ??= _sync().whenComplete(() => _syncing = null);
  }

  Future<void> _sync() async {
    final store = _store();
    if (store == null) return;
    _pushTimer?.cancel();
    try {
      final rowId = rowIdFor(profileId);
      final remote = _decode((await store.readViewerRow(rowId))['intros']);
      final before = _encode(_series);
      _series = _merge(_series, remote);
      _syncedAt = _clock();
      // Everything learned up to here is in what is written below.
      _dirty = false;
      final merged = _encode(_series);
      if (merged != before) await _saveOnDevice();
      if (merged != _encode(remote)) await store.writeViewerRow(rowId, {'intros': merged});
    } catch (error, stackTrace) {
      _dirty = true;
      appLogger.w('Intro habits not synced with the server', error: error, stackTrace: stackTrace);
    }
  }

  /// The device that saw a series last knows best; the oldest are forgotten.
  static Map<String, SeriesIntros> _merge(Map<String, SeriesIntros> a, Map<String, SeriesIntros> b) {
    final merged = {...a};
    for (final MapEntry(:key, :value) in b.entries) {
      if (value.at > (merged[key]?.at ?? -1)) merged[key] = value;
    }
    return Map.fromEntries(
      (merged.entries.toList()..sort((a, b) {
            final byDate = b.value.at.compareTo(a.value.at);
            return byDate != 0 ? byDate : a.key.compareTo(b.key);
          }))
          .take(_mostSeries),
    );
  }

  static String _encode(Map<String, SeriesIntros> series) => jsonEncode({
    for (final MapEntry(:key, value: SeriesIntros(:at, :skips, :seasons, :heard)) in series.entries)
      key: [at, skips, seasons.toList()..sort(), for (final print in heard) print.encode()],
  });

  static Map<String, SeriesIntros> _decode(String? encoded) {
    if (encoded == null || encoded.isEmpty) return {};
    try {
      final json = jsonDecode(encoded);
      if (json is! Map<String, dynamic>) return {};
      return {
        for (final MapEntry(:key, :value) in json.entries)
          if (value case [final int at, final int skips, final List seasons, ...final heard])
            key: SeriesIntros(
              at: at,
              skips: skips,
              seasons: {...seasons.whereType<int>()},
              heard: [for (final print in heard.whereType<String>()) ?OpeningPrint.decode(print)],
            ),
      };
    } on FormatException catch (error) {
      appLogger.w('Intro habits could not be read', error: error);
      return {};
    }
  }

  static Future<void> forget(SharedPreferencesWithCache prefs, String profileId) =>
      prefs.remove('$_prefsPrefix$profileId');

  /// Drops everything learned on this device, as on signing out.
  static Future<void> forgetAll(SharedPreferencesWithCache prefs) async {
    for (final key in prefs.keys.where((key) => key.startsWith(_prefsPrefix)).toList()) {
      await prefs.remove(key);
    }
  }

  void dispose() {
    _pushTimer?.cancel();
    // What was learned just before leaving the profile still reaches the server.
    if (_dirty) unawaited(_sync());
  }
}
