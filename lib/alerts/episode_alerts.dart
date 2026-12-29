import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../i18n/strings.g.dart';
import '../media/media_kind.dart';
import '../mixins/disposable_change_notifier_mixin.dart';
import '../utils/app_logger.dart';
import '../watchlist/library_titles.dart';
import '../watchlist/watchlist_entry.dart';
import 'episode_numbers.dart';

/// A server that can tell which episodes it holds.
abstract interface class EpisodeSource {
  /// For each series a text that changes when episodes come or go. A series
  /// the server says nothing about is left out.
  Future<Map<String, String>> fetchSeriesMarks(List<String> seriesIds);

  Future<List<ServerEpisode>> fetchEpisodesOf(String seriesId);
}

/// Episodes of one series that came to the server together.
@immutable
class EpisodeAlert {
  const EpisodeAlert({
    required this.seriesId,
    required this.title,
    required this.episodeId,
    required this.count,
    required this.at,
    this.season,
    this.number,
    this.arrived = false,
    this.seen = false,
  });

  final String seriesId;
  final String title;

  /// The first of them.
  final String episodeId;
  final int? season;
  final int? number;
  final int count;

  /// Epoch milliseconds.
  final int at;

  /// The series itself is new on the server.
  final bool arrived;
  final bool seen;

  /// In words, below or behind the name of the series.
  String get text {
    if (arrived) return t.alerts.arrived;
    if (count > 1) return t.alerts.episodes(n: count);
    final code = [if (season case final season?) 'S$season', if (number case final number?) 'E$number'].join(' ');
    return code.isEmpty ? t.alerts.episodes(n: 1) : t.alerts.episode(code: code);
  }

  EpisodeAlert asSeen() => EpisodeAlert(
    seriesId: seriesId,
    title: title,
    episodeId: episodeId,
    season: season,
    number: number,
    count: count,
    at: at,
    arrived: arrived,
    seen: true,
  );

  Map<String, Object?> toJson() => {
    's': seriesId,
    't': title,
    'e': episodeId,
    'sn': ?season,
    'n': ?number,
    'c': count,
    'at': at,
    if (arrived) 'a': 1,
    if (seen) 'x': 1,
  };

  static EpisodeAlert? fromJson(Object? json) => switch (json) {
    {
      's': final String seriesId,
      't': final String title,
      'e': final String episodeId,
      'c': final int count,
      'at': final int at,
    } =>
      EpisodeAlert(
        seriesId: seriesId,
        title: title,
        episodeId: episodeId,
        season: json['sn'] as int?,
        number: json['n'] as int?,
        count: count,
        at: at,
        arrived: json['a'] == 1,
        seen: json['x'] == 1,
      ),
    _ => null,
  };
}

/// What is known of one series on the watchlist. Without [episodes] it was
/// looked for and the server has nothing of it yet.
class _Known {
  const _Known({this.mark, this.episodes});

  final String? mark;
  final EpisodeNumbers? episodes;

  Map<String, Object?> toJson() => {'m': ?mark, 'e': ?episodes};

  static _Known fromJson(Map<String, dynamic> json) => _Known(
    mark: json['m'] as String?,
    episodes: json['e'] is Map<String, dynamic> ? EpisodeNumbers.fromJson(json['e'] as Map<String, dynamic>) : null,
  );
}

/// New episodes of the series on one profile's watchlist, on this device.
///
/// A series is only remembered the first time it is seen, so putting one on
/// the list announces nothing. What comes after that is news.
class EpisodeAlerts extends ChangeNotifier with DisposableChangeNotifierMixin {
  EpisodeAlerts({required this.profileId, required this._prefs}) {
    _read(_prefs.getString(_prefsKey));
  }

  final String profileId;
  final SharedPreferencesWithCache _prefs;

  static const _prefsPrefix = 'episode_alerts_';
  static const _maxAlerts = 60;
  static const _keepFor = Duration(days: 30);
  static const _atOnce = 4;

  String get _prefsKey => '$_prefsPrefix$profileId';

  Map<String, _Known> _known = {};
  List<EpisodeAlert> _alerts = const [];

  /// Latest first.
  List<EpisodeAlert> get alerts => _alerts;

  int get unseen => _alerts.where((alert) => !alert.seen).length;

