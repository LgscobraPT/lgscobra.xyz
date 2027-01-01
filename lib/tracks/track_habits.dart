import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../media/media_item.dart';
import '../media/media_item_types.dart';
import '../media/media_kind.dart';
import '../media/media_server_client.dart';
import '../media/media_source_info.dart';
import '../mixins/disposable_change_notifier_mixin.dart';
import '../mpv/mpv.dart';
import '../profiles/viewer_history.dart';
import '../utils/app_logger.dart';
import 'track_learning.dart';
import 'track_taste.dart';
import 'track_words.dart';

/// What to start a source with, once its tracks are known.
typedef TrackPlanner = TrackPlan Function(MediaSourceInfo source);

/// A kind of title that starts differently, and how it did before, in words.
typedef HabitChange = ({TitleKind kind, String before});

/// Which languages a profile hears and reads, for each kind of title: learned
/// from what they choose while watching, unless they settle it themselves.
///
/// Kept on the device and in the account's own rows on the server
/// ([ViewerStore]), so it follows the person to every device.
class TrackHabits extends ChangeNotifier with DisposableChangeNotifierMixin {
  TrackHabits({required this.profileId, required this._prefs, required this._store, required this._isOn}) {
    final kept = _prefs.getString(_prefsKey);
    _picks = _decodePicks(kept);
    _rules = _decodeRules(kept);
    _traits = _decodeTraits(_prefs.getString(_traitsKey));
  }

  final String profileId;
  final SharedPreferencesWithCache _prefs;
  final ViewerStore? Function() _store;

  /// Whether they want it at all.
  final bool Function() _isOn;

  static const _prefsPrefix = 'track_habits_';
  static const _traitsKey = 'track_habits.titles';
  static const _mostPicks = 300;
  static const _mostTraits = 600;

  /// The sound and the subtitles are often chosen one after the other.
  static const _pushDelay = Duration(seconds: 5);
  static const _pullEvery = Duration(seconds: 45);

  /// Playback does not wait for longer than this to hear what a title is.
  static const _patience = Duration(milliseconds: 1500);

  String get _prefsKey => '$_prefsPrefix$profileId';

  /// The profile made at sign-in has another id on every device.
  static String rowIdFor(String profileId) => 'tracks-${ViewerHistory.isViewer(profileId) ? profileId : 'main'}';

  late Map<String, TrackPick> _picks;
  late Map<TitleKind, KindRule> _rules;

  /// What is known of films and series, by id, on this device.
  late final Map<String, TitleTraits> _traits;
  final Map<TitleKind, KindHabit> _habits = {};
  Timer? _pushTimer;
  Future<void>? _syncing;
  DateTime? _syncedAt;
  bool _asked = false;
  bool _dirty = false;

  bool get isOn => _isOn();

  KindHabit of(TitleKind kind) =>
      _habits[kind] ??= KindHabit(_picks.values.where((pick) => pick.traits.kind == kind), rule: _rules[kind]);

  /// Every language they chose to hear, latest first, and to read.
  Iterable<TrackTaste> get heard => _latest.map((pick) => pick.audio).nonNulls;
  Iterable<TrackTaste> get read => _latest.map((pick) => pick.subtitle).nonNulls;

  List<TrackPick> get _latest => _picks.values.toList()..sort((a, b) => b.at.compareTo(a.at));

  /// What goes for a [kind] nobody chose anything for yet: a drawn film is
  /// still a film.
  KindHabit _habitFor(TitleTraits traits, {required bool isMovie}) {
    final own = of(traits.kind);
    if (!own.isEmpty || traits.kind != TitleKind.animation) return own;
    return of(isMovie ? TitleKind.movie : TitleKind.series);
  }

  /// The film or series [item] belongs to, or null for what has none.
  static String? titleIdOf(MediaItem item) => switch (item.kind) {
    MediaKind.movie || MediaKind.show => item.id,
    MediaKind.episode => item.grandparentId,
    _ => null,
  };

  TrackPick? pickFor(MediaItem item) => _picks[titleIdOf(item)];

