import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../media/viewing_pace.dart';
import '../mixins/disposable_change_notifier_mixin.dart';
import '../utils/app_logger.dart';
import 'viewer_history.dart';

/// The pace one profile chose for a series, or that they took it back.
typedef _Choice = ({ViewingPace? pace, int at});

/// How fast a profile wants to get through its series, for those they chose a
/// pace for.
///
/// Kept on the device and in the account's own rows on the server
/// ([ViewerStore]), so it follows the person to every device.
class SeriesPaces extends ChangeNotifier with DisposableChangeNotifierMixin {
  SeriesPaces({required this.profileId, required this._prefs, required this._store}) {
    _choices = _decode(_prefs.getString(_prefsKey));
  }

  final String profileId;
  final SharedPreferencesWithCache _prefs;
  final ViewerStore? Function() _store;

  static const _prefsPrefix = 'series_paces_';
  static const _mostChoices = 500;

  /// Someone tapping through the choices is heard of once.
  static const _pushDelay = Duration(seconds: 2);
  static const _pullEvery = Duration(seconds: 45);

  String get _prefsKey => '$_prefsPrefix$profileId';

  /// The profile made at sign-in has another id on every device.
  static String rowIdFor(String profileId) => 'paces-${ViewerHistory.isViewer(profileId) ? profileId : 'main'}';

  late Map<String, _Choice> _choices;
  Timer? _pushTimer;
  Future<void>? _syncing;
  DateTime? _syncedAt;
  bool _dirty = false;

  ViewingPace? operator [](String seriesId) => _choices[seriesId]?.pace;

  /// Null goes back to how they watch by themselves.
  void choose(String seriesId, ViewingPace? pace) {
    if (this[seriesId] == pace) return;
    _choices[seriesId] = (pace: pace, at: DateTime.now().millisecondsSinceEpoch);
    _dirty = true;
    unawaited(_saveOnDevice());
    _pushTimer?.cancel();
    _pushTimer = Timer(_pushDelay, () => unawaited(sync(force: true)));
    safeNotifyListeners();
  }

  Future<void> _saveOnDevice() => _prefs.setString(_prefsKey, _encode(_choices));

  /// Exchanges choices with the server, at most every [_pullEvery] unless
  /// something here waits to be sent. Being offline only postpones it.
  Future<void> sync({bool force = false}) {
    final syncedAt = _syncedAt;
    if (!force && !_dirty && syncedAt != null && DateTime.now().difference(syncedAt) < _pullEvery) {
      return Future.value();
    }
    return _syncing ??= _sync().whenComplete(() => _syncing = null);
  }

  Future<void> _sync() async {
    final store = _store();
    if (store == null) return;
    _pushTimer?.cancel();
    try {
      final rowId = rowIdFor(profileId);
      final remote = _decode((await store.readViewerRow(rowId))['paces']);
      final before = _encode(_choices);
      _choices = _merge(_choices, remote);
      _syncedAt = DateTime.now();
      // Everything chosen up to here is in what is written below.
      _dirty = false;
      final merged = _encode(_choices);
      if (merged != before) {
        await _saveOnDevice();
        safeNotifyListeners();
      }
      if (merged != _encode(remote)) await store.writeViewerRow(rowId, {'paces': merged});
    } catch (error, stackTrace) {
      _dirty = true;
      appLogger.w('Series paces not synced with the server', error: error, stackTrace: stackTrace);
    }
  }

  /// The newer choice for a series wins; the oldest are forgotten.
  static Map<String, _Choice> _merge(Map<String, _Choice> a, Map<String, _Choice> b) {
    final merged = {...a};
    for (final MapEntry(:key, :value) in b.entries) {
      if (value.at > (merged[key]?.at ?? -1)) merged[key] = value;
    }
    return Map.fromEntries(
      (merged.entries.toList()..sort((a, b) {
            final byDate = b.value.at.compareTo(a.value.at);
            return byDate != 0 ? byDate : a.key.compareTo(b.key);
          }))
          .take(_mostChoices),
    );
  }

  static String _encode(Map<String, _Choice> choices) => jsonEncode({
    for (final MapEntry(:key, value: (:pace, :at)) in choices.entries)
      key: [at, if (pace != null) pace.episodes, if (pace != null) (pace.weekdays.toList()..sort()).join()],
  });

  static Map<String, _Choice> _decode(String? encoded) {
    if (encoded == null || encoded.isEmpty) return {};
    try {
      final json = jsonDecode(encoded);
      if (json is! Map<String, dynamic>) return {};
      return {
        for (final MapEntry(:key, :value) in json.entries)
          key: ?switch (value) {
            [final int at] => (pace: null, at: at),
            [final int at, final int episodes, final String weekdays, ...] => (
              pace: ViewingPace(
                episodes: episodes,
                weekdays: {
                  for (final digit in weekdays.split(''))
                    if (int.tryParse(digit) case final day? when day >= 1 && day <= 7) day,
                },
              ),
              at: at,
            ),
            _ => null,
          },
      };
    } on FormatException catch (error) {
      appLogger.w('Series paces could not be read', error: error);
      return {};
    }
  }

  static Future<void> forget(SharedPreferencesWithCache prefs, String profileId) =>
      prefs.remove('$_prefsPrefix$profileId');

  /// Drops every pace kept on this device, as on signing out.
  static Future<void> forgetAll(SharedPreferencesWithCache prefs) async {
    for (final key in prefs.keys.where((key) => key.startsWith(_prefsPrefix)).toList()) {
      await prefs.remove(key);
    }
  }

  @override
  void dispose() {
    _pushTimer?.cancel();
    // A choice made just before leaving the profile still reaches the server.
    if (_dirty) unawaited(_sync());
    super.dispose();
  }
}
