import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../alerts/episode_alerts.dart';
import '../alerts/episode_numbers.dart';
import '../media/media_kind.dart';
import '../mixins/disposable_change_notifier_mixin.dart';
import '../models/catalog/catalog_item.dart';
import '../models/trackers/fribb_mapping_row.dart';
import '../services/trackers/anime_mappings_store.dart';
import '../services/trackers/fribb_index.dart';
import '../services/trackers/future_coalescer.dart';
import '../utils/app_logger.dart';
import '../watchlist/library_titles.dart';
import '../watchlist/list_import.dart';
import '../watchlist/watchlist.dart';
import '../watchlist/watchlist_entry.dart';
import 'airing.dart';
import 'airing_source.dart';

/// Which anime a page of the calendar is about.
enum CalendarScope { mine, everything }

/// The schedule of some days, as it was when last asked for.
class _Span {
  final Map<String, AiringEpisode> episodes = {};

  /// The anime it was asked about; not used where that is every anime.
  final Set<int> asked = {};
  DateTime? at;

  void addAll(Iterable<AiringEpisode> found) {
    for (final episode in found) {
      episodes['${episode.anime}/${episode.number}'] = episode;
    }
  }
}

/// When the anime on a profile's watchlist are released in Japan, and when
/// every other one is.
///
/// A series on the watchlist stands for all of its seasons: the one that is on
/// now and the ones to come are looked for, whichever season was put there.
class ReleaseCalendar extends ChangeNotifier with DisposableChangeNotifierMixin {
  ReleaseCalendar({
    required this.profileId,
    required this._list,
    required this._titles,
    required this._server,
    AiringSource? source,
    FribbMappingLookup? mappings,
    this._now = DateTime.now,
  }) : _source = source ?? AniListAiring(),
       _mappings = mappings ?? AnimeMappingsStore.instance {
    _list.addListener(_listChanged);
  }

  final String profileId;
  final Watchlist _list;
  final ServerTitles _titles;
  final EpisodeSource? Function() _server;
  final AiringSource _source;
  final FribbMappingLookup _mappings;
  final DateTime Function() _now;

  /// Times change up to the last day, so nothing near is kept for long.
  static const _goodFor = Duration(minutes: 45);
  static const _goodForPast = Duration(days: 2);
  static const _goodForOver = Duration(days: 5);
  static const _goodForRunning = Duration(hours: 6);

  /// A day at either end, so that whatever clock reads the days has them whole.
  static const _margin = Duration(days: 1);

  /// Seasons of one story are followed this far.
  static const _mostSequels = 12;

  /// Names to look up in one go: each is a question of its own.
  static const _mostNames = 10;

  static const _keepEvery = 200;

  static const _format = 1;
  static const _filePrefix = 'release-calendar-';

  final Map<int, CalendarAnime> _anime = {};
  final Map<int, DateTime> _askedAt = {};

  /// The anime on the calendar, each with the title that brought it there.
  Map<int, WatchlistEntry> _mine = {};

  /// Numbers at AniList by number at MyAnimeList and by name, where nothing
  /// else tells them.
  final Map<int, int> _byMal = {};
  final Map<String, int> _byName = {};
  final Set<String> _unknownNames = {};

  final Map<(CalendarScope, DateTime), _Span> _spans = {};

  LibraryTitles? _library;
  final Map<int, WatchlistEntry> _entries = {};
  final Map<String, ({List<ServerEpisode> episodes, DateTime at})> _held = {};

  final FutureCoalescer<void> _restoring = FutureCoalescer();
  final FutureCoalescer<void> _finding = FutureCoalescer();
  final KeyedFutureCoalescer<(CalendarScope, DateTime), void> _loading = KeyedFutureCoalescer();
  bool _restored = false;
  bool _opened = false;
  bool _found = false;
  bool _findAgain = false;

  /// Counts the changes of the list, to notice one made while it is gone through.
  int _revision = 0;
  bool _failed = false;
  int _busy = 0;
  ({CalendarScope scope, DateTime from, DateTime to})? _shown;
  Timer? _changes;

  /// The source did not answer the last time.
  bool get failed => _failed;
  bool get isBusy => _busy > 0;

  /// Whether the anime of the watchlist are known by now, from this time or
  /// from an earlier one.
  bool get isReady => _found || _mine.isNotEmpty;
  bool get followsNothing => _found && _mine.isEmpty;

