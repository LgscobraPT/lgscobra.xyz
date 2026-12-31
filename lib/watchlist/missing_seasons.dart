import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../media/media_kind.dart';
import '../mixins/disposable_change_notifier_mixin.dart';
import '../models/catalog/catalog_item.dart';
import '../services/seerr/seerr_exceptions.dart';
import '../services/settings_service.dart';
import '../services/trackers/future_coalescer.dart';
import '../utils/app_logger.dart';
import '../utils/title_match_candidates.dart';
import 'library_titles.dart';
import 'request_desk.dart';
import 'season_gaps.dart';
import 'watchlist_entry.dart';

/// A series on the server that has seasons missing.
class GappedSeries {
  GappedSeries({required this.tmdb, required this.title, required this.listing, required this.seasons});

  final int tmdb;
  final LibraryTitle title;
  final SeriesListing listing;
  final List<ShelfSeason> seasons;

  String get name => title.names.first;

  Iterable<ShelfSeason> _having(SeasonStanding standing) => seasons.where((season) => season.standing == standing);

  late final List<ShelfSeason> missing = [..._having(SeasonStanding.missing)];
  late final List<ShelfSeason> asked = [..._having(SeasonStanding.asked)];
  late final List<ShelfSeason> failed = [..._having(SeasonStanding.failed)];

  bool get isComplete => missing.isEmpty && asked.isEmpty && failed.isEmpty;

  int get episodes => missing.fold(0, (sum, season) => sum + season.out);
}

/// How asking for seasons went.
class AskOutcome {
  int series = 0;
  int seasons = 0;
  final List<GappedSeries> turnedDown = [];

  /// The account may not ask for more for now.
  bool limited = false;
  bool stopped = false;
}

/// Seasons that are about to be asked for. They wait for a moment, in which
/// they can be taken back.
class SeasonAsk {
  SeasonAsk._(this.series, this.patience) : madeAt = DateTime.now();

  final List<GappedSeries> series;
  final Duration patience;
  final DateTime madeAt;

  Timer? _timer;
  bool _stopped = false;
  int _done = 0;
  final Completer<AskOutcome?> _answer = Completer();

  /// Series that had their turn.
  int get done => _done;
  bool get isWaiting => _timer != null;

  /// Null when it was taken back.
  Future<AskOutcome?> get outcome => _answer.future;

  int get seasons => series.fold(0, (sum, each) => sum + each.missing.length);
}

/// Finds the series on the server that have seasons missing, and asks for
/// those seasons.
///
/// The server says which episodes it has, in one answer. Which seasons there
/// are is a question to the request page for every series, so that is kept on
/// the device and only asked again when it may have changed.
class MissingSeasons extends ChangeNotifier with DisposableChangeNotifierMixin {
  MissingSeasons({
    required this._desk,
    required this._titles,
    required this._server,
    required this._account,
    this._now = DateTime.now,
  });

  static const patience = Duration(seconds: 5);
  static const patienceForAll = Duration(seconds: 8);

  static const _hands = 6;
  static const _quietHands = 2;
  static const _failuresInARow = 5;
  static const _refusalsInARow = 3;
  static const _format = 1;
  static const _fileName = 'missing-seasons.json';

  /// How long an answer is good for: of a series with something missing, of
  /// one that may get another season, and of one that is over.
  static const _goodForGaps = Duration(minutes: 10);
  static const _goodForRunning = Duration(days: 1);
  static const _goodForOver = Duration(days: 14);

  /// How often to look without being asked to.
  static const _lookEvery = Duration(hours: 12);

  final RequestDesk _desk;
  final ServerTitles _titles;
  final OwnedEpisodesSource? Function() _server;

  /// Whose library it is.
  final String? Function() _account;
  final DateTime Function() _now;

  final Map<int, ({SeriesListing listing, DateTime at})> _listings = {};

  /// The numbers at TMDB of series that the server has no such number for.
  final Map<String, int> _recognised = {};
  Map<int, ({LibraryTitle title, Map<int, int> owned})> _library = {};
  final Set<int> _justAsked = {};

