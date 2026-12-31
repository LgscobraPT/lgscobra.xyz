import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../badges/badge_case.dart';
import '../../badges/badge_kind.dart';
import '../../focus/focusable_button.dart';
import '../../i18n/app_locale_utils.dart';
import '../../i18n/server_names.dart';
import '../../i18n/strings.g.dart';
import '../../media/media_kind.dart';
import '../../mixins/debounced_media_search.dart';
import '../../mixins/refreshable.dart';
import '../../mixins/tab_visibility_aware.dart';
import '../../models/catalog/catalog_item.dart';
import '../../navigation/main_screen_scope.dart';
import '../../services/catalog/seerr_catalog_source.dart';
import '../../services/seerr/seerr_client.dart';
import '../../services/settings_service.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/app_logger.dart';
import '../../utils/dialogs.dart';
import '../../utils/media_navigation_helper.dart';
import '../../utils/platform_detector.dart';
import '../../utils/snackbar_helper.dart';
import '../../watchlist/library_titles.dart';
import '../../watchlist/missing_seasons.dart';
import '../../watchlist/pile_choice.dart';
import '../../watchlist/request_dealer.dart';
import '../../watchlist/request_desk.dart';
import '../../watchlist/watchlist_entry.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/focusable_tab_chip.dart';
import '../../widgets/loading_indicator_box.dart';
import '../../widgets/search_input_field.dart';
import '../libraries/state_messages.dart';
import 'add_titles_screen.dart';
import 'missing_seasons_view.dart';
import 'request_flow.dart';
import 'request_pile.dart';
import 'request_progress.dart';
import 'request_shelves.dart';
import 'request_stage.dart';
import 'request_top_ten.dart';
import 'wanted_title.dart';

/// Titles of one kind, of a genre or of all, in some order.
typedef _Browse = ({BrowseKind kind, SeerrOrder order, CatalogGenre? genre});

enum _View {
  all(BrowseKind.all),
  movies(BrowseKind.movies),
  shows(BrowseKind.shows),
  anime(BrowseKind.anime),
  missing(null),
  mine(null);

  const _View(this.browse);

  /// Null for what the person asked for and for seasons that are missing.
  final BrowseKind? browse;
}

/// A list that grows a page at a time.
class _Pages<T> {
  _Pages(this._fetch, this._keyOf);

  final Future<({List<T> items, bool more})> Function(int page) _fetch;
  final Object Function(T item) _keyOf;

  List<T> items = const [];
  bool more = true;
  bool loading = false;
  bool failed = false;
  int _next = 1;
  int _round = 0;

  bool get untouched => _next == 1 && !loading;

  /// Puts what has changed since on top, without a sign of loading.
  Future<void> renew() async {
    if (loading) return;
    final round = _round;
    try {
      final found = await _fetch(1);
      if (round != _round) return;
      final fresh = {for (final item in found.items) _keyOf(item)};
      items = [
        ...found.items,
        if (found.more)
          for (final item in items)
            if (!fresh.contains(_keyOf(item))) item,
      ];
      if (untouched) {
        _next = 2;
        more = found.more;
      }
      failed = false;
    } catch (error) {
      appLogger.d('Requests: could not be renewed', error: error);
    }
  }

  /// Gets the next page, or the first one [again], which replaces everything.
  Future<void> load({bool again = false}) async {
    if (!again && (loading || !more)) return;
    final round = ++_round;
    final page = again ? 1 : _next;
    loading = true;
    failed = false;
    try {
      final found = await _fetch(page);
      if (round != _round) return;
      final kept = page == 1 ? <T>[] : items;
      // The lists move while they are read, so a title can come twice.
      final seen = {for (final item in kept) _keyOf(item)};
      items = [
        ...kept,
        for (final item in found.items)
          if (seen.add(_keyOf(item))) item,
      ];
      more = found.more;
      _next = page + 1;
    } catch (error) {
      appLogger.w('Requests: a page could not be loaded', error: error);
      if (round == _round) failed = true;
    } finally {
      if (round == _round) loading = false;
    }
  }
}

/// Finds any film, series or anime, asks for it, and shows how the person's
/// requests are going.
class RequestsScreen extends StatefulWidget {
  const RequestsScreen({super.key});

  @override
  State<RequestsScreen> createState() => _RequestsScreenState();
}