  // ---------- What the pages show ----------

  /// What is released from [from] until [to], days of [clock], the earliest
  /// first.
  List<Airing> between(CalendarScope scope, DateTime from, DateTime to, CalendarClock clock) {
    final episodes = <AiringEpisode>[];
    for (final key in _spansOf(scope, from, to)) {
      final span = _spans[(scope, key)];
      if (span == null) continue;
      for (final episode in span.episodes.values) {
        if (scope == CalendarScope.everything || _mine.containsKey(episode.anime)) episodes.add(episode);
      }
    }
    return [
      for (final airing in airingsOf(episodes, animeOf: (id) => _anime[id], clock: clock))
        if (!airing.day.isBefore(from) && airing.day.isBefore(to)) airing,
    ];
  }

  /// Whether the days from [from] until [to] were asked for and answered.
  bool hasDays(CalendarScope scope, DateTime from, DateTime to) =>
      _spansOf(scope, from, to).every((key) => _spans[(scope, key)]?.at != null);

  /// The next episode of an anime on the calendar.
  Airing? next(CalendarClock clock) {
    final now = _now();
    AiringEpisode? best;
    void offer(AiringEpisode episode) {
      if (!episode.at.isAfter(now) || !_mine.containsKey(episode.anime) || _anime[episode.anime] == null) return;
      final other = best;
      if (other == null ||
          episode.at.isBefore(other.at) ||
          episode.at == other.at && _anime[episode.anime]!.popularity > _anime[other.anime]!.popularity) {
        best = episode;
      }
    }

    for (final id in _mine.keys) {
      if (_anime[id]?.next case final next?) offer(AiringEpisode(anime: id, number: next.number, at: next.at));
    }
    for (final MapEntry(key: (scope, _), value: span) in _spans.entries) {
      if (scope == CalendarScope.mine) span.episodes.values.forEach(offer);
    }
    final found = best;
    return found == null ? null : airingsOf([found], animeOf: (id) => _anime[id], clock: clock).single;
  }

  /// Anime on the calendar with nothing until [after]: seasons and films that
  /// were announced, and series that take a break. The soonest first.
  List<CalendarAnime> comingAfter(DateTime after) {
    RoughDate dateOf(CalendarAnime anime) {
      final next = anime.next?.at;
      if (next == null) return anime.start ?? const RoughDate(9999);
      final day = CalendarClock.japan.dayOf(next);
      return RoughDate(day.year, day.month, day.day);
    }

    return [
      for (final id in _mine.keys)
        if (_anime[id] case final anime? when !anime.isOver)
          if (switch ((anime.next, anime.state)) {
            (final next?, _) => !next.at.isBefore(after),
            (null, AnimeState.upcoming) => anime.start?.exact?.isBefore(after) != true,
            _ => false,
          })
            anime,
    ]..sort((a, b) {
      final byDate = dateOf(a).compareTo(dateOf(b));
      return byDate != 0 ? byDate : b.popularity.compareTo(a.popularity);
    });
  }

  /// Anime on the server with an episode from [from] until [to] that are not
  /// on the calendar yet, the best known first.
  List<Airing> onServerToo(DateTime from, DateTime to, CalendarClock clock) {
    final seen = <String>{};
    return [
      for (final airing in between(CalendarScope.everything, from, to, clock))
        if (!follows(airing.anime))
          if (titleOnServer(airing.anime)?.id case final id? when seen.add(id)) airing,
    ]..sort((a, b) => b.anime.popularity.compareTo(a.anime.popularity));
  }

  /// [anime] as an entry of the watchlist. One that is on the calendar answers
  /// with the title that brought it there.
  WatchlistEntry entryOf(CalendarAnime anime) => _mine[anime.id] ?? _entries[anime.id] ?? anime.toEntry();

  bool follows(CalendarAnime anime) => _list.contains(entryOf(anime));

  /// Puts [anime] on the calendar by way of the watchlist, or takes it off.
  void setFollowed(CalendarAnime anime, {required bool followed}) {
    final entry = entryOf(anime);
    followed ? _list.addAll([_entries[anime.id] ?? anime.toEntry()]) : _list.remove(entry);
  }

  LibraryTitle? titleOnServer(CalendarAnime anime) => _library?.find(entryOf(anime));