  /// Takes note of what [title], a film or a series, is.
  TitleTraits meet(MediaItem title) {
    final traits = TitleTraits.of(title);
    final known = _traits[title.id];
    if (known?.kind != traits.kind || known?.original != traits.original) {
      _traits.remove(title.id);
      _traits[title.id] = traits;
      while (_traits.length > _mostTraits) {
        _traits.remove(_traits.keys.first);
      }
      unawaited(
        _prefs.setString(
          _traitsKey,
          jsonEncode({for (final MapEntry(:key, :value) in _traits.entries) key: value.toJson()}),
        ),
      );
    }
    return traits;
  }

  /// Asks [client] what the title of [item] is where that is not known yet.
  Future<TitleTraits?> traitsOf(MediaItem item, {MediaServerClient? client}) async {
    final id = titleIdOf(item);
    if (id == null) return null;
    final known = _traits[id] ?? _picks[id]?.traits;
    if (known != null || client == null) return known;
    try {
      final title = await client.fetchItem(id);
      if (title == null) return null;
      return meet(title.libraryTitle == null ? await client.stampLibrary(title) : title);
    } catch (error, stackTrace) {
      appLogger.w('Kind of title not known', error: error, stackTrace: stackTrace);
      return null;
    }
  }

  /// How to start [item], or null where nothing is to be changed.
  Future<TrackPlanner?> plannerFor(MediaItem item, {MediaServerClient? client}) async {
    if (!isOn || titleIdOf(item) == null) return null;
    final synced = sync();
    // Only the first title of the day waits for what other devices learned.
    if (!_asked && client != null) {
      _asked = true;
      await synced.timeout(_patience, onTimeout: () {});
    }
    final own = pickFor(item);
    // Half-way through, it goes on as it was: the server keeps that.
    if (own == null && (item.viewOffsetMs ?? 0) > 0) return null;
    if (own == null && _picks.isEmpty && _rules.isEmpty) return null;
    final traits = own?.traits ?? await traitsOf(item, client: client).timeout(_patience, onTimeout: () => null);
    if (traits == null) return null;
    final habit = _habitFor(traits, isMovie: item.isMovie);
    if (own == null && habit.isEmpty) return null;
    return (source) => habit.planFor(source, traits, own: own);
  }

  /// Remembers that someone watching [item] pressed [audio] or [subtitle];
  /// the one that was not pressed is as it plays. [sounds] are all there were
  /// to choose from.
  ///
  /// Returns the kind of title that starts differently from now on, with how
  /// it did [HabitChange.before], or null where nothing changes for the next.
  Future<HabitChange?> chose(
    MediaItem item, {
    bool pressedAudio = false,
    bool pressedSubtitle = false,
    required AudioTrack? audio,
    required SubtitleTrack? subtitle,
    required List<AudioTrack> sounds,
    required bool hasSubtitles,
    MediaServerClient? client,
  }) async {
    final id = titleIdOf(item);
    if (!isOn || id == null) return null;
    final heard = audio == null ? null : TrackTaste.ofAudio(audio);
    final read = subtitle == null || subtitle.id == SubtitleTrack.off.id
        ? TrackTaste.off
        : TrackTaste.ofSubtitle(subtitle);
    final spoken = {
      for (final track in sounds)
        if (track.id != AudioTrack.auto.id && track.id != AudioTrack.off.id) ?TrackTaste.ofAudio(track)?.language,
    };

    final traits = await traitsOf(item, client: client);
    if (traits == null || isDisposed) return null;
    final before = _picks[id];
    // With one language there was nothing to choose.
    final hadChoice = spoken.length > 1 || heard?.use == TrackUse.described;
    final (sound, soundMeant) = pressedAudio && hadChoice && heard != null
        ? (heard, true)
        : before?.audio != null
        ? (before!.audio, before.audioMeant)
        : (hadChoice ? heard : null, false);
    final (words, wordsMeant) = pressedSubtitle && read != null
        ? (read, true)
        : (before?.subtitleMeant ?? false) || !hasSubtitles
        ? (before?.subtitle, before?.subtitleMeant ?? false)
        : (read, false);
    final pick = TrackPick(
      traits: traits,
      at: DateTime.now().millisecondsSinceEpoch,
      name: item.grandparentTitle ?? item.title,
      audio: sound,
      audioMeant: soundMeant,
      subtitle: words,
      subtitleMeant: wordsMeant,
      heard: heard?.language,
      onlyHere: before?.onlyHere ?? false,
    );
    if (pick.audio == null && pick.subtitle == null) return null;

    final was = of(traits.kind);
    _picks[id] = pick;
    _changed();
    final now = of(traits.kind);
    return now.audio == was.audio && now.subtitle == was.subtitle
        ? null
        : (kind: traits.kind, before: habitInWords(traits.kind, was));
  }

