import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../focus/focusable_button.dart';
import '../../i18n/strings.g.dart';
import '../../media/media_kind.dart';
import '../../mixins/debounced_media_search.dart';
import '../../mixins/refreshable.dart';
import '../../mixins/tab_visibility_aware.dart';
import '../../models/catalog/catalog_item.dart';
import '../../navigation/main_screen_scope.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/app_logger.dart';
import '../../utils/dialogs.dart';
import '../../utils/platform_detector.dart';
import '../../utils/snackbar_helper.dart';
import '../../watchlist/library_titles.dart';
import '../../watchlist/request_desk.dart';
import '../../watchlist/watchlist_entry.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/focusable_tab_chip.dart';
import '../../widgets/loading_indicator_box.dart';
import '../../widgets/search_input_field.dart';
import '../libraries/state_messages.dart';
import 'add_titles_screen.dart';
import 'request_flow.dart';
import 'wanted_title.dart';

enum _View {
  all(BrowseKind.all),
  movies(BrowseKind.movies),
  shows(BrowseKind.shows),
  anime(BrowseKind.anime),
  mine(null);

  const _View(this.browse);

  /// Null for what the person asked for.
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
  final _chipFocus = {for (final view in _View.values) view: FocusNode(debugLabel: 'Requests:${view.name}')};
  final _scroll = ScrollController();

  late Map<BrowseKind, _Pages<CatalogItem>> _browse = _newBrowse();
  late _Pages<TitleRequest> _mine = _newMine();

  _View _view = _View.all;
  bool _connecting = true;
  bool _connected = false;
  LibraryTitles? _library;

  @override
  String get searchDebugLabel => 'Requests';

  Map<BrowseKind, _Pages<CatalogItem>> _newBrowse() => {
    for (final kind in BrowseKind.values)
      kind: _Pages((page) => _desk.browse(kind, page: page), (item) => item.identityKey),
  };

  _Pages<TitleRequest> _newMine() => _Pages((page) => _desk.ownRequests(page: page), (request) => request.id);

  @override
  void initState() {
    super.initState();
    _desk.addListener(_deskChanged);
    unawaited(_open());
  }

  @override
  void dispose() {
    _desk.removeListener(_deskChanged);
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
    final connected = _desk.isConnected;
    if (!mounted || connected == _connected) return;
    setState(() {
      _connected = connected;
      _browse = _newBrowse();
      _mine = _newMine();
    });
    if (connected) _loadView();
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
    final kind = _view.browse;
    if (kind == null) {
      unawaited(_load(_mine, again: true));
    } else if (again || _browse[kind]!.untouched) {
      unawaited(_load(_browse[kind]!, again: again));
    }
  }