  /// The file of [airing] on the server; null while it is not there.
  ///
  /// Goes by the day it was first shown. Databases number the seasons of anime
  /// each in their own way, but they agree on the date.
  String? episodeOnServer(Airing airing) {
    final title = titleOnServer(airing.anime);
    if (title == null) return null;
    if (title.kind == MediaKind.movie) return title.id;
    final held = _held[title.id]?.episodes ?? const [];
    final near = [
      for (final episode in held)
        // Past midnight still counts as the evening before to some.
        if (episode.aired case final aired? when aired.difference(airing.dayInJapan).inDays.abs() <= 1) episode,
    ];
    return near.length < airing.numbers.length ? null : near.firstOrNull?.id;
  }

  // ---------- Asking ----------

  Iterable<DateTime> _spansOf(CalendarScope scope, DateTime from, DateTime to) sync* {
    switch (scope) {
      // A handful of anime: a month of them is one answer.
      case CalendarScope.mine:
        for (var month = monthOf(from); month.isBefore(to); month = DateTime.utc(month.year, month.month + 1)) {
          yield month;
        }
      case CalendarScope.everything:
        for (var week = weekOf(from); week.isBefore(to); week = DateTime.utc(week.year, week.month, week.day + 7)) {
          yield week;
        }
    }
  }

  static DateTime _endOf(CalendarScope scope, DateTime start) => switch (scope) {
    CalendarScope.mine => DateTime.utc(start.year, start.month + 1),
    CalendarScope.everything => DateTime.utc(start.year, start.month, start.day + 7),
  };

  /// Gets what a page about the days from [from] until [to] needs, where it is
  /// not there or may have changed.
  Future<void> show(CalendarScope scope, DateTime from, DateTime to, {bool again = false}) async {
    _shown = (scope: scope, from: from, to: to);
    _opened = true;
    await _restore();
    if (again) {
      _found = false;
      _askedAt.clear();
      _unknownNames.clear();
      _held.clear();
    }
    await _work(() async {
      if (scope == CalendarScope.mine) await _find(again: again);
      await _load(scope, from, to, again: again);
    });
    if (isDisposed) return;
    await _lookOnServer(scope, from, to);
    unawaited(_save());
  }

  /// Gets every anime of these days, for [onServerToo]. Nothing is missing
  /// from the page without it, so nobody is told when it does not work.
  Future<void> suggest(DateTime from, DateTime to) async {
    if (isDisposed || _failed) return;
    try {
      await _load(CalendarScope.everything, from, to);
    } catch (error) {
      appLogger.d('Release calendar: nothing to suggest', error: error);
    }
    _tell();
  }

  Future<void> _work(Future<void> Function() work) async {
    _busy++;
    _tellSoon();
    try {
      await work();
      _failed = false;
    } catch (error, stackTrace) {
      _failed = true;
      appLogger.w('Release calendar: no answer', error: error, stackTrace: stackTrace);
    } finally {
      _busy--;
      _tell();
    }
  }

  Future<void> _load(CalendarScope scope, DateTime from, DateTime to, {bool again = false}) =>
      Future.wait([for (final start in _spansOf(scope, from, to)) _loadSpan(scope, start, again: again)]);

  Future<void> _loadSpan(CalendarScope scope, DateTime start, {bool again = false}) =>
      _loading.run((scope, start), () async {
        final span = _spans[(scope, start)] ??= _Span();
        final now = _now();
        final end = _endOf(scope, start);
        final isPast = end.add(_margin).isBefore(now);
        final asked = span.at;
        final isStale = asked == null || again || now.difference(asked).abs() >= (isPast ? _goodForPast : _goodFor);
        List<int>? ids;
        if (scope == CalendarScope.mine) {
          ids = [
            for (final id in _mine.keys)
              if (isStale || !span.asked.contains(id)) id,
          ];
          if (ids.isEmpty) {
            if (isStale) {
              span.episodes.clear();
              span.at = now;
            }
            return;
          }
        } else if (!isStale) {
          return;
        }
        final found = await _source.between(
          startInJapan(start).subtract(_margin),
          startInJapan(end).add(_margin),
          ids: ids,
        );
        if (isDisposed) return;
        found.anime.forEach(_learn);
        // An episode that was put off must not stay on its old day as well.
        if (isStale) span.episodes.clear();
        span.addAll(found.episodes);
        if (ids != null) span.asked.addAll(ids);
        span.at = now;
        if (scope == CalendarScope.everything) await _recognise(found.anime);
        _tellSoon();
      });