  final FutureCoalescer<void> _opening = FutureCoalescer();
  final FutureCoalescer<void> _looking = FutureCoalescer();
  Completer<void> _hurry = Completer();
  bool _opened = false;
  Timer? _tell;

  bool _checking = false;
  bool _failed = false;
  int _checked = 0;
  int _total = 0;
  DateTime? _checkedAt;
  List<GappedSeries>? _series;
  List<String> _unknown = const [];

  bool get checking => _checking;

  /// The last look did not get to its end.
  bool get failed => _failed;
  int get checked => _checked;
  int get total => _total;

  /// When it last looked through all series; null when it never has.
  DateTime? get checkedAt => _checkedAt;

  /// Names of series nobody could tell the seasons of.
  List<String> get unknown => _unknown;

  /// Series with at least one season that is missing, or that is missing and
  /// was asked for, by name.
  List<GappedSeries> get series => _series ??= _compare();

  /// Those with something to ask for that nobody has left out.
  List<GappedSeries> get wanted => [
    for (final each in series)
      if (each.missing.isNotEmpty && !isLeftOut(each)) each,
  ];

  int get completeCount => _library.keys.where((tmdb) => _listings.containsKey(tmdb)).length - series.length;

  bool isJustAsked(GappedSeries series) => _justAsked.contains(series.tmdb);

  bool get canAsk => _desk.source?.canRequest(MediaKind.show) ?? false;

  /// Only for whoever does not need to have it approved: from anyone else it
  /// would be a pile of requests for the owner of the server to go through.
  bool get canAskForAll => canAsk && (_desk.source?.approvesOwnShows ?? false);

  List<GappedSeries> _compare() {
    final now = _now();
    return [
      for (final MapEntry(key: tmdb, value: (:title, :owned)) in _library.entries)
        if (_listings[tmdb]?.listing case final listing? when !listing.isBlocked)
          GappedSeries(
            tmdb: tmdb,
            title: title,
            listing: listing,
            seasons: shelve(listing, owned, now: now),
          ),
    ].where((series) => !series.isComplete).toList()..sort((a, b) => _byName(a.name, b.name));
  }

  static int _byName(String a, String b) => a.toLowerCase().compareTo(b.toLowerCase());

  void _changed() {
    _series = null;
    safeNotifyListeners();
  }

  /// Answers come in many at a time; the page follows a few times a second.
  void _changedSoon() => _tell ??= Timer(const Duration(milliseconds: 200), () {
    _tell = null;
    _changed();
  });

  // ---------- Looking ----------

  /// Brings back what the last look found.
  Future<void> restore() => _opening.run(() async {
    if (_opened) return;
    try {
      final file = await _file();
      if (await file.exists()) _read(jsonDecode(await file.readAsString()));
    } catch (error, stackTrace) {
      appLogger.w('Missing seasons: could not be read', error: error, stackTrace: stackTrace);
    }
    _opened = true;
    if (!isDisposed) _changed();
  });

  /// Forgets that series were asked for a moment ago, so that they move to
  /// those that are on their way.
  void settle() {
    if (_justAsked.isEmpty) return;
    _justAsked.clear();
    safeNotifyListeners();
  }

  /// Looks, but only when that was not done for hours, and without hurry.
  Future<void> lookNowAndThen() async {
    await restore();
    final last = _checkedAt;
    if (last != null && _now().difference(last).abs() < _lookEvery) return;
    await check(quietly: true);
  }

  /// Looks through every series on the server. [again] also asks about those
  /// where nothing should have changed.
  Future<void> check({bool again = false, bool quietly = false}) {
    if (!quietly && !_hurry.isCompleted) _hurry.complete();
    return _looking.run(() async {
      if (quietly) _hurry = Completer();
      _checking = true;
      _failed = false;
      _checked = 0;
      _total = 0;
      safeNotifyListeners();
      try {
        await restore();
        await _look(again: again);
        _checkedAt = _now();
        await _save();
      } catch (error, stackTrace) {
        _failed = true;
        appLogger.w('Missing seasons: could not look', error: error, stackTrace: stackTrace);
      } finally {
        _checking = false;
        _tell?.cancel();
        _tell = null;
        if (!isDisposed) _changed();
      }
    });
  }

