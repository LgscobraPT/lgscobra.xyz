import 'dart:async';

import 'package:flutter/foundation.dart';

import '../app_config.dart';
import '../media/media_kind.dart';
import '../media/title_copies.dart';
import '../mixins/disposable_change_notifier_mixin.dart';
import '../models/catalog/catalog_item.dart';
import '../models/catalog/catalog_metadata.dart';
import '../models/seerr/seerr_details.dart';
import '../models/seerr/seerr_media.dart';
import '../models/seerr/seerr_public_settings.dart';
import '../models/seerr/seerr_request.dart';
import '../models/seerr/seerr_session.dart';
import '../providers/seerr_account_provider.dart';
import '../services/catalog/catalog_source.dart';
import '../services/catalog/seerr_catalog_source.dart';
import '../services/jellyfin_client.dart';
import '../services/seerr/seerr_client.dart';
import '../services/trackers/future_coalescer.dart';
import '../utils/app_logger.dart';
import '../utils/title_match_candidates.dart';
import 'pile_choice.dart';
import 'watchlist.dart';
import 'watchlist_entry.dart';

/// Where a title stands between being wanted and being on the server.
enum RequestStanding { open, requested, onServer }

RequestStanding standingOf(CatalogServerState? state) => switch (state) {
  CatalogServerState(availability: CatalogAvailability.available) => RequestStanding.onServer,
  CatalogServerState(
    request: CatalogRequestState.pending || CatalogRequestState.approved || CatalogRequestState.processing,
  ) =>
    RequestStanding.requested,
  _ => RequestStanding.open,
};

/// What [RequestDesk.browse] can be narrowed to.
enum BrowseKind { all, movies, shows, anime, comingMovies, comingShows }

/// A download that is running: how much of it is there, from 0 to 1, and when
/// the rest will be, where that is known.
typedef DownloadProgress = ({double done, DateTime? readyAt});

/// How far something the person asked for has come.
enum RequestProgress { waiting, onItsWay, partlyOnServer, onServer, declined, failed }

/// Something the person asked for.
class TitleRequest {
  const TitleRequest({
    required this.id,
    required this.entry,
    required this.progress,
    this.seasons = const [],
    this.download,
  });

  final int id;

  /// Known by its id alone; [RequestDesk.lookUp] has the name.
  final WatchlistEntry entry;
  final RequestProgress progress;
  final List<int> seasons;

  /// Null while nothing is being downloaded, or nobody can tell.
  final DownloadProgress? download;

  static TitleRequest? of(SeerrRequest request, SeerrProduct product) {
    final media = request.media;
    final tmdb = media?.tmdbId;
    if (media == null || tmdb == null) return null;
    final status = request.is4k ?? false ? media.status4k(product) : media.status(product);
    return TitleRequest(
      id: request.id,
      entry: WatchlistEntry(
        kind: request.isMovie ? MediaKind.movie : MediaKind.show,
        title: '',
        ids: CatalogItemIds(tmdb: tmdb),
      ),
      progress: switch (request.status) {
        _ when status == SeerrMediaStatus.available => RequestProgress.onServer,
        SeerrRequestStatus.completed => RequestProgress.onServer,
        SeerrRequestStatus.pending => RequestProgress.waiting,
        SeerrRequestStatus.declined => RequestProgress.declined,
        SeerrRequestStatus.failed => RequestProgress.failed,
        SeerrRequestStatus.approved when status == SeerrMediaStatus.partiallyAvailable =>
          RequestProgress.partlyOnServer,
        SeerrRequestStatus.approved => RequestProgress.onItsWay,
      },
      seasons: [for (final season in request.seasons ?? const <SeerrRequestSeason>[]) season.seasonNumber]..sort(),
      download: _download(request.is4k ?? false ? media.downloadStatus4k : media.downloadStatus),
    );
  }

  static DownloadProgress? _download(List<SeerrDownload>? files) {
    var size = 0.0;
    var left = 0.0;
    DateTime? readyAt;
    for (final file in files ?? const <SeerrDownload>[]) {
      size += file.size ?? 0;
      left += file.sizeLeft ?? 0;
      final done = DateTime.tryParse(file.estimatedCompletionTime ?? '');
      if (done != null && (readyAt == null || done.isAfter(readyAt))) readyAt = done;
    }
    return size <= 0 ? null : (done: (1 - left / size).clamp(0.0, 1.0), readyAt: readyAt);
  }
}

/// The server's Jellyseerr, as far as wanted titles need it: what a title is,
/// whether someone asked for it, and asking for it.
///
/// Connected with the account the person is signed in with already. Jellyseerr
/// hands out a Quick Connect code and the app, which holds the account's
/// session, approves it; only where that is not supported does it take the
/// password once more ([connectWithPassword]).
class RequestDesk extends ChangeNotifier with DisposableChangeNotifierMixin {
  RequestDesk({required this._account, required this._list, required this._jellyfin, this._url = fixedRequestsUrl}) {
    _account.addListener(_accountChanged);
  }