  void _learn(CalendarAnime anime) => _anime[anime.id] = anime.filledFrom(_anime[anime.id]);

  /// Finds out how the databases of films and series call these, to tell
  /// which are on the server and on the watchlist.
  Future<void> _recognise(List<CalendarAnime> anime) async {
    for (final each in anime) {
      if (_entries.containsKey(each.id)) continue;
      try {
        _entries[each.id] = await withDatabaseIds(each.toEntry(), _mappings.lookupByMal);
      } catch (error) {
        appLogger.d('Release calendar: no ids for ${each.title}', error: error);
        return;
      }
    }
  }

  // ---------- Which anime are on the watchlist ----------

  void _listChanged() {
    if (!_opened) return;
    _found = false;
    _revision++;
    // Gone from the list means gone from the page at once.
    _mine = {
      for (final MapEntry(key: id, value: entry) in _mine.entries)
        if (_list.contains(entry)) id: entry,
    };
    _tellSoon();
    _changes?.cancel();
    _changes = Timer(const Duration(milliseconds: 300), () {
      final shown = _shown;
      if (shown != null && !isDisposed) unawaited(show(shown.scope, shown.from, shown.to));
    });
  }

  Future<void> _find({bool again = false}) {
    if (_found && !again) return Future.value();
    _findAgain = true;
    return _finding.run(() async {
      // The list may change while it is being gone through.
      while (_findAgain && !isDisposed) {
        _findAgain = false;
        await _findMine();
      }
    });
  }

  Future<void> _findMine() async {
    final revision = _revision;
    final entries = _list.entries;
    _library = await _titles.load() ?? _library;
    final mine = <int, WatchlistEntry>{};
    final malIds = <int, WatchlistEntry>{};
    final names = <String, WatchlistEntry>{};
    for (final entry in entries) {
      final (:ids, mal: ownMal) = await _numbersOf(entry);
      for (final id in ids) {
        mine.putIfAbsent(id, () => entry);
      }
      for (final id in ownMal) {
        if (_byMal[id] case final known?) {
          mine.putIfAbsent(known, () => entry);
        } else {
          malIds.putIfAbsent(id, () => entry);
        }
      }
      if (ids.isEmpty && ownMal.isEmpty && entry.anime) {
        if (_byName[entry.titleKey] case final known?) {
          mine.putIfAbsent(known, () => entry);
        } else if (!_unknownNames.contains(entry.titleKey)) {
          names[entry.titleKey] = entry;
        }
      }
    }
    // What is known without asking can be shown while the rest is looked for.
    _mine = {
      ...mine,
      for (final MapEntry(:key, :value) in _mine.entries)
        if (_list.contains(value)) key: value,
    };
    _tellSoon();

    if (malIds.isNotEmpty) {
      for (final anime in await _source.about(malIds: malIds.keys.toList())) {
        _keep(anime);
        if (anime.mal case final mal? when malIds.containsKey(mal)) {
          _byMal[mal] = anime.id;
          mine.putIfAbsent(anime.id, () => malIds[mal]!);
        }
      }
    }
    for (final MapEntry(key: name, value: entry) in names.entries.take(_mostNames)) {
      final found = await _source.named(entry.title, year: entry.year, movie: entry.kind == MediaKind.movie);
      if (found == null) {
        _unknownNames.add(name);
      } else {
        _learn(found);
        _byName[name] = found.id;
        mine.putIfAbsent(found.id, () => entry);
      }
    }

    // What is on or still to come, first: that is what the calendar is for.
    final unsure = [
      for (final id in mine.keys)
        if (_isDue(id)) id,
    ];
    if (unsure.isNotEmpty) {
      (await _source.about(ids: unsure, runningOnly: true)).forEach(_keep);
      if (isDisposed) return;
      _mine = {...mine};
      _tellSoon();
      await _loadShown();
    }
    await _followSequels(mine);
    if (isDisposed) return;
    final isSame = revision == _revision;
    _mine = isSame
        ? mine
        : {
            for (final MapEntry(:key, :value) in mine.entries)
              if (_list.contains(value)) key: value,
          };
    _found = isSame;
    _tellSoon();
  }