  Future<void> _look({required bool again}) async {
    final server = _server();
    if (server == null || !_desk.isConnected) throw StateError('Not connected');
    final (titles, owned) = await (_titles.load(again: again), server.fetchOwnedEpisodes()).wait;
    if (titles == null) throw StateError('The titles on the server could not be listed');
    // Without an episode of its own a series is only a name.
    final shows = [
      for (final show in titles.shows)
        if (owned[show.id] case final episodes? when OwnedEpisodes.count([(name: '', episodes: episodes)]).isNotEmpty)
          show,
    ]..sort((a, b) => _byName(a.names.first, b.names.first));

    final unknown = <String>[];
    await _each(
      [
        for (final show in shows)
          if (show.ids.tmdb == null && !_recognised.containsKey(show.id)) show,
      ],
      (show) async {
        final found = await _desk.lookUp(
          WatchlistEntry(
            kind: MediaKind.show,
            title: show.names.first,
            year: show.year,
            ids: show.ids,
            // Anime is often kept as one series for each season.
            anime: stripSeasonSuffix(show.names.first) != null,
          ),
        );
        if (found?.ids.tmdb case final tmdb?) {
          _recognised[show.id] = tmdb;
        } else {
          unknown.add(show.names.first);
        }
      },
    );

    final copies = <int, List<LibraryTitle>>{};
    for (final show in shows) {
      if (show.ids.tmdb ?? _recognised[show.id] case final tmdb?) (copies[tmdb] ??= []).add(show);
    }
    if (isDisposed) return;
    _library = {
      for (final MapEntry(key: tmdb, value: shows) in copies.entries)
        tmdb: (
          title: shows.first,
          owned: OwnedEpisodes.count([for (final show in shows) (name: show.names.first, episodes: owned[show.id]!)]),
        ),
    };
    _listings.removeWhere((tmdb, _) => !_library.containsKey(tmdb));
    _total = _library.length;
    _changed();

    var failures = 0;
    await _each(_library.keys.toList(), (tmdb) async {
      if (again || _isDue(tmdb)) {
        try {
          _listings[tmdb] = (listing: await _desk.seasonsOf(tmdb), at: _now());
          failures = 0;
        } catch (error) {
          appLogger.d('Missing seasons: no answer about $tmdb', error: error);
          if (!_listings.containsKey(tmdb)) unknown.add(_library[tmdb]!.title.names.first);
          // One may be unknown; several one after the other mean nobody is there.
          if (++failures >= _failuresInARow) rethrow;
        }
      }
      _checked++;
      _changedSoon();
    });
    _unknown = unknown..sort(_byName);
  }

  bool _isDue(int tmdb) {
    final known = _listings[tmdb];
    if (known == null) return true;
    final seasons = shelve(known.listing, _library[tmdb]!.owned, now: _now());
    final gaps = seasons.any(
      (season) => switch (season.standing) {
        SeasonStanding.missing || SeasonStanding.asked || SeasonStanding.failed => true,
        SeasonStanding.onServer || SeasonStanding.partly || SeasonStanding.coming => false,
      },
    );
    final goodFor = gaps
        ? _goodForGaps
        : known.listing.isOver
        ? _goodForOver
        : _goodForRunning;
    return _now().difference(known.at).abs() >= goodFor;
  }

  /// Goes through [items] a few at a time; without hurry by fewer hands.
  Future<void> _each<T>(List<T> items, Future<void> Function(T item) work) async {
    final queue = Queue.of(items);
    final done = Completer<void>();
    Future<void> hand(int index) async {
      if (index >= _quietHands) await Future.any([_hurry.future, done.future]);
      while (queue.isNotEmpty && !isDisposed) {
        await work(queue.removeFirst());
      }
      if (!done.isCompleted) done.complete();
    }

    try {
      await Future.wait([for (var index = 0; index < _hands; index++) hand(index)], eagerError: true);
    } finally {
      queue.clear();
      if (!done.isCompleted) done.complete();
    }
  }