  static const _atOnce = 4;
  static const _approvalTimeout = Duration(seconds: 15);
  static const _learnDelay = Duration(seconds: 1);

  final SeerrAccountProvider _account;
  final Watchlist _list;
  final JellyfinClient? Function() _jellyfin;
  final String _url;

  SeerrClient? _client;
  SeerrCatalogSource? _source;
  bool _quietFailed = false;
  final FutureCoalescer<bool> _connecting = FutureCoalescer();

  final Map<String, CatalogItem?> _known = {};
  final KeyedFutureCoalescer<String, CatalogItem?> _lookUps = KeyedFutureCoalescer();
  final List<Completer<void>> _waiting = [];
  int _running = 0;

  final Map<WatchlistEntry, CatalogItem> _learned = {};
  Timer? _learnTimer;

  /// Null while not connected.
  SeerrCatalogSource? get source {
    final client = _account.catalogClient;
    if (!identical(client, _client)) {
      _source?.dispose();
      _client = client;
      _source = client == null ? null : SeerrCatalogSource(client);
    }
    return _source;
  }

  bool get isConnected => source != null;

  /// The account name the password belongs to.
  String? get userName => _jellyfin()?.connection.userName;

  void _accountChanged() {
    if (!identical(_client, _account.catalogClient)) {
      _known.clear();
      _lookUps.clear();
    }
    safeNotifyListeners();
  }

  /// Connects without asking the person anything. Tried once until something
  /// about the connection changes.
  Future<bool> connect() => _connecting.run(() async {
    await _account.hydrated;
    if (isConnected) return true;
    final jellyfin = _jellyfin();
    if (_quietFailed || isDisposed || jellyfin == null) return false;
    try {
      final auth = _account.authService;
      final settings = await auth.probe(_url);
      final code = await auth.initiateQuickConnect(_url);
      await jellyfin.approveQuickConnect(code.code);
      final session = await auth.signInWithQuickConnect(
        baseUrl: _url,
        secret: code.secret,
        shouldCancel: () => isDisposed,
        timeout: _approvalTimeout,
      );
      if (session == null) throw TimeoutException('Quick Connect was not confirmed');
      await _adopt(session, settings);
      return isConnected;
    } catch (error, stackTrace) {
      _quietFailed = true;
      appLogger.i('Requests not connected on their own', error: error, stackTrace: stackTrace);
      return false;
    }
  });

  /// Throws what Jellyseerr answers when it turns the password down.
  Future<void> connectWithPassword(String password) async {
    final auth = _account.authService;
    final settings = await auth.probe(_url);
    await _adopt(await auth.signInWithJellyfin(baseUrl: _url, username: userName ?? '', password: password), settings);
  }

  Future<void> _adopt(SeerrSession session, SeerrPublicSettings settings) async {
    if (isDisposed) return;
    await _account.adoptSession(session.copyWith(instanceLabel: settings.instanceLabel, product: settings.product));
  }

  static String _key(WatchlistEntry entry) =>
      entry.ids.tmdb == null ? entry.titleKey : '${entry.kind.id}/tmdb:${entry.ids.tmdb}';

  /// What a finished [lookUp] found, without asking again.
  CatalogItem? known(WatchlistEntry entry) => _known[_key(entry)];

  /// What Jellyseerr knows about [entry]: its picture, whether it was asked
  /// for. Null when it knows no such title or cannot be reached.
  Future<CatalogItem?> lookUp(WatchlistEntry entry, {bool again = false}) {
    final key = _key(entry);
    if (!again && _known.containsKey(key)) return Future.value(_known[key]);
    return _lookUps.run(key, () async {
      final source = this.source;
      if (source == null) return null;
      if (_running >= _atOnce) {
        final turn = Completer<void>();
        _waiting.add(turn);
        await turn.future;
      }
      _running++;
      try {
        final found = await _find(source, entry);
        if (isDisposed || !identical(source, this.source)) return null;
        _known[key] = found;
        if (found != null) {
          final title = WatchlistEntry.fromCatalogItem(found);
          _known[_key(title)] = found;
          _learn(entry, found);
        }
        safeNotifyListeners();
        return found;
      } catch (error) {
        appLogger.d('Requests: ${entry.title} could not be looked up', error: error);
        return null;
      } finally {
        _running--;
        if (_waiting.isNotEmpty) _waiting.removeAt(0).complete();
      }
    });
  }

  Future<CatalogItem?> _find(SeerrCatalogSource source, WatchlistEntry entry) async {
    if (entry.ids.tmdb case final tmdb?) return source.fetchTitle(entry.kind, tmdb);
    for (final id in [if (entry.ids.imdb case final id?) 'imdb:$id', if (entry.ids.tvdb case final id?) 'tvdb:$id']) {
      final found = (await source.search(id)).where((item) => item.kind == entry.kind).firstOrNull;
      if (found != null) return found;
    }
    final sequel = entry.anime && entry.kind == MediaKind.show ? stripSeasonSuffix(entry.title) : null;
    final title = sequel ?? entry.title;
    final year = sequel == null ? entry.year : null;
    return (await source.search(title)).where((item) {
      if (item.kind != entry.kind) return false;
      if (year != null && item.year != null && (year - item.year!).abs() > 1) return false;
      final wanted = foldTitle(title);
      return wanted == foldTitle(item.title) || wanted == foldTitle(item.originalTitle ?? '');
    }).firstOrNull;
  }

