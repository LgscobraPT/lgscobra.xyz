import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../mixins/disposable_change_notifier_mixin.dart';
import '../profiles/viewer_history.dart';
import '../utils/app_logger.dart';
import 'badge_kind.dart';
import 'earned_badges.dart';

/// A badge that was earned: when, if that was not just now, and with what.
typedef BadgeFind = ({BadgeKind kind, DateTime? at, String? title});

/// The badges of one profile, and how far it is with those that are counted.
///
/// Kept on the device and in the account's own rows on the server
/// ([ViewerStore]). A badge stays once it is earned: what it was earned with
/// may be watched again, which moves its date, or leave the library.
class BadgeCase extends ChangeNotifier with DisposableChangeNotifierMixin {
  BadgeCase({required this.profileId, required this._prefs, required this._store}) {
    final saved = _object(_prefs.getString(_prefsKey));
    _records = EarnedBadges.decodeRecords(saved['badges'] as String?);
    _counts = _countsOf(saved['counts'] as String?);
    _untold = [for (final id in saved['untold'] as List? ?? const []) ?BadgeKind.of('$id')];
    checkedAt = switch (saved['checked']) {
      final int at => DateTime.fromMillisecondsSinceEpoch(at),
      _ => null,
    };
  }

  final String profileId;
  final SharedPreferencesWithCache _prefs;
  final ViewerStore? Function() _store;

  static const _prefsPrefix = 'badges_';
  static const _pileCountedKey = '${_prefsPrefix}pile_counted';

  /// Someone going through a pile of titles is heard of once.
  static const _pushDelay = Duration(seconds: 5);

  String get _prefsKey => '${_prefsPrefix}of_$profileId';

  /// The profile made at sign-in has another id on every device.
  static String rowIdFor(String profileId) => 'badges-${ViewerHistory.isViewer(profileId) ? profileId : 'main'}';

  late Map<String, BadgeRecord> _records;
  late Map<String, int> _counts;
  late List<BadgeKind> _untold;

  /// When the whole history was last gone through on this device.
  DateTime? checkedAt;
  Timer? _pushTimer;
  Future<bool>? _syncing;
  bool _dirty = false;

  EarnedBadges? _earned;
  EarnedBadges get earned => _earned ??= EarnedBadges.of(_records);

  bool has(BadgeKind kind) => _records.containsKey(kind.id);

  /// Earned on this device and not shown to the person yet.
  List<BadgeKind> get untold => List.unmodifiable(_untold);

  /// How far a counted one is.
  int countOf(BadgeKind kind) => _counts[kind.id] ?? 0;

  void award(BadgeKind kind, {DateTime? at, String? title}) => awardAll([(kind: kind, at: at, title: title)]);

  void awardAll(Iterable<BadgeFind> finds) {
    var changed = false;
    for (final (:kind, :at, :title) in finds) {
      if (has(kind)) continue;
      _records[kind.id] = (at: (at ?? DateTime.now()).millisecondsSinceEpoch, title: title);
      _untold.add(kind);
      changed = true;
    }
    if (changed) _changed();
  }

  /// One more of what [kind] counts, or one less when it was taken back.
  void count(BadgeKind kind, {int by = 1}) => reached(kind, math.max(0, countOf(kind) + by));

  /// That [kind] stands at [count]. Awards it at its goal.
  void reached(BadgeKind kind, int count, {DateTime? at, String? title}) {
    if (count != countOf(kind)) {
      _counts[kind.id] = count;
      _changed();
    }
    if (kind.goal case final goal? when count >= goal) award(kind, at: at, title: title);
  }

  /// Counts the [answers] given in the pile before there were badges. They are
  /// kept per device, so they go to the first profile that asks.
  void countEarlierAnswers(int answers) {
    if (_prefs.getBool(_pileCountedKey) ?? false) return;
    unawaited(_prefs.setBool(_pileCountedKey, true));
    reached(BadgeKind.yesOrNo, math.max(answers, countOf(BadgeKind.yesOrNo)));
  }