  // ---------- Leaving series out ----------

  Set<String> get _leftOut => (SettingsService.instanceOrNull?.read(SettingsService.seriesLeftOut) ?? const []).toSet();

  bool isLeftOut(GappedSeries series) => _leftOut.contains('${series.tmdb}');

  void leaveOut(GappedSeries series, {required bool leftOut}) {
    final now = _leftOut;
    leftOut ? now.add('${series.tmdb}') : now.remove('${series.tmdb}');
    unawaited(SettingsService.instance.write(SettingsService.seriesLeftOut, now.toList()));
    if (askOf(series) case final ask? when leftOut && ask.isWaiting && ask.series.length == 1) takeBack(ask);
    safeNotifyListeners();
  }

  // ---------- Asking ----------

  final List<SeasonAsk> _asks = [];
  Future<void> _lastAsk = Future.value();

  /// The one that is going to ask for the missing seasons of [series].
  SeasonAsk? askOf(GappedSeries series) =>
      _asks.where((ask) => ask.series.any((each) => each.tmdb == series.tmdb)).firstOrNull;

  /// Everything that is missing, while it is being asked for.
  SeasonAsk? get askForAll => _all != null && _asks.contains(_all) ? _all : null;
  SeasonAsk? _all;

  /// Asks for every missing season of [series] in a moment.
  SeasonAsk ask(GappedSeries series) => _begin([series], patience);

  /// Asks for everything that is missing, but for what was left out.
  SeasonAsk? everything() {
    final all = [
      for (final each in wanted)
        if (askOf(each) == null) each,
    ];
    return all.isEmpty || !canAskForAll ? null : _all = _begin(all, patienceForAll);
  }

  SeasonAsk _begin(List<GappedSeries> series, Duration patience) {
    final ask = SeasonAsk._(series, patience);
    ask._timer = Timer(patience, () => _send(ask));
    _asks.add(ask);
    safeNotifyListeners();
    return ask;
  }

  /// Nothing was asked for yet, and nothing will be.
  void takeBack(SeasonAsk ask) {
    if (!ask.isWaiting) return;
    ask._timer?.cancel();
    ask._timer = null;
    _asks.remove(ask);
    ask._answer.complete(null);
    safeNotifyListeners();
  }

  /// Leaves the rest be. What was asked for until then stays asked for.
  void stop(SeasonAsk ask) {
    ask._stopped = true;
    safeNotifyListeners();
  }

  /// Whoever leaves the app right after asking still meant it.
  void sendWaiting() {
    for (final ask in [..._asks]) {
      if (ask.isWaiting) _send(ask);
    }
  }

  void _send(SeasonAsk ask) {
    ask._timer?.cancel();
    ask._timer = null;
    safeNotifyListeners();
    // One after the other: each may be passed on to the downloads right away.
    _lastAsk = _lastAsk.then((_) => _sendNow(ask));
  }

  Future<void> _sendNow(SeasonAsk ask) async {
    final outcome = AskOutcome();
    var refusals = 0;
    for (final series in ask.series) {
      if (ask._stopped || isDisposed) {
        outcome.stopped = true;
        break;
      }
      final numbers = [for (final season in series.missing) season.number];
      try {
        await _desk.ask(
          WatchlistEntry(
            kind: MediaKind.show,
            title: series.name,
            year: series.title.year,
            ids: CatalogItemIds(tmdb: series.tmdb),
          ),
          seasons: numbers,
        );
        refusals = 0;
        outcome.series++;
        outcome.seasons += numbers.length;
        _markAsked(series.tmdb, numbers);
      } catch (error, stackTrace) {
        appLogger.w('Missing seasons: ${series.name} was turned down', error: error, stackTrace: stackTrace);
        if (_isLimit(error)) {
          outcome.limited = true;
          break;
        }
        // Somebody else may have asked for it in the meantime.
        if (await _isStillMissing(series)) {
          outcome.turnedDown.add(series);
          if (++refusals >= _refusalsInARow) break;
        } else {
          _justAsked.add(series.tmdb);
        }
      }
      ask._done++;
      if (!isDisposed) _changed();
    }
    _asks.remove(ask);
    if (!isDisposed) {
      _changed();
      unawaited(_save());
    }
    ask._answer.complete(outcome);
  }