  /// Gathered, so that a page of new pictures is saved once.
  void _learn(WatchlistEntry entry, CatalogItem found) {
    if (!_list.contains(entry)) return;
    _learned[entry] = found;
    _learnTimer ??= Timer(_learnDelay, () {
      _learnTimer = null;
      _list.learn(Map.of(_learned));
      _learned.clear();
    });
  }

  Future<List<CatalogItem>> search(String query) async => _remember(await source?.search(query));

  Future<List<CatalogItem>> trending() async => _remember((await source?.fetchRow(CatalogRowId.trending))?.items);

  /// Popular titles, a page at a time. [genre], one of [genres], and [order]
  /// are for films, series and anime; anime takes a genre of films that series
  /// have too.
  Future<({List<CatalogItem> items, bool more})> browse(
    BrowseKind kind, {
    int page = 1,
    int? genre,
    SeerrOrder order = SeerrOrder.popular,
  }) async {
    final source = this.source;
    if (source == null) return (items: const <CatalogItem>[], more: false);
    final found = await switch (kind) {
      BrowseKind.all => source.fetchRow(CatalogRowId.trending, page: page),
      BrowseKind.movies => source.fetchTitles(MediaKind.movie, page: page, genre: genre, order: order),
      BrowseKind.shows => source.fetchTitles(MediaKind.show, page: page, genre: genre, order: order),
      BrowseKind.anime => source.fetchAnime(
        page: page,
        movieGenre: genre,
        showGenre: genre == null ? null : PileGenre.ofMovie(genre).show,
        order: order,
      ),
      BrowseKind.comingMovies => source.fetchRow(CatalogRowId.upcomingMovies, page: page),
      BrowseKind.comingShows => source.fetchRow(CatalogRowId.upcomingShows, page: page),
    };
    return (items: _remember(found.items), more: found.hasMore);
  }

  /// The genres of films or series.
  Future<List<CatalogGenre>> genres(MediaKind kind) async => await source?.fetchGenres(kind) ?? const [];

  /// Goes up with every title that was asked for through the app.
  int get asked => _asked;
  int _asked = 0;

  void noteAsked() {
    _asked++;
    safeNotifyListeners();
  }

  /// Asks for a title without any questions: a film, or the first season of a
  /// series unless the server only takes whole ones. Throws what Jellyseerr
  /// answers when it turns it down.
  Future<void> ask(WatchlistEntry entry) async {
    final client = source?.client;
    final tmdb = entry.ids.tmdb;
    if (client == null || tmdb == null) throw StateError('Requests: not connected, or a title without an id');
    final movie = entry.kind == MediaKind.movie;
    List<int>? seasons;
    if (!movie && (await client.getPublicSettings()).partialRequestsEnabled) {
      final all = (await client.getTv(tmdb)).seasons ?? const <SeerrSeason>[];
      final numbers = [
        for (final season in all)
          if (season.seasonNumber > 0 && (season.episodeCount ?? 0) > 0) season.seasonNumber,
      ]..sort();
      seasons = numbers.take(1).toList();
      if (seasons.isEmpty) seasons = null;
    }
    await client.createRequest(SeerrRequestPayload(mediaType: movie ? 'movie' : 'tv', mediaId: tmdb, seasons: seasons));
    if (isDisposed) return;
    noteAsked();
    await lookUp(entry, again: true);
  }

  /// What the person asked for, newest first.
  Future<({List<TitleRequest> items, bool more})> ownRequests({int page = 1}) async {
    final client = source?.client;
    if (client == null) return (items: const <TitleRequest>[], more: false);
    final found = await client.getOwnRequests(page: page);
    return (
      items: [for (final request in found.items) ?TitleRequest.of(request, client.session.product)],
      more: found.hasMore,
    );
  }

  /// Takes a request back that nobody has approved yet.
  Future<void> cancel(TitleRequest request) async {
    await source?.client.deleteRequest(request.id);
    await lookUp(request.entry, again: true);
  }

  /// Films and series of an answer, which also says where each one stands.
  List<CatalogItem> _remember(List<CatalogItem>? items) {
    final titles = [...?items?.where((item) => item.kind == MediaKind.movie || item.kind == MediaKind.show)];
    for (final item in titles) {
      _known[_key(WatchlistEntry.fromCatalogItem(item))] = item;
    }
    return titles;
  }

  @override
  void dispose() {
    _account.removeListener(_accountChanged);
    _learnTimer?.cancel();
    _source?.dispose();
    super.dispose();
  }
}