class _RequestsScreenState extends State<RequestsScreen>
    with
        Refreshable,
        ManualRefreshable,
        FullRefreshable,
        FocusableTab,
        TabVisibilityAware,
        DebouncedMediaSearch<RequestsScreen, CatalogItem> {
  late final RequestDesk _desk = context.read<RequestDesk>();
  late final MissingSeasons _missing = context.read<MissingSeasons>();
  late final AppLifecycleListener _lifecycle;
  final _chipFocus = {for (final view in _View.values) view: FocusNode(debugLabel: 'Requests:${view.name}')};
  final _scroll = ScrollController();

  static const _placesShown = 10;
  static const _stagedAtMost = 7;
  static const _renewEvery = Duration(seconds: 30);

  /// The page comes first, then what may be missing on the server.
  static const _lookAfter = Duration(seconds: 4);

  final _stage = GlobalKey<RequestStageState>();
  final Map<_Browse, _Pages<CatalogItem>> _browse = {};
  late _Pages<TitleRequest> _mine = _newMine();
  Map<MediaKind, List<CatalogGenre>> _genres = const {};

  SeerrOrder _order = SeerrOrder.popular;
  CatalogGenre? _genre;
  bool _visible = true;
  bool _drawing = false;
  final Set<String> _drawn = {};
  int _asked = 0;
  Timer? _renewal;
  Timer? _look;

  _View _view = _View.all;
  bool _connecting = true;
  bool _connected = false;
  LibraryTitles? _library;

  @override
  String get searchDebugLabel => 'Requests';

  _Pages<CatalogItem> _titles(BrowseKind kind, {SeerrOrder order = SeerrOrder.popular, CatalogGenre? genre}) =>
      _browse[(kind: kind, order: order, genre: genre)] ??= _Pages(
        (page) => _desk.browse(kind, page: page, order: order, genre: genre?.id),
        (item) => item.identityKey,
      );

  /// What the open view shows a grid of; null for the person's requests.
  _Pages<CatalogItem>? get _shown => switch (_view.browse) {
    null => null,
    BrowseKind.all => _titles(BrowseKind.all),
    final kind => _titles(kind, order: _order, genre: _genre),
  };

  static const _shelves = [
    BrowseKind.movies,
    BrowseKind.shows,
    BrowseKind.anime,
    BrowseKind.comingMovies,
    BrowseKind.comingShows,
  ];

  /// Kept: the pile sends its last answers while the page is being left.
  BadgeCase? _badges;

  _Pages<TitleRequest> _newMine() => _Pages((page) => _desk.ownRequests(page: page), (request) => request.id);

  @override
  void initState() {
    super.initState();
    _desk.addListener(_deskChanged);
    _asked = _desk.asked;
    _badges = context.read<BadgeCase?>();
    _renewal = Timer.periodic(_renewEvery, (_) => _renew());
    _lifecycle = AppLifecycleListener(onHide: _missing.sendWaiting, onDetach: _missing.sendWaiting);
    unawaited(_open());
  }

  @override
  void dispose() {
    _desk.removeListener(_deskChanged);
    _renewal?.cancel();
    _look?.cancel();
    _lifecycle.dispose();
    _scroll.dispose();
    for (final node in _chipFocus.values) {
      node.dispose();
    }
    super.dispose();
  }

  Future<void> _open() async {
    unawaited(_loadLibrary());
    await _desk.connect();
    if (!mounted) return;
    setState(() => _connecting = false);
    _deskChanged();
  }

  /// Requests can also be turned on, or the account changed, on another page.
  void _deskChanged() {
    if (!mounted) return;
    final connected = _desk.isConnected;
    if (_asked != _desk.asked) {
      _asked = _desk.asked;
      unawaited(_renewMine());
    }
    if (connected == _connected) return;
    setState(() {
      _connected = connected;
      _browse.clear();
      _genres = const {};
      _genre = null;
      _mine = _newMine();
    });
    if (connected) {
      _loadView();
      unawaited(_missing.restore());
      _lookSoon();
    }
  }

  void _lookSoon() {
    _look?.cancel();
    _look = Timer(_lookAfter, () {
      if (_visible && _connected) unawaited(_missing.lookNowAndThen());
    });
  }

  Future<void> _loadLibrary({bool again = false}) async {
    final library = await context.read<ServerTitles>().load(again: again);
    if (mounted) setState(() => _library = library);
  }

  Future<void> _load(_Pages<Object?> pages, {bool again = false}) async {
    final loading = pages.load(again: again);
    if (mounted) setState(() {});
    await loading;
    if (mounted) setState(() {});
  }

  /// What the open view needs: titles once, the person's requests every time.
  void _loadView({bool again = false}) {
    if (!_connected) return;
    if (_view == _View.missing) {
      if (!again) _missing.settle();
      unawaited(_missing.check(again: again));
      return;
    }
    final shown = _shown;
    if (shown == null) {
      unawaited(_load(_mine, again: true));
      return;
    }
    void loadOnce(_Pages<Object?> pages) {
      if (again || pages.untouched) unawaited(_load(pages, again: again));
    }

    loadOnce(shown);
    unawaited(_loadGenres(again: again));
    if (_view != _View.all) return;
    for (final kind in _shelves) {
      loadOnce(_titles(kind));
    }
    unawaited(_renewMine());
  }

  Future<void> _loadGenres({bool again = false}) async {
    for (final kind in [MediaKind.movie, MediaKind.show]) {
      if (!again && _genres.containsKey(kind)) continue;
      try {
        final genres = await _desk.genres(kind);
        if (mounted && genres.isNotEmpty) setState(() => _genres = {..._genres, kind: genres});
      } catch (error) {
        appLogger.d('Requests: no genres', error: error);
      }
    }
  }

  Future<void> _renewMine() async {
    if (!_connected) return;
    await _mine.renew();
    if (mounted) setState(() {});
  }

  /// Follows what is on its way for as long as someone may be looking.
  void _renew() {
    final state = WidgetsBinding.instance.lifecycleState;
    if (!_visible || (state != null && state != AppLifecycleState.resumed)) return;
    if (_view != _View.all && _view != _View.mine) return;
    if (_mine.items.any((request) => isUnderWay(request.progress))) unawaited(_renewMine());
  }

  void _loadMore(_Pages<Object?> pages) {
    if (pages.loading || pages.failed || !pages.more) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !pages.loading) unawaited(_load(pages));
    });
  }

  void _show(_View view) {
    if (view == _view) return;
    setState(() {
      _view = view;
      _genre = null;
      _order = SeerrOrder.popular;
    });
    _afterChange();
    // The chips may not all fit, and the chosen one says where the person is.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final chip = _chipFocus[view]!.context;
      if (!mounted || chip == null) return;
      final strip = Scrollable.maybeOf(chip, axis: Axis.horizontal);
      final box = chip.findRenderObject();
      if (strip == null || box == null) return;
      unawaited(
        strip.position.ensureVisible(
          box,
          alignment: 0.5,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOutCubic,
        ),
      );
    });
  }

  void _narrow({SeerrOrder? order, CatalogGenre? genre, bool anyGenre = false}) {
    setState(() {
      _order = order ?? _order;
      _genre = anyGenre ? null : genre ?? _genre;
    });
    _afterChange();
  }

  void _openGenre(CatalogGenre genre) {
    _show(_View.movies);
    _narrow(genre: genre);
  }

  void _afterChange() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _loadView();
  }

  bool _isOnServer(WatchlistEntry entry) =>
      _library?.find(entry) != null || standingOf(_desk.known(entry)?.serverState) == RequestStanding.onServer;

  /// Nothing that is on the server or was asked for already.
  bool _isOpen(CatalogItem item) {
    final entry = WatchlistEntry.fromCatalogItem(item);
    return !_isOnServer(entry) && standingOf(_desk.known(entry)?.serverState) == RequestStanding.open;
  }

  /// Whether it was when the list was loaded. A title that is asked for from
  /// the stage stays on it.
  bool _wasOpen(CatalogItem item) =>
      _library?.find(WatchlistEntry.fromCatalogItem(item)) == null &&
      standingOf(item.serverState) == RequestStanding.open;

  /// Picks a title nobody may have thought of.
  Future<void> _surprise() async {
    if (_drawing) return;
    setState(() => _drawing = true);
    if (searchController.text.isNotEmpty) searchController.clear();
    if (_view != _View.all) _show(_View.all);
    try {
      // The stage may only be there with the next frame.
      await WidgetsBinding.instance.endOfFrame;
      if (_scroll.hasClients && _scroll.offset > 0) {
        unawaited(_scroll.animateTo(0, duration: const Duration(milliseconds: 400), curve: Curves.easeOutCubic));
      }
      final found = await _stage.currentState?.spin(_draw) ?? false;
      if (!found && mounted) showErrorSnackBar(context, t.requests.loadFailed);
    } catch (error, stackTrace) {
      appLogger.w('Requests: no surprise', error: error, stackTrace: stackTrace);
      if (mounted) showErrorSnackBar(context, t.requests.loadFailed);
    } finally {
      if (mounted) setState(() => _drawing = false);
    }
  }

  Future<CatalogItem?> _draw() async {
    final random = Random();
    const kinds = [BrowseKind.movies, BrowseKind.shows, BrowseKind.anime];
    const orders = [SeerrOrder.popular, SeerrOrder.bestRated];
    // Further down first, where the surprises are; a kind may have few pages.
    for (final page in [1 + random.nextInt(6), 1]) {
      final found = await _desk.browse(
        kinds[random.nextInt(kinds.length)],
        page: page,
        order: orders[random.nextInt(orders.length)],
      );
      final open = [
        for (final item in found.items)
          if (item.backdropUrl != null && _isOpen(item) && !_drawn.contains(item.identityKey)) item,
      ];
      if (open.isEmpty) continue;
      final item = open[random.nextInt(open.length)];
      _drawn.add(item.identityKey);
      return item;
    }
    return null;
  }

  // ---------- The pile ----------

  bool get _canAsk =>
      (_desk.source?.canRequest(MediaKind.movie) ?? false) || (_desk.source?.canRequest(MediaKind.show) ?? false);

  /// Deals what is not on the server, was not asked for and has not been
  /// answered in the pile before.
  RequestDealer _dealer(PileChoice choice) {
    final settings = SettingsService.instance;
    void connected() {
      if (!mounted || !_desk.isConnected) throw StateError('Requests: not connected');
    }

    return RequestDealer(
      choice: choice,
      browse: (kind, {page = 1, genre, order = SeerrOrder.popular}) async {
        connected();
        return _desk.browse(kind, page: page, genre: genre, order: order);
      },
      genres: (kind) async {
        connected();
        return [for (final genre in await _desk.genres(kind)) genre.id];
      },
      wanted: (item) =>
          choice.fits(item) &&
          item.posterUrl != null &&
          (_desk.source?.canRequest(item.kind) ?? false) &&
          _isOpen(item),
      answered: () => settings.read(SettingsService.answeredTitles).toSet(),
      places: settings.read(SettingsService.pilePlaces),
      savePlaces: (places) => unawaited(settings.write(SettingsService.pilePlaces, places)),
    );
  }

  void _noteAnswered(CatalogItem item, {required bool answered}) {
    final settings = SettingsService.instance;
    final others = settings.read(SettingsService.answeredTitles).where((key) => key != item.identityKey);
    unawaited(settings.write(SettingsService.answeredTitles, [...others, if (answered) item.identityKey]));
    _badges?.count(BadgeKind.yesOrNo, by: answered ? 1 : -1);
  }

  Future<void> _forgetAnswers() async {
    final settings = SettingsService.instance;
    await settings.write(SettingsService.answeredTitles, const <String>[]);
    await settings.write(SettingsService.pilePlaces, const <String>[]);
  }

  Future<void> _play(LibraryTitle title) async {
    try {
      final items = await context.read<ServerTitles>().items([title.id]);
      if (!mounted) return;
      if (items.firstOrNull case final item?) {
        await navigateToMediaItem(context, item, playDirectly: true);
        return;
      }
    } catch (error, stackTrace) {
      appLogger.w('Requests: a title could not be opened', error: error, stackTrace: stackTrace);
    }
    if (mounted) showErrorSnackBar(context, t.requests.loadFailed);
  }

  @override
  Future<List<CatalogItem>> performSearchQuery(String query) => _desk.search(query);

  @override
  void refresh() {
    unawaited(_loadLibrary(again: true));
    final query = searchController.text.trim();
    if (_connected && _view.browse != null && query.isNotEmpty) {
      unawaited(runSearch(query));
    } else {
      _loadView(again: true);
    }
  }

  @override
  void manualRefresh() => refresh();

  @override
  void fullRefresh() => refresh();

  @override
  void onTabShown() {
    setState(() => _visible = true);
    unawaited(_loadLibrary());
    if (_view.browse == null) {
      _loadView();
    } else {
      unawaited(_renewMine());
    }
    _lookSoon();
  }

  @override
  void onTabHidden() => setState(() => _visible = false);

  @override
  void focusActiveTabIfReady() => _chipFocus[_view]!.requestFocus();

  void _toSidebar() => MainScreenFocusScope.focusSidebarOf(context);

  static bool _isOf(_View view, WatchlistEntry entry) => switch (view) {
    _View.all || _View.missing || _View.mine => true,
    _View.movies => entry.kind == MediaKind.movie,
    _View.shows => entry.kind == MediaKind.show,
    _View.anime => entry.anime,
  };

  static String _label(_View view) => switch (view) {
    _View.all => t.libraries.groupings.all,
    _View.movies => t.libraries.groupings.movies,
    _View.shows => t.libraries.groupings.shows,
    _View.anime => t.watchlist.anime,
    _View.missing => t.missingSeasons.title,
    _View.mine => t.requests.mine,
  };

  Future<void> _cancel(TitleRequest request, String title) async {
    final confirmed = await showConfirmDialog(
      context,
      title: t.requests.cancel,
      message: t.requests.cancelMessage(title: title),
      confirmText: t.requests.cancel,
      cancelText: t.common.back,
      isDestructive: true,
    );
    if (!confirmed) return;
    try {
      await _desk.cancel(request);
      if (mounted) showAppSnackBar(context, t.requests.cancelled);
    } catch (error, stackTrace) {
      appLogger.w('A request could not be cancelled', error: error, stackTrace: stackTrace);
      if (mounted) showErrorSnackBar(context, t.requests.cancelFailed);
    }
    if (mounted) await _load(_mine, again: true);
  }

  @override
  Widget build(BuildContext context) {
    final topNavigation = PlatformDetector.usesTopNavigation(context);
    final gutter = PlatformDetector.pageGutter(context);
    return Scaffold(
      backgroundColor: topNavigation ? Colors.transparent : null,
      body: SafeArea(
        // The page passes behind the top bar, like the ones with a picture.
        top: !topNavigation,
        child: CustomScrollView(
          controller: _scroll,
          primary: false,
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                gutter,
                topNavigation ? MediaQuery.paddingOf(context).top + 28 : 16,
                gutter,
                0,
              ),
              sliver: SliverToBoxAdapter(child: _header(context)),
            ),
            if (_connected && _view.browse != null)
              SliverPadding(
                padding: const EdgeInsets.only(top: 16),
                sliver: SliverToBoxAdapter(
                  child: SearchInputField(
                    controller: searchController,
                    focusNode: searchFocusNode,
                    debugLabel: searchDebugLabel,
                    hintText: t.watchlist.searchHint,
                    onNavigateLeft: _toSidebar,
                    onNavigateDown: firstResultFocusNode.requestFocus,
                    onEditingComplete: PlatformDetector.isTV() ? handleSearchSubmit : null,
                  ),
                ),
              ),
            ..._content(gutter),
            const SliverToBoxAdapter(child: SizedBox(height: 32)),
          ],
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    final tk = tokens(context);
    const views = _View.values;
    return Column(
      crossAxisAlignment: .start,
      children: [
        Row(
          children: [
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  t.requests.title,
                  style: TextStyle(
                    color: tk.text,
                    fontSize: 32,
                    height: 1.15,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.6,
                  ),
                ),
              ),
            ),
            if (_connected) ...[
              const SizedBox(width: 12),
              FocusableButton(
                onPressed: _drawing ? null : _surprise,
                child: AuroraButton(
                  height: 44,
                  onPressed: _drawing ? null : _surprise,
                  child: Row(
                    mainAxisSize: .min,
                    children: [
                      const AppIcon(Symbols.casino_rounded, fill: 1, size: 22),
                      const SizedBox(width: 8),
                      Text(t.requests.surprise),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 20),
        TabChipStrip(
          children: [
            for (final (index, view) in views.indexed) ...[
              if (index > 0) const SizedBox(width: 8),
              FocusableTabChip(
                label: _label(view),
                isSelected: _view == view,
                focusNode: _chipFocus[view],
                onSelect: () => _show(view),
                onNavigateLeft: index == 0 ? _toSidebar : _chipFocus[views[index - 1]]!.requestFocus,
                onNavigateRight: index + 1 < views.length ? _chipFocus[views[index + 1]]!.requestFocus : null,
                onNavigateDown: switch (_view) {
                  _ when !_connected => () => _chipFocus[view]!.focusInDirection(TraversalDirection.down),
                  _View.missing => firstResultFocusNode.requestFocus,
                  _View.mine => () => _chipFocus[view]!.focusInDirection(TraversalDirection.down),
                  _ => searchFocusNode.requestFocus,
                },
                onBack: _toSidebar,
              ),
            ],
          ],
        ),
      ],
    );
  }

  List<Widget> _content(double gutter) {
    if (!_connected) {
      return [
        _connecting
            ? LoadingIndicatorBox.sliver
            : _message(
                t.watchlist.connectTitle,
                subtitle: t.watchlist.connectNeeded,
                icon: Symbols.add_to_queue_rounded,
                actionLabel: t.watchlist.connectAction,
                actionIcon: Symbols.lock_open_rounded,
                onAction: () => unawaited(connectRequests(context)),
              ),
      ];
    }
    if (_view == _View.missing) {
      return [
        MissingSeasonsView(
          firstFocusNode: firstResultFocusNode,
          onNavigateLeft: _toSidebar,
          onNavigateUp: _chipFocus[_View.missing]!.requestFocus,
        ),
      ];
    }
    final kind = _view.browse;
    if (kind == null) return _mineContent(gutter);
    if (searchController.text.trim().isNotEmpty) return _searchContent(gutter);
    final pages = _shown!;
    if (kind == BrowseKind.all) return _discover(gutter, pages);
    return [
      SliverToBoxAdapter(child: _filters(gutter)),
      if (pages.items.isNotEmpty) _grid(pages.items, onNearEnd: () => _loadMore(pages)),
      if (pages.items.isEmpty && !pages.loading && !pages.failed)
        _message(t.messages.noResultsFound, icon: Symbols.search_off_rounded),
      ?_pagesState(pages),
    ];
  }

  /// Something to look through for whoever has nothing in mind.
  List<Widget> _discover(double gutter, _Pages<CatalogItem> trending) {
    final titles = trending.items;
    if (titles.isEmpty) return [?_pagesState(trending)];
    final top = titles.take(_placesShown).toList();
    final rest = titles.skip(_placesShown).toList();
    final staged = [
      for (final (index, item) in titles.take(20).indexed)
        if (item.backdropUrl != null && _wasOpen(item)) (item: item, place: index + 1),
    ].take(_stagedAtMost).toList();
    final requests = [
      for (final request in _mine.items)
        if (isUnderWay(request.progress)) request,
      for (final request in _mine.items)
        if (!isUnderWay(request.progress)) request,
    ].take(_placesShown).toList();
    TitleShelf shelf(String title, List<CatalogItem> items, {_View? view, bool dated = false}) => TitleShelf(
      title: title,
      items: items,
      onServer: _isOnServer,
      noteOf: dated ? _releaseNote : null,
      onSeeAll: view == null ? null : () => _show(view),
      onNavigateLeft: _toSidebar,
    );
    final today = DateTime.now();
    final coming = [
      for (final kind in const [BrowseKind.comingMovies, BrowseKind.comingShows])
        for (final item in _titles(kind).items)
          if (item.releaseDate?.isAfter(today) ?? false) item,
    ]..sort((a, b) => a.releaseDate!.compareTo(b.releaseDate!));
    final movies = _titles(BrowseKind.movies).items;
    final shows = _titles(BrowseKind.shows).items;
    final anime = _titles(BrowseKind.anime).items;
    return [
      // Always built, so that a title can be drawn from anywhere on the page.
      SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: gutter),
          child: RequestStage(
            key: _stage,
            titles: staged,
            active: _visible,
            firstFocusNode: firstResultFocusNode,
            onNavigateLeft: _toSidebar,
            onNavigateUp: searchFocusNode.requestFocus,
          ),
        ),
      ),
      SliverList.list(
        children: [
          if (requests.isNotEmpty)
            RequestShelf(
              title: t.requests.mine,
              height: RequestStripCard.heightOf(context),
              count: requests.length,
              onSeeAll: () => _show(_View.mine),
              itemBuilder: (context, index) => RequestStripCard(
                key: ValueKey(requests[index].id),
                request: requests[index],
                onNavigateLeft: index == 0 ? _toSidebar : null,
              ),
            ),
          RequestTopTen(title: t.requests.topTen, items: top, onServer: _isOnServer, onNavigateLeft: _toSidebar),
          if (_canAsk)
            Padding(
              padding: EdgeInsets.fromLTRB(gutter, 40, gutter, 8),
              child: RequestPile(
                dealer: _dealer,
                genres: _genres,
                ask: _desk.ask,
                onAnswered: _noteAnswered,
                onForget: _forgetAnswers,
              ),
            ),
          MissingSeasonsRow(onSeeAll: () => _show(_View.missing), onNavigateLeft: _toSidebar),
          if (_genres[MediaKind.movie] case final genres?)
            GenreShelf(genres: genres, onSelected: _openGenre, onNavigateLeft: _toSidebar),
          if (movies.isNotEmpty) shelf(t.explore.rows.popularMovies, movies, view: _View.movies),
          if (shows.isNotEmpty) shelf(t.explore.rows.popularShows, shows, view: _View.shows),
          if (anime.isNotEmpty) shelf(t.explore.rows.popularAnime, anime, view: _View.anime),
          if (coming.isNotEmpty) shelf(t.requests.comingSoon, coming, dated: true),
        ],
      ),
      if (rest.isNotEmpty) ...[
        SliverPadding(
          padding: EdgeInsets.fromLTRB(gutter, 32, gutter, 14),
          sliver: SliverToBoxAdapter(child: WatchlistHeading(t.requests.more)),
        ),
        _grid(rest, onNearEnd: () => _loadMore(trending), first: false),
      ],
      ?_pagesState(trending),
    ];
  }

  static String _releaseNote(CatalogItem item) =>
      t.requests.outOn(date: DateFormat.MMMd(LocaleSettings.currentLocale.intlLocaleName).format(item.releaseDate!));

  Widget _filters(double gutter) {
    final genres = switch (_view) {
      _View.movies => _genres[MediaKind.movie],
      _View.shows => _genres[MediaKind.show],
      _ => null,
    };
    Widget choice(String label, IconData icon, {required bool selected, required VoidCallback onTap}) => Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Semantics(
        selected: selected,
        child: FocusableButton(
          onPressed: onTap,
          child: TitlePill(onTap: onTap, filled: selected, icon: icon, label: label),
        ),
      ),
    );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.fromLTRB(gutter, 2, gutter, 20),
      child: Row(
        children: [
          for (final (order, label, icon) in [
            (SeerrOrder.popular, t.requests.popular, Symbols.local_fire_department_rounded),
            (SeerrOrder.bestRated, t.requests.bestRated, Symbols.star_rounded),
            (SeerrOrder.newest, t.requests.newest, Symbols.new_releases_rounded),
          ])
            choice(
              label,
              icon,
              selected: _order == order,
              onTap: () => _narrow(order: order),
            ),
          if (genres != null) ...[
            Container(
              width: 1,
              height: 22,
              margin: const EdgeInsets.fromLTRB(6, 0, 14, 0),
              color: tokens(context).outline,
            ),
            choice(
              t.requests.allGenres,
              Symbols.category_rounded,
              selected: _genre == null,
              onTap: () => _narrow(anyGenre: true),
            ),
            // The chosen one first, or it could be out of sight.
            for (final genre in [
              ?_genre,
              for (final genre in genres)
                if (genre != _genre) genre,
            ])
              choice(
                serverNameInAppLanguage(genre.name),
                Symbols.sell_rounded,
                selected: genre == _genre,
                onTap: () => _narrow(genre: genre),
              ),
          ],
        ],
      ),
    );
  }

  List<Widget> _searchContent(double gutter) {
    if (isSearching) return [LoadingIndicatorBox.sliver];
    if (lastSearchFailed) return [_message(t.watchlist.searchFailed, icon: Symbols.error_rounded)];
    if (!hasSearched) return const [];
    final found = [
      for (final item in searchResults)
        if (_isOf(_view, WatchlistEntry.fromCatalogItem(item))) item,
    ];
    if (found.isEmpty) {
      return [
        _message(t.messages.noResultsFound, subtitle: t.search.tryDifferentTerm, icon: Symbols.search_off_rounded),
      ];
    }
    return [const SliverToBoxAdapter(child: SizedBox(height: 12)), _grid(found)];
  }

  Widget _grid(List<CatalogItem> items, {VoidCallback? onNearEnd, bool first = true}) => WantedTitleGrid(
    entries: [for (final item in items) WatchlistEntry.fromCatalogItem(item)],
    onServer: (entry) => _library?.find(entry) != null,
    firstFocusNode: first ? firstResultFocusNode : null,
    onNavigateLeft: _toSidebar,
    onNavigateUp: first ? searchFocusNode.requestFocus : null,
    onNearEnd: onNearEnd,
  );

  LibraryTitle? _libraryTitleOf(TitleRequest request) {
    final known = _desk.known(request.entry);
    return _library?.find(known == null ? request.entry : WatchlistEntry.fromCatalogItem(known));
  }

  List<Widget> _mineContent(double gutter) {
    final requests = _mine.items;
    if (requests.isEmpty && !_mine.loading && !_mine.failed) {
      return [_message(t.requests.empty, subtitle: t.requests.emptyMessage, icon: Symbols.add_to_queue_rounded)];
    }
    List<TitleRequest> having(bool Function(RequestProgress progress) test) => [
      for (final request in requests)
        if (test(request.progress)) request,
    ];
    final groups = [
      (t.requests.inProgress, having(isUnderWay)),
      (t.watchlist.onServer, having((progress) => progress == RequestProgress.onServer)),
      (t.requests.notDone, having((progress) => !isUnderWay(progress) && progress != RequestProgress.onServer)),
    ].where((group) => group.$2.isNotEmpty).toList();
    return [
      for (final (index, (title, requests)) in groups.indexed) ...[
        SliverPadding(
          padding: EdgeInsets.fromLTRB(gutter, index == 0 ? 24 : 28, gutter, 14),
          sliver: SliverToBoxAdapter(
            // Until all are loaded the number would be wrong.
            child: WatchlistHeading(title, count: _mine.more ? null : requests.length),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: gutter),
          sliver: SliverList.builder(
            itemCount: requests.length,
            itemBuilder: (context, row) {
              if (index == groups.length - 1 && row == requests.length - 1) _loadMore(_mine);
              final request = requests[row];
              final title =
                  request.progress == RequestProgress.onServer || request.progress == RequestProgress.partlyOnServer
                  ? _libraryTitleOf(request)
                  : null;
              return RequestPanel(
                key: ValueKey(request.id),
                request: request,
                onPlay: title == null ? null : () => unawaited(_play(title)),
                onCancel: (title) => unawaited(_cancel(request, title)),
                onNavigateLeft: _toSidebar,
                onNavigateUp: index == 0 && row == 0 ? _chipFocus[_View.mine]!.requestFocus : null,
              );
            },
          ),
        ),
      ],
      ?_pagesState(_mine),
    ];
  }

  /// What stands below the titles of [pages], or in their place.
  Widget? _pagesState(_Pages<Object?> pages) {
    if (pages.failed) {
      return _message(
        t.requests.loadFailed,
        icon: Symbols.error_rounded,
        actionLabel: t.common.retry,
        actionIcon: Symbols.refresh_rounded,
        onAction: () => unawaited(_load(pages, again: pages.items.isEmpty)),
      );
    }
    if (!pages.loading) return null;
    if (pages.items.isEmpty) return LoadingIndicatorBox.sliver;
    // Asked for again in the background: what is shown stays as it is.
    if (identical(pages, _mine) && !pages.more) return null;
    return const SliverToBoxAdapter(
      child: Padding(
        padding: EdgeInsets.only(top: 28),
        child: Center(child: CircularProgressIndicator()),
      ),
    );
  }

  Widget _message(
    String message, {
    required IconData icon,
    String? subtitle,
    String? actionLabel,
    IconData? actionIcon,
    VoidCallback? onAction,
  }) => SliverFillRemaining(
    hasScrollBody: false,
    child: StateMessageWidget(
      message: message,
      subtitle: subtitle,
      icon: icon,
      actionLabel: actionLabel,
      actionIcon: actionIcon,
      onAction: onAction,
    ),
  );
}