  /// Whether what was chosen in the title of [item] counts for the next ones.
  void setOnlyHere(MediaItem item, bool onlyHere) {
    final id = titleIdOf(item);
    final pick = _picks[id];
    if (id == null || pick == null || pick.onlyHere == onlyHere) return;
    _picks[id] = pick.copyWith(at: DateTime.now().millisecondsSinceEpoch, onlyHere: onlyHere);
    _changed();
  }

  /// Whether all of its kind start as was chosen in the title of [item].
  bool startsAllLike(MediaItem item) {
    final pick = pickFor(item);
    return pick != null && !pick.onlyHere && of(pick.traits.kind).startsLike(pick);
  }

  /// Makes the rest of its kind start as was chosen in the title of [item],
  /// at once and whatever was learned before, or keeps it to this title.
  void startAllLike(MediaItem item, bool all) {
    final id = titleIdOf(item);
    final pick = _picks[id];
    if (id == null || pick == null) return;
    final kind = pick.traits.kind;
    final now = DateTime.now().millisecondsSinceEpoch;
    final followed = of(kind).startsLike(pick);
    _picks[id] = pick.copyWith(at: now, onlyHere: !all);
    _habits.remove(kind);
    final rule = _rules[kind];
    if (all && !of(kind).startsLike(pick)) {
      _rules[kind] = KindRule(
        at: now,
        audio: pick.meantAudio ?? rule?.audio,
        subtitle: pick.meantSubtitle ?? rule?.subtitle,
        learnedSince: rule?.learnedSince ?? 0,
      );
    } else if (!all && followed && rule != null) {
      _rules[kind] = KindRule(at: now, learnedSince: rule.learnedSince);
    }
    _changed();
  }

  /// Settles what a [kind] starts with; null leaves it to what is learned.
  void settleAudio(TitleKind kind, TrackTaste? audio) => _settle(kind, audio: audio, subtitle: _rules[kind]?.subtitle);

  void settleSubtitle(TitleKind kind, TrackTaste? subtitle) =>
      _settle(kind, audio: _rules[kind]?.audio, subtitle: subtitle);

  void _settle(TitleKind kind, {TrackTaste? audio, TrackTaste? subtitle}) {
    _rules[kind] = KindRule(
      at: DateTime.now().millisecondsSinceEpoch,
      audio: audio,
      subtitle: subtitle,
      learnedSince: _rules[kind]?.learnedSince ?? 0,
    );
    _changed();
  }

  /// Starts over with a [kind]. What was chosen in a title stays with it.
  void forgetKind(TitleKind kind) {
    final now = DateTime.now().millisecondsSinceEpoch;
    _rules[kind] = KindRule(at: now, learnedSince: now);
    _changed();
  }

  void _changed() {
    _habits.clear();
    _dirty = true;
    unawaited(_saveOnDevice());
    _pushTimer?.cancel();
    _pushTimer = Timer(_pushDelay, () => unawaited(sync(force: true)));
    safeNotifyListeners();
  }

  Future<void> _saveOnDevice() => _prefs.setString(_prefsKey, _encode(_picks, _rules));

