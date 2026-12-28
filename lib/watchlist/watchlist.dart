import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../media/media_kind.dart';
import '../mixins/disposable_change_notifier_mixin.dart';
import '../models/catalog/catalog_item.dart';
import '../profiles/viewer_history.dart';
import '../utils/app_logger.dart';
import '../utils/title_match_candidates.dart';
import 'watchlist_entry.dart';

/// What one profile wants to watch.
///
/// Kept on the device and in the account's own rows on the server
/// ([ViewerStore]), like the rest of a profile, so it follows the person to
/// every device. Edits made out of the server's reach go with the next [sync].
class Watchlist extends ChangeNotifier with DisposableChangeNotifierMixin {
  Watchlist({required this.profileId, required this._prefs, required this._store}) {
    _entries = _decode(_prefs.getString(_prefsKey));
    _reindex();
  }

  final String profileId;
  final SharedPreferencesWithCache _prefs;
  final ViewerStore? Function() _store;

  static const _prefsPrefix = 'watchlist_';
  static const maxEntries = 3000;
  static const _keepRemovedFor = Duration(days: 90);
  static const _pushDelay = Duration(seconds: 2);
  static const _pullEvery = Duration(seconds: 45);

  String get _prefsKey => '$_prefsPrefix$profileId';

  /// The profile made at sign-in has another id on every device.
  static String rowIdFor(String profileId) => 'watchlist-${ViewerHistory.isViewer(profileId) ? profileId : 'main'}';

  late List<WatchlistEntry> _entries;
  late WatchlistLookup<int> _index;
  List<WatchlistEntry> _visible = const [];
  Timer? _pushTimer;
  Future<void>? _syncing;
  DateTime? _syncedAt;
  bool _dirty = false;

  /// Titles on the list, latest first.
  List<WatchlistEntry> get entries => _visible;

  bool contains(WatchlistEntry entry) {
    final index = _index.find(entry);
    return index != null && !_entries[index].removed;
  }

  bool containsIds(MediaKind kind, CatalogItemIds ids) => contains(WatchlistEntry(kind: kind, title: '', ids: ids));

  /// Adds [titles], the first of them on top. Returns how many were not on
  /// the list yet; one that is learns what the new copy knows.
  int addAll(List<WatchlistEntry> titles) {
    final now = DateTime.now().millisecondsSinceEpoch;
    var added = 0;
    var changed = false;
    for (final (position, title) in titles.indexed) {
      final index = _index.find(title);
      final known = index == null ? null : _entries[index];
      if (known != null && !known.removed) {
        final filled = known.filledFrom(title);
        if (jsonEncode(filled) == jsonEncode(known)) continue;
        _put(index!, filled);
      } else {
        if (_visible.length + added >= maxEntries) break;
        final entry = (known == null ? title : title.filledFrom(known)).copyWith(
          addedAt: now - position,
          at: now,
          removed: false,
        );
        _put(index ?? _entries.length, entry);
        added++;
      }
      changed = true;
    }
    if (changed) _changed();
    return added;
  }

  /// Fills in what was found out about titles on the list. Not an edit: a
  /// removal on another device still wins over it.
  void learn(Map<WatchlistEntry, CatalogItem> found) {
    var changed = false;
    for (final MapEntry(key: entry, value: item) in found.entries) {
      final index = _index.find(entry);
      if (index == null || _entries[index].removed) continue;
      final known = _entries[index];
      var filled = known.filledFrom(WatchlistEntry.fromCatalogItem(item));
      // The series is what the server gets, not the season the list named.
      if (known.anime && known.kind == MediaKind.show && stripSeasonSuffix(known.title) != null) {
        filled = filled.copyWith(title: item.title, year: item.year);
      }
      if (jsonEncode(filled) == jsonEncode(known)) continue;
      _put(index, filled);
      changed = true;
    }
    if (changed) _changed();
  }

  void _put(int index, WatchlistEntry entry) {
    if (index == _entries.length) {
      _entries.add(entry);
    } else {
      _entries[index] = entry;
    }
    _index.add(entry, index);
  }