  void _loadMore(_Pages<Object?> pages) {
    if (pages.loading || pages.failed || !pages.more) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !pages.loading) unawaited(_load(pages));
    });
  }

  void _show(_View view) {
    if (view == _view) return;
    setState(() => _view = view);
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _loadView();
  }

  @override
  Future<List<CatalogItem>> performSearchQuery(String query) => _desk.search(query);

  @override
  void refresh() {
    unawaited(_loadLibrary(again: true));
    final query = searchController.text.trim();
    if (_connected && _view != _View.mine && query.isNotEmpty) {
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
    unawaited(_loadLibrary());
    if (_view == _View.mine) _loadView();
  }

  @override
  void onTabHidden() {}

  @override
  void focusActiveTabIfReady() => _chipFocus[_view]!.requestFocus();

  void _toSidebar() => MainScreenFocusScope.focusSidebarOf(context);

  static bool _isOf(_View view, WatchlistEntry entry) => switch (view) {
    _View.all || _View.mine => true,
    _View.movies => entry.kind == MediaKind.movie,
    _View.shows => entry.kind == MediaKind.show,
    _View.anime => entry.anime,
  };

  static String _label(_View view) => switch (view) {
    _View.all => t.libraries.groupings.all,
    _View.movies => t.libraries.groupings.movies,
    _View.shows => t.libraries.groupings.shows,
    _View.anime => t.watchlist.anime,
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
        child: CustomScrollView(
          controller: _scroll,
          primary: false,
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(gutter, topNavigation ? 28 : 16, gutter, 0),
              sliver: SliverToBoxAdapter(child: _header(context)),
            ),
            if (_connected && _view != _View.mine)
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
        Text(
          t.requests.title,
          style: TextStyle(
            color: tk.text,
            fontSize: 32,
            height: 1.15,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.6,
          ),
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
                onNavigateDown: _connected && _view != _View.mine
                    ? searchFocusNode.requestFocus
                    : () => _chipFocus[view]!.focusInDirection(TraversalDirection.down),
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
    final kind = _view.browse;
    if (kind == null) return _mineContent(gutter);
    if (searchController.text.trim().isNotEmpty) return _searchContent(gutter);
    final pages = _browse[kind]!;
    return [
      if (pages.items.isNotEmpty) ...[
        SliverPadding(
          padding: EdgeInsets.fromLTRB(gutter, 12, gutter, 14),
          sliver: SliverToBoxAdapter(child: WatchlistHeading(t.watchlist.trending)),
        ),
        _grid(pages.items, onNearEnd: () => _loadMore(pages)),
      ],
      ?_pagesState(pages),
    ];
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

  Widget _grid(List<CatalogItem> items, {VoidCallback? onNearEnd}) => WantedTitleGrid(
    entries: [for (final item in items) WatchlistEntry.fromCatalogItem(item)],
    onServer: (entry) => _library?.find(entry) != null,
    firstFocusNode: firstResultFocusNode,
    onNavigateLeft: _toSidebar,
    onNavigateUp: searchFocusNode.requestFocus,
    onNearEnd: onNearEnd,
  );

  List<Widget> _mineContent(double gutter) {
    final requests = _mine.items;
    if (requests.isEmpty && !_mine.loading && !_mine.failed) {
      return [_message(t.requests.empty, subtitle: t.requests.emptyMessage, icon: Symbols.add_to_queue_rounded)];
    }
    return [
      SliverPadding(
        padding: EdgeInsets.fromLTRB(gutter, 16, gutter, 0),
        sliver: SliverList.builder(
          itemCount: requests.length,
          itemBuilder: (context, index) {
            if (index == requests.length - 1) _loadMore(_mine);
            final request = requests[index];
            return _RequestRow(
              key: ValueKey(request.id),
              request: request,
              onCancel: (title) => unawaited(_cancel(request, title)),
              onNavigateLeft: _toSidebar,
              onNavigateUp: index == 0 ? _chipFocus[_View.mine]!.requestFocus : null,
            );
          },
        ),
      ),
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

/// Something the person asked for and how it is going.
class _RequestRow extends StatefulWidget {
  const _RequestRow({super.key, required this.request, required this.onCancel, this.onNavigateLeft, this.onNavigateUp});

  final TitleRequest request;
  final ValueChanged<String> onCancel;
  final VoidCallback? onNavigateLeft;
  final VoidCallback? onNavigateUp;

  @override
  State<_RequestRow> createState() => _RequestRowState();
}

class _RequestRowState extends State<_RequestRow> {
  bool _lookedUp = false;

  @override
  void initState() {
    super.initState();
    // Seerr lists requests by id alone.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_lookUp());
    });
  }

  Future<void> _lookUp() async {
    await context.read<RequestDesk>().lookUp(widget.request.entry);
    if (mounted) setState(() => _lookedUp = true);
  }

  @override
  Widget build(BuildContext context) {
    final request = widget.request;
    final found = context.select<RequestDesk, CatalogItem?>((desk) => desk.known(request.entry));
    final entry = found == null
        ? request.entry.copyWith(title: _lookedUp ? t.common.unknown : '')
        : WatchlistEntry.fromCatalogItem(found);
    final (icon, label) = switch (request.progress) {
      RequestProgress.waiting => (Symbols.schedule_rounded, t.requests.waiting),
      RequestProgress.onItsWay => (Symbols.download_rounded, t.requests.onItsWay),
      RequestProgress.partlyOnServer => (Symbols.download_rounded, t.requests.partlyOnServer),
      RequestProgress.onServer => (Symbols.check_circle_rounded, t.watchlist.availableNow),
      RequestProgress.declined => (Symbols.block_rounded, t.requests.declined),
      RequestProgress.failed => (Symbols.error_rounded, t.requests.failed),
    };
    void cancel() => widget.onCancel(entry.title);
    return WantedTitleRow(
      entry: entry,
      overview: found?.overview,
      note: request.seasons.isEmpty ? null : t.requests.seasons(list: request.seasons.join(', ')),
      onNavigateLeft: widget.onNavigateLeft,
      onNavigateUp: widget.onNavigateUp,
      actions: [
        TitlePill(icon: icon, label: label),
        if (request.progress == RequestProgress.waiting) ...[
          const SizedBox(width: 8),
          FocusableButton(
            onPressed: cancel,
            child: GlassButton(
              round: true,
              size: 36,
              tooltip: t.requests.cancel,
              onPressed: cancel,
              child: AppIcon(Symbols.close_rounded, semanticLabel: t.requests.cancel),
            ),
          ),
        ],
      ],
    );
  }
}