  /// Exchanges choices with the server, at most every [_pullEvery] unless
  /// something here waits to be sent. Being offline only postpones it.
  Future<void> sync({bool force = false}) {
    final syncedAt = _syncedAt;
    final recent = syncedAt != null && DateTime.now().difference(syncedAt) < _pullEvery;
    if (!force && (_dirty ? _pushTimer?.isActive ?? false : recent)) return Future.value();
    return _syncing ??= _sync().whenComplete(() => _syncing = null);
  }

  Future<void> _sync() async {
    final store = _store();
    if (store == null) return;
    _pushTimer?.cancel();
    try {
      final rowId = rowIdFor(profileId);
      final row = (await store.readViewerRow(rowId))['tracks'];
      final remotePicks = _decodePicks(row);
      final remoteRules = _decodeRules(row);
      final before = _encode(_picks, _rules);
      _picks = _newest(_picks, remotePicks, (pick) => pick.at, most: _mostPicks);
      _rules = _newest(_rules, remoteRules, (rule) => rule.at);
      _syncedAt = DateTime.now();
      // Everything chosen up to here is in what is written below.
      _dirty = false;
      final merged = _encode(_picks, _rules);
      if (merged != before) {
        _habits.clear();
        await _saveOnDevice();
        safeNotifyListeners();
      }
      if (merged != _encode(remotePicks, remoteRules)) await store.writeViewerRow(rowId, {'tracks': merged});
    } catch (error, stackTrace) {
      _dirty = true;
      appLogger.w('Languages to watch in not synced with the server', error: error, stackTrace: stackTrace);
    }
  }

  /// The newer of each wins; the oldest are forgotten.
  static Map<K, V> _newest<K, V>(Map<K, V> a, Map<K, V> b, int Function(V value) at, {int? most}) {
    final merged = {...a};
    for (final MapEntry(:key, :value) in b.entries) {
      final mine = merged[key];
      if (mine == null || at(value) > at(mine)) merged[key] = value;
    }
    final sorted = merged.entries.toList()
      ..sort((a, b) {
        final byDate = at(b.value).compareTo(at(a.value));
        return byDate != 0 ? byDate : '${a.key}'.compareTo('${b.key}');
      });
    return Map.fromEntries(most == null ? sorted : sorted.take(most));
  }

  static String _encode(Map<String, TrackPick> picks, Map<TitleKind, KindRule> rules) => jsonEncode({
    'picks': {for (final MapEntry(:key, :value) in picks.entries) key: value.toJson()},
    'rules': {for (final MapEntry(:key, :value) in rules.entries) key.name: value.toJson()},
  });

  static Map<String, dynamic> _decode(String? encoded, [String? part]) {
    if (encoded == null || encoded.isEmpty) return {};
    try {
      final json = jsonDecode(encoded);
      final wanted = part == null || json is! Map ? json : json[part];
      return wanted is Map<String, dynamic> ? wanted : {};
    } on FormatException catch (error) {
      appLogger.w('Languages to watch in could not be read', error: error);
      return {};
    }
  }

  static Map<String, TrackPick> _decodePicks(String? encoded) => {
    for (final MapEntry(:key, :value) in _decode(encoded, 'picks').entries) key: ?TrackPick.fromJson(value),
  };

  static Map<TitleKind, KindRule> _decodeRules(String? encoded) => {
    for (final MapEntry(:key, :value) in _decode(encoded, 'rules').entries)
      ?TitleKind.named(key): ?KindRule.fromJson(value),
  };

  static Map<String, TitleTraits> _decodeTraits(String? encoded) => {
    for (final MapEntry(:key, :value) in _decode(encoded).entries) key: ?TitleTraits.fromJson(value),
  };

  static Future<void> forget(SharedPreferencesWithCache prefs, String profileId) =>
      prefs.remove('$_prefsPrefix$profileId');

  /// Drops everything kept on this device, as on signing out.
  static Future<void> forgetAll(SharedPreferencesWithCache prefs) async {
    for (final key in prefs.keys.where((key) => key.startsWith(_prefsPrefix) || key == _traitsKey).toList()) {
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