  /// That the person has seen what there was to tell.
  void told() {
    if (_untold.isEmpty) return;
    _untold = [];
    unawaited(_saveOnDevice());
    safeNotifyListeners();
  }

  void checked() {
    checkedAt = DateTime.now();
    unawaited(_saveOnDevice());
  }

  void _changed() {
    _earned = null;
    _dirty = true;
    unawaited(_saveOnDevice());
    _pushTimer?.cancel();
    _pushTimer = Timer(_pushDelay, () => unawaited(sync()));
    safeNotifyListeners();
  }

  Future<void> _saveOnDevice() => _prefs.setString(
    _prefsKey,
    jsonEncode({
      'badges': EarnedBadges.encodeRecords(_records),
      'counts': jsonEncode(_counts),
      'untold': [for (final kind in _untold) kind.id],
      'checked': ?checkedAt?.millisecondsSinceEpoch,
    }),
  );

  /// Exchanges badges with the server. False when it could not be reached.
  Future<bool> sync() => _syncing ??= _sync().whenComplete(() => _syncing = null);

  Future<bool> _sync() async {
    final store = _store();
    if (store == null) return false;
    _pushTimer?.cancel();
    try {
      final rowId = rowIdFor(profileId);
      final row = await store.readViewerRow(rowId);
      final remote = EarnedBadges.decodeRecords(row['badges']);
      final remoteCounts = _countsOf(row['counts']);
      final before = (_encodeSorted(_records), _encodeSorted(_counts));
      for (final MapEntry(:key, :value) in remote.entries) {
        // Earned twice on two devices: the first time is the one that counts.
        if (value.at < (_records[key]?.at ?? value.at + 1)) _records[key] = value;
      }
      _counts = {
        for (final id in {..._counts.keys, ...remoteCounts.keys}) id: math.max(_counts[id] ?? 0, remoteCounts[id] ?? 0),
      };
      // Everything earned up to here is in what is written below.
      _dirty = false;
      final merged = (_encodeSorted(_records), _encodeSorted(_counts));
      if (merged != before) {
        _earned = null;
        await _saveOnDevice();
        safeNotifyListeners();
      }
      if (merged != (_encodeSorted(remote), _encodeSorted(remoteCounts))) {
        await store.writeViewerRow(rowId, {
          'badges': EarnedBadges.encodeRecords(_records),
          'counts': jsonEncode(_counts),
        });
      }
      return true;
    } catch (error, stackTrace) {
      _dirty = true;
      appLogger.w('Badges not synced with the server', error: error, stackTrace: stackTrace);
      return false;
    }
  }

  /// For comparing: the order says nothing.
  static String _encodeSorted(Map<String, Object> map) =>
      [for (final key in map.keys.toList()..sort()) '$key=${map[key]}'].join('\n');

  static Map<String, dynamic> _object(String? encoded) {
    if (encoded == null || encoded.isEmpty) return const {};
    try {
      final json = jsonDecode(encoded);
      return json is Map<String, dynamic> ? json : const {};
    } on FormatException catch (error) {
      appLogger.w('Badges could not be read', error: error);
      return const {};
    }
  }

  static Map<String, int> _countsOf(String? encoded) => {
    for (final MapEntry(:key, :value) in _object(encoded).entries)
      if (value is int) key: value,
  };

  static Future<void> forget(SharedPreferencesWithCache prefs, String profileId) =>
      prefs.remove('${_prefsPrefix}of_$profileId');

  /// Drops every badge kept on this device, as on signing out.
  static Future<void> forgetAll(SharedPreferencesWithCache prefs) async {
    for (final key in prefs.keys.where((key) => key.startsWith('${_prefsPrefix}of_')).toList()) {
      await prefs.remove(key);
    }
  }

  @override
  void dispose() {
    _pushTimer?.cancel();
    // One earned just before leaving the profile still reaches the server.
    if (_dirty) unawaited(_sync());
    super.dispose();
  }
}