  void _keep(CalendarAnime anime) {
    _learn(anime);
    _askedAt[anime.id] = _now();
  }

  bool _isDue(int id) {
    final anime = _anime[id];
    final at = _askedAt[id];
    if (anime?.sequels == null || at == null) return true;
    if (anime!.next case final next? when next.at.isBefore(_now())) return true;
    return _now().difference(at).abs() >= (anime.isOver ? _goodForOver : _goodForRunning);
  }

  /// Shows what was found so far on the page that is open.
  Future<void> _loadShown() async {
    final shown = _shown;
    if (shown == null || shown.scope != CalendarScope.mine) return;
    await _load(shown.scope, shown.from, shown.to);
  }

  /// Adds the seasons that continue a series on the list. Sites for anime have
  /// each of them as a title of its own, and a new one is on no other list yet.
  Future<void> _followSequels(Map<int, WatchlistEntry> mine) async {
    var open = [
      for (final MapEntry(key: id, value: entry) in mine.entries)
        if (entry.kind == MediaKind.show) id,
    ];
    final films = [
      for (final MapEntry(key: id, value: entry) in mine.entries)
        if (entry.kind != MediaKind.show && _isDue(id)) id,
    ];
    for (var step = 0; open.isNotEmpty && step < _mostSequels && !isDisposed; step++) {
      final due = [...open.where(_isDue), if (step == 0) ...films];
      // A list of hundreds takes minutes the first time. What was answered is
      // kept on the way, so that closing the app does not lose it.
      for (var start = 0; start < due.length && !isDisposed; start += _keepEvery) {
        (await _source.about(ids: due.skip(start).take(_keepEvery).toList())).forEach(_keep);
        if (start + _keepEvery < due.length) unawaited(_save());
      }
      open = [
        for (final id in open)
          for (final sequel in _anime[id]?.sequels ?? const <int>[])
            if (!mine.containsKey(sequel))
              () {
                mine[sequel] = mine[id]!;
                return sequel;
              }(),
      ];
    }
  }

  /// The numbers [entry] has at AniList, those of its other seasons included,
  /// and the ones at MyAnimeList that no AniList number is known for.
  Future<({Set<int> ids, Set<int> mal})> _numbersOf(WatchlistEntry entry) async {
    final movie = entry.kind == MediaKind.movie;
    final numbers = entry.ids.mergedWith(_library?.find(entry)?.ids ?? const CatalogItemIds());
    final ids = <int>{?numbers.anilist};
    final mal = <int>{};
    void take(FribbMappingRow row) {
      if (row.anilistId case final id?) {
        ids.add(id);
      } else if (row.malId case final id?) {
        mal.add(id);
      }
    }

    try {
      final own = numbers.mal == null ? null : await _mappings.lookupByMal(numbers.mal!);
      if (own != null) take(own);
      final rows = await _mappings.lookup(
        movie: movie,
        tvdbId: movie ? null : numbers.tvdb ?? own?.tvdbId,
        tmdbId: numbers.tmdb ?? own?.tmdbIdFor(movie: movie),
        imdbId: numbers.imdb,
      );
      rows.where((row) => !movie || row.isMovie).forEach(take);
    } catch (error) {
      appLogger.d('Release calendar: the list of numbers is not there', error: error);
    }
    if (ids.isEmpty && numbers.mal != null) mal.add(numbers.mal!);
    return (ids: ids, mal: mal);
  }

  // ---------- What the server has ----------

  Future<void> _lookOnServer(CalendarScope scope, DateTime from, DateTime to) async {
    try {
      _library = await _titles.load() ?? _library;
      final server = _server();
      final now = _now();
      if (server == null) return;
      final series = {
        for (final airing in between(scope, from, to, CalendarClock.japan))
          if (airing.isOut(now))
            if (titleOnServer(airing.anime) case final title? when title.kind == MediaKind.show)
              if (_held[title.id] == null || now.difference(_held[title.id]!.at).abs() >= _goodFor) title.id,
      };
      await Future.wait([
        for (final id in series)
          server.fetchEpisodesOf(id).then((episodes) => _held[id] = (episodes: episodes, at: now)),
      ]);
    } catch (error, stackTrace) {
      appLogger.d('Release calendar: the server could not be asked', error: error, stackTrace: stackTrace);
    }
    _tell();
  }

  // ---------- Telling the page ----------