  /// Jellyseerr has no code for it, only words.
  static bool _isLimit(Object error) =>
      error is SeerrApiException && error.statusCode == 403 && error.message.toLowerCase().contains('quota');

  void _markAsked(int tmdb, List<int> numbers) {
    if (_listings[tmdb] case (:final listing, :final at)) _listings[tmdb] = (listing: listing.asked(numbers), at: at);
    _justAsked.add(tmdb);
  }

  Future<bool> _isStillMissing(GappedSeries series) async {
    try {
      final listing = await _desk.seasonsOf(series.tmdb);
      _listings[series.tmdb] = (listing: listing, at: _now());
      _series = null;
    } catch (_) {
      return true;
    }
    final now = this.series.where((each) => each.tmdb == series.tmdb).firstOrNull;
    return now != null && now.missing.isNotEmpty;
  }

  // ---------- Keeping it on the device ----------

  static Future<File> _file() async => File(p.join((await getApplicationSupportDirectory()).path, _fileName));

  /// Drops what is kept on this device, as on signing out.
  static Future<void> forgetAll() async {
    try {
      final file = await _file();
      if (await file.exists()) await file.delete();
    } catch (error) {
      appLogger.d('Missing seasons: nothing to forget', error: error);
    }
  }

  void _read(Object? json) {
    if (json is! Map<String, dynamic> || json['format'] != _format || json['account'] != _account()) return;
    final library = <int, ({LibraryTitle title, Map<int, int> owned})>{};
    for (final row in json['series'] as List<Object?>) {
      if (row case {
        'tmdb': final int tmdb,
        'id': final String id,
        'name': final String name,
        'owned': final Map<String, Object?> owned,
        'at': final int at,
      }) {
        final listing = SeriesListing.fromJson(row['listing']);
        if (listing == null) continue;
        _listings[tmdb] = (listing: listing, at: DateTime.fromMillisecondsSinceEpoch(at));
        library[tmdb] = (
          title: LibraryTitle(
            id: id,
            kind: MediaKind.show,
            names: [name],
            ids: CatalogItemIds(tmdb: tmdb),
            year: row['year'] as int?,
          ),
          owned: {for (final MapEntry(:key, :value) in owned.entries) int.parse(key): value! as int},
        );
      }
    }
    _library = library;
    for (final MapEntry(:key, :value) in (json['recognised'] as Map<String, dynamic>).entries) {
      if (value is int) _recognised[key] = value;
    }
    _checkedAt = DateTime.fromMillisecondsSinceEpoch(json['checkedAt'] as int);
  }

  Future<void> _save() async {
    final checkedAt = _checkedAt;
    final account = _account();
    if (checkedAt == null || account == null || isDisposed) return;
    final json = {
      'format': _format,
      'account': account,
      'checkedAt': checkedAt.millisecondsSinceEpoch,
      'recognised': _recognised,
      'series': [
        for (final MapEntry(key: tmdb, value: (:title, :owned)) in _library.entries)
          if (_listings[tmdb] case (:final listing, :final at))
            {
              'tmdb': tmdb,
              'id': title.id,
              'name': title.names.first,
              'year': ?title.year,
              'owned': {for (final MapEntry(:key, :value) in owned.entries) '$key': value},
              'at': at.millisecondsSinceEpoch,
              'listing': listing.toJson(),
            },
      ],
    };
    try {
      final file = await _file();
      // Through a second file, or closing the app now could leave half of one.
      final draft = File('${file.path}.new');
      await draft.writeAsString(jsonEncode(json));
      await draft.rename(file.path);
    } catch (error, stackTrace) {
      appLogger.w('Missing seasons: could not be kept', error: error, stackTrace: stackTrace);
    }
  }

  @override
  void dispose() {
    _tell?.cancel();
    if (!_hurry.isCompleted) _hurry.complete();
    for (final ask in _asks) {
      ask._timer?.cancel();
    }
    super.dispose();
  }
}