  void remove(WatchlistEntry entry) {
    final now = DateTime.now().millisecondsSinceEpoch;
    // Two entries can turn out to be one title once more ids are known.
    while (contains(entry)) {
      final index = _index.find(entry)!;
      _entries[index] = _entries[index].copyWith(at: now, removed: true);
      _reindex();
    }
    _changed();
  }

  void removeIds(MediaKind kind, CatalogItemIds ids) => remove(WatchlistEntry(kind: kind, title: '', ids: ids));

  void _changed() {
    _dirty = true;
    _reindex();
    unawaited(_saveOnDevice());
    _pushTimer?.cancel();
    _pushTimer = Timer(_pushDelay, () => unawaited(sync(force: true)));
    safeNotifyListeners();
  }

  void _reindex() {
    _index = WatchlistLookup();
    // A live entry answers before a removed one with the same id.
    for (final removed in [true, false]) {
      for (final (index, entry) in _entries.indexed) {
        if (entry.removed == removed) _index.add(entry, index);
      }
    }
    _visible = List.unmodifiable(
      _entries.where((entry) => !entry.removed).toList()..sort((a, b) => b.addedAt.compareTo(a.addedAt)),
    );
  }

  Future<void> _saveOnDevice() => _prefs.setString(_prefsKey, _encode(_entries));

  /// Exchanges edits with the server, at most every [_pullEvery] unless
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
      final remote = _decode((await store.readViewerRow(rowId))['titles']);
      final before = _encode(_entries);
      _entries = merge(_entries, remote, now: DateTime.now());
      _syncedAt = DateTime.now();
      // Everything edited up to here is in what is written below.
      _dirty = false;
      final merged = _encode(_entries);
      if (merged != before) {
        _reindex();
        await _saveOnDevice();
        safeNotifyListeners();
      }
      if (merged != _encode(remote)) await store.writeViewerRow(rowId, {'titles': merged});
    } catch (error, stackTrace) {
      _dirty = true;
      appLogger.w('Watchlist not synced with the server', error: error, stackTrace: stackTrace);
    }
  }

  /// Both lists as one: the newer change to a title wins, and keeps the ids
  /// only the older one knew.
  @visibleForTesting
  static List<WatchlistEntry> merge(List<WatchlistEntry> a, List<WatchlistEntry> b, {required DateTime now}) {
    final forgetBefore = now.subtract(_keepRemovedFor).millisecondsSinceEpoch;
    final merged = <WatchlistEntry>[];
    final index = WatchlistLookup<int>();
    for (final entry in [...a, ...b]) {
      if (entry.removed && entry.at < forgetBefore) continue;
      final at = index.find(entry);
      if (at == null) {
        index.add(entry, merged.length);
        merged.add(entry);
        continue;
      }
      final other = merged[at];
      merged[at] = entry.at > other.at ? entry.filledFrom(other) : other.filledFrom(entry);
      index.add(merged[at], at);
    }
    return merged..sort((a, b) {
      final byDate = b.addedAt.compareTo(a.addedAt);
      return byDate != 0 ? byDate : a.titleKey.compareTo(b.titleKey);
    });
  }

  static String _encode(List<WatchlistEntry> entries) => jsonEncode(entries);

  static List<WatchlistEntry> _decode(String? encoded) {
    if (encoded == null || encoded.isEmpty) return [];
    try {
      final json = jsonDecode(encoded);
      return json is List ? [for (final entry in json) ?WatchlistEntry.fromJson(entry)] : [];
    } catch (error) {
      appLogger.w('Watchlist could not be read', error: error);
      return [];
    }
  }

  static Future<void> forget(SharedPreferencesWithCache prefs, String profileId) =>
      prefs.remove('$_prefsPrefix$profileId');

  /// Drops every list kept on this device, as on signing out.
  static Future<void> forgetAll(SharedPreferencesWithCache prefs) async {
    for (final key in prefs.keys.where((key) => key.startsWith(_prefsPrefix)).toList()) {
      await prefs.remove(key);
    }
  }

  @override
  void dispose() {
    _pushTimer?.cancel();
    // A change made just before leaving the profile still reaches the server.
    if (_dirty) unawaited(_sync());
    super.dispose();
  }
}