  Timer? _telling;

  void _tell() {
    _telling?.cancel();
    _telling = null;
    safeNotifyListeners();
  }

  void _tellSoon() {
    if (!isDisposed) _telling ??= Timer(const Duration(milliseconds: 60), _tell);
  }

  // ---------- Keeping it on the device ----------

  static Future<Directory> _folder() => getApplicationSupportDirectory();

  Future<File> _file() async {
    final name = profileId.replaceAll(RegExp('[^A-Za-z0-9_-]'), '_');
    return File(p.join((await _folder()).path, '$_filePrefix$name.json'));
  }

  Future<void> _restore() => _restoring.run(() async {
    if (_restored) return;
    try {
      final file = await _file();
      if (await file.exists()) _read(jsonDecode(await file.readAsString()));
    } catch (error, stackTrace) {
      appLogger.w('Release calendar: could not be read', error: error, stackTrace: stackTrace);
    }
    _restored = true;
    _tell();
  });

  void _read(Object? json) {
    if (json is! Map<String, dynamic> || json['format'] != _format) return;
    for (final row in json['anime'] as List) {
      if (CalendarAnime.fromJson((row as Map)['a']) case final anime?) {
        _anime.putIfAbsent(anime.id, () => anime);
        if (row['at'] case final int at) _askedAt[anime.id] = DateTime.fromMillisecondsSinceEpoch(at);
        if (WatchlistEntry.fromJson(row['w']) case final entry? when _list.contains(entry)) _mine[anime.id] = entry;
      }
    }
    for (final row in json['months'] as List) {
      if (row case {
        'm': final int month,
        'at': final int at,
        'e': final List<dynamic> episodes,
        'i': final List<dynamic> ids,
      }) {
        final start = DateTime.fromMillisecondsSinceEpoch(month, isUtc: true);
        _spans[(CalendarScope.mine, start)] = _Span()
          ..at = DateTime.fromMillisecondsSinceEpoch(at)
          ..asked.addAll(ids.whereType<int>())
          ..addAll(episodes.map(AiringEpisode.fromJson).nonNulls);
      }
    }
    for (final MapEntry(:key, :value) in (json['mal'] as Map<String, dynamic>).entries) {
      if (int.tryParse(key) case final mal? when value is int) _byMal[mal] = value;
    }
    for (final MapEntry(:key, :value) in (json['names'] as Map<String, dynamic>).entries) {
      if (value is int) _byName[key] = value;
    }
  }

  Future<void> _save() async {
    if (!isReady || isDisposed) return;
    final now = _now();
    final json = {
      'format': _format,
      'anime': [
        for (final MapEntry(key: id, value: entry) in _mine.entries)
          if (_anime[id] case final anime?) {'a': anime, 'at': ?_askedAt[id]?.millisecondsSinceEpoch, 'w': entry},
      ],
      'months': [
        for (final MapEntry(key: (scope, start), value: span) in _spans.entries)
          if (scope == CalendarScope.mine && span.at != null)
            // Further away than this is only worth a moment's look.
            if (start.difference(now).inDays.abs() <= 70)
              {
                'm': start.millisecondsSinceEpoch,
                'at': span.at!.millisecondsSinceEpoch,
                'i': [...span.asked],
                'e': [...span.episodes.values],
              },
      ],
      'mal': {for (final MapEntry(:key, :value) in _byMal.entries) '$key': value},
      'names': _byName,
    };
    try {
      final file = await _file();
      // Through a second file, or closing the app now could leave half of one.
      final draft = File('${file.path}.${math.Random().nextInt(1 << 30)}.new');
      await draft.writeAsString(jsonEncode(json));
      await draft.rename(file.path);
    } catch (error, stackTrace) {
      appLogger.w('Release calendar: could not be kept', error: error, stackTrace: stackTrace);
    }
  }

  /// Drops what is kept on this device, as on signing out.
  static Future<void> forgetAll() async {
    try {
      await for (final file in (await _folder()).list()) {
        if (file is File && p.basename(file.path).startsWith(_filePrefix)) await file.delete();
      }
    } catch (error) {
      appLogger.d('Release calendar: nothing to forget', error: error);
    }
  }

  @override
  void dispose() {
    _list.removeListener(_listChanged);
    _changes?.cancel();
    _telling?.cancel();
    super.dispose();
  }
}