  /// Compares the series on the list with the server and returns what is new
  /// since the last time. Throws when the server does not answer, and keeps
  /// what was found out until then.
  Future<List<EpisodeAlert>> check({
    required List<WatchlistEntry> wanted,
    required LibraryTitles library,
    required EpisodeSource source,
  }) async {
    final series = [
      for (final entry in wanted)
        if (entry.kind == MediaKind.show) (entry: entry, title: library.find(entry)),
    ];
    final known = {for (final (:entry, title: _) in series) entry.titleKey: ?_known[entry.titleKey]};
    final onServer = <String, ({List<String> keys, LibraryTitle title})>{};
    for (final (:entry, :title) in series) {
      if (title == null) {
        // One that was there and is gone, as with an unplugged disk, stays
        // known, or all of it would be news once it is back.
        known.putIfAbsent(entry.titleKey, () => const _Known());
      } else {
        // Two entries can be one series there.
        (onServer[title.id] ??= (keys: [], title: title)).keys.add(entry.titleKey);
      }
    }

    final marks = onServer.isEmpty ? const <String, String>{} : await source.fetchSeriesMarks(onServer.keys.toList());
    final changed = [
      for (final MapEntry(key: id, :value) in onServer.entries)
        if (marks[id] case final mark? when value.keys.any((key) => known[key]?.mark != mark))
          (id: id, mark: mark, keys: value.keys, title: value.title),
    ];

    final now = DateTime.now().millisecondsSinceEpoch;
    final found = <EpisodeAlert>[];
    Object? failure;
    for (var start = 0; start < changed.length && failure == null; start += _atOnce) {
      await Future.wait([
        for (final (:id, :mark, :keys, :title) in changed.skip(start).take(_atOnce))
          () async {
            try {
              final episodes = await source.fetchEpisodesOf(id);
              final before = keys.map((key) => known[key]).nonNulls.toList();
              final numbers = EpisodeNumbers.of(episodes);
              if (before.isNotEmpty) {
                final seenBefore = before.map((state) => state.episodes).nonNulls.toList();
                final fresh = episodes.where((episode) => !seenBefore.any((state) => state.contains(episode))).toList();
                if (fresh.isNotEmpty) {
                  found.add(_alertOf(title, fresh, at: now, arrived: seenBefore.isEmpty));
                }
                // Those that are gone for now are not news when they return.
                for (final state in seenBefore) {
                  numbers.addAll(state);
                }
              }
              for (final key in keys) {
                // The server lists a new series before its first episode, and
                // that one is what makes it news.
                known[key] = _Known(mark: mark, episodes: numbers.isEmpty ? null : numbers);
              }
            } catch (error) {
              failure ??= error;
            }
          }(),
      ]);
    }

    _known = known;
    final oldest = now - _keepFor.inMilliseconds;
    _alerts = List.unmodifiable(
      [
        ...found,
        for (final alert in _alerts)
          if (alert.at > oldest) alert,
      ].take(_maxAlerts),
    );
    await _save();
    if (found.isNotEmpty) safeNotifyListeners();
    if (failure case final error?) {
      if (found.isEmpty) Error.throwWithStackTrace(error, StackTrace.current);
      appLogger.w('Not every series could be checked for new episodes', error: error);
    }
    return found;
  }

  static EpisodeAlert _alertOf(
    LibraryTitle series,
    List<ServerEpisode> episodes, {
    required int at,
    required bool arrived,
  }) {
    // Specials are season 0 and would otherwise come first.
    int order(ServerEpisode episode) =>
        (episode.season == 0 ? 1 << 30 : (episode.season ?? 1) * 100000) + (episode.number ?? 99999);
    final first = episodes.reduce((a, b) => order(b) < order(a) ? b : a);
    return EpisodeAlert(
      seriesId: series.id,
      title: series.names.first,
      episodeId: first.id,
      season: first.season,
      number: first.number,
      count: episodes.length,
      at: at,
      arrived: arrived,
    );
  }

  Future<void> markSeen() async {
    if (unseen == 0) return;
    _alerts = List.unmodifiable(_alerts.map((alert) => alert.asSeen()));
    safeNotifyListeners();
    await _save();
  }

  /// Takes over what the check in the background found meanwhile. Past the
  /// cache of the preferences, which does not know of it.
  Future<void> reload() async {
    final stored = await SharedPreferencesAsync().getString(_prefsKey);
    if (stored == null || stored == _encoded) return;
    _read(stored);
    await _save();
    safeNotifyListeners();
  }

  void _read(String? encoded) {
    if (encoded == null) return;
    try {
      if (jsonDecode(encoded) case {'known': final Map<String, dynamic> known, 'alerts': final List<dynamic> alerts}) {
        _known = {
          for (final MapEntry(:key, :value) in known.entries)
            if (value is Map<String, dynamic>) key: _Known.fromJson(value),
        };
        _alerts = List.unmodifiable([for (final alert in alerts) ?EpisodeAlert.fromJson(alert)]);
      }
    } catch (error) {
      appLogger.w('Episode alerts could not be read', error: error);
    }
  }

  String get _encoded => jsonEncode({'known': _known, 'alerts': _alerts});

  Future<void> _save() => _prefs.setString(_prefsKey, _encoded);

  static Future<void> forget(SharedPreferencesWithCache prefs, String profileId) =>
      prefs.remove('$_prefsPrefix$profileId');

  static Future<void> forgetAll(SharedPreferencesWithCache prefs) async {
    for (final key in prefs.keys.where((key) => key.startsWith(_prefsPrefix)).toList()) {
      await prefs.remove(key);
    }
  }
}
