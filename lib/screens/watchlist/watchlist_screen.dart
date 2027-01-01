import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../alerts/episode_alerts.dart';
import '../../focus/focusable_button.dart';
import '../../focus/locked_hub_controller.dart';
import '../../i18n/strings.g.dart';
import '../../media/media_hub.dart';
import '../../media/media_item.dart';
import '../../media/media_kind.dart';
import '../../mixins/refreshable.dart';
import '../../mixins/tab_visibility_aware.dart';
import '../../services/settings_service.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/platform_detector.dart';
import '../../watchlist/library_titles.dart';
import '../../watchlist/request_desk.dart';
import '../../watchlist/watchlist.dart';
import '../../watchlist/watchlist_entry.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/focusable_media_card.dart';
import '../../widgets/focusable_tab_chip.dart';
import '../../widgets/hub_section.dart';
import '../../widgets/loading_indicator_box.dart';
import '../../widgets/media_card_sliver_layout.dart';
import '../../widgets/settings_builder.dart';
import '../calendar/release_calendar_screen.dart';
import '../libraries/state_messages.dart';
import '../main_screen.dart';
import 'add_titles_screen.dart';
import 'import_list_screen.dart';
import 'request_flow.dart';
import 'wanted_title.dart';

enum _Kind { all, movies, shows, anime }

/// What the profile wants to watch: first what the server has, then what can
/// be asked for.
class WatchlistScreen extends StatefulWidget {
  const WatchlistScreen({super.key});

  @override
  State<WatchlistScreen> createState() => _WatchlistScreenState();
}

class _WatchlistScreenState extends State<WatchlistScreen>
    with Refreshable, ManualRefreshable, FullRefreshable, FocusableTab, TabVisibilityAware {
  late final Watchlist _list = context.read<Watchlist>();
  late final EpisodeAlerts _alerts = context.read<EpisodeAlerts>();
  final _addFocus = FocusNode(debugLabel: 'Watchlist:Add');
  final _importFocus = FocusNode(debugLabel: 'Watchlist:Import');
  final _chipFocus = {for (final kind in _Kind.values) kind: FocusNode(debugLabel: 'Watchlist:${kind.name}')};

  _Kind _kind = _Kind.all;
  final _newsKey = GlobalKey<HubSectionState>();
  final _newsFocus = HubFocusMemory();
  bool _checked = false;
  bool _visible = false;
  LibraryTitles? _library;

  /// Titles of the server by id, for the entries that are on it.
  final Map<String, MediaItem> _items = {};
  List<({WatchlistEntry entry, String? id})> _matches = const [];
  int _round = 0;

  /// New episodes that are still to be watched.
  List<MediaItem> _news = const [];

  @override
  void initState() {
    super.initState();
    _list.addListener(_match);
    _alerts.addListener(_alertsChanged);
    unawaited(_load());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Off while another tab or page covers this one.
    final visible = TickerMode.valuesOf(context).enabled;
    if (visible == _visible) return;
    _visible = visible;
    // After this frame: the navigation around this page listens too.
    if (visible) WidgetsBinding.instance.addPostFrameCallback((_) => _seen());
  }

  void _seen() {
    if (mounted && _visible) unawaited(_alerts.markSeen());
  }

  void _alertsChanged() {
    unawaited(_loadNews());
    _seen();
  }

  Future<void> _loadNews() async {
    final ids = {for (final alert in _alerts.alerts) alert.episodeId}.toList();
    try {
      final items = await context.read<ServerTitles>().items(ids);
      if (mounted) setState(() => _news = items.where((item) => !item.isWatched).toList());
    } catch (_) {
      // What was shown stays.
    }
  }

  @override
  void dispose() {
    _list.removeListener(_match);
    _alerts.removeListener(_alertsChanged);
    _addFocus.dispose();
    _importFocus.dispose();
    for (final node in _chipFocus.values) {
      node.dispose();
    }
    super.dispose();
  }

  Future<void> _load({bool again = false}) async {
    unawaited(context.read<RequestDesk>().connect());
    unawaited(_list.sync(force: again));
    unawaited(_loadNews());
    final library = await context.read<ServerTitles>().load(again: again);
    if (!mounted) return;
    _library = library;
    if (again) _items.clear();
    _match();
  }

  /// Splits the list by what is on the server, and gets the cards of the
  /// titles that are.
  void _match() => unawaited(_matchTitles());

  Future<void> _matchTitles() async {
    final round = ++_round;
    final library = _library;
    final seen = <String>{};
    final matches = [
      for (final entry in _list.entries)
        if (library?.find(entry)?.id case final id)
          // Two entries can be one title there.
          if (id == null || seen.add(id)) (entry: entry, id: id),
    ];
    final missing = seen.where((id) => !_items.containsKey(id)).toList();
    if (missing.isNotEmpty) {
      try {
        for (final item in await context.read<ServerTitles>().items(missing)) {
          _items[item.id] = item;
        }
      } catch (_) {
        // Those stay below, among the titles without a card.
      }
    }
    if (!mounted || round != _round) return;
    setState(() {
      _matches = matches;
      _checked = true;
    });
  }

  @override
  void refresh() => unawaited(_load(again: true));

  @override
  void manualRefresh() => refresh();

  @override
  void fullRefresh() => refresh();

  @override
  void primeRefresh() => unawaited(_load());

  @override
  void onTabShown() => unawaited(_load());

  @override
  void onTabHidden() {}

  @override
  void focusActiveTabIfReady() => _chipFocus[_kind]!.requestFocus();

  void _toSidebar() => MainScreenFocusScope.focusSidebarOf(context);

  static bool _isOf(_Kind kind, WatchlistEntry entry) => switch (kind) {
    _Kind.all => true,
    _Kind.movies => entry.kind == MediaKind.movie && !entry.anime,
    _Kind.shows => entry.kind == MediaKind.show && !entry.anime,
    _Kind.anime => entry.anime,
  };

  static String _label(_Kind kind) => switch (kind) {
    _Kind.all => t.libraries.groupings.all,
    _Kind.movies => t.libraries.groupings.movies,
    _Kind.shows => t.libraries.groupings.shows,
    _Kind.anime => t.watchlist.anime,
  };

  void _refreshItem(MediaItem source) {
    _items.remove(source.id);
    _match();
  }

  Future<void> _import() => Navigator.push(context, MaterialPageRoute(builder: (_) => const ImportListScreen()));

  @override
  Widget build(BuildContext context) {
    final topNavigation = PlatformDetector.usesTopNavigation(context);
    final gutter = PlatformDetector.pageGutter(context);
    final shown = _matches.where((match) => _isOf(_kind, match.entry)).toList();
    final ready = [for (final match in shown) ?_items[match.id]];
    final wanted = [
      for (final match in shown)
        if (!_items.containsKey(match.id)) match.entry,
    ];

    return Scaffold(
      backgroundColor: topNavigation ? Colors.transparent : null,
      body: SafeArea(
        // The page passes behind the top bar, like the ones with a picture.
        top: !topNavigation,
        child: CustomScrollView(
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
            if (!_checked)
              LoadingIndicatorBox.sliver
            else if (_matches.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: StateMessageWidget(
                  message: t.watchlist.empty,
                  subtitle: t.watchlist.emptyMessage,
                  icon: Symbols.bookmark_rounded,
                  iconSize: 72,
                ),
              )
            else if (shown.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: StateMessageWidget(message: t.watchlist.emptyFilter, icon: Symbols.bookmark_rounded),
              )
            else ...[
              if (_library == null)
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(gutter, 20, gutter, 0),
                  sliver: SliverToBoxAdapter(
                    child: Text(t.watchlist.checkFailed, style: TextStyle(color: tokens(context).textMuted)),
                  ),
                ),
              if (_news.isNotEmpty && _kind == _Kind.all)
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(gutter, 20, gutter, 0),
                  sliver: SliverToBoxAdapter(child: _newsRow()),
                ),
              if (ready.isNotEmpty) ...[
                _heading(gutter, t.watchlist.onServer, ready.length),
                _readyGrid(gutter, ready),
              ],
              if (wanted.isNotEmpty) ...[
                _heading(gutter, _library == null ? t.watchlist.title : t.watchlist.notOnServer, wanted.length),
                WantedTitleGrid(entries: wanted, onNavigateLeft: _toSidebar),
              ],
              const SliverToBoxAdapter(child: SizedBox(height: 32)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    final tk = tokens(context);
    final count = context.select<Watchlist, int>((list) => list.entries.length);
    void add() => unawaited(openAddTitles(context));
    void import() => unawaited(_import());

    final title = Column(
      crossAxisAlignment: .start,
      children: [
        // Beside the calendar there is little room for it on a phone.
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            t.watchlist.title,
            style: TextStyle(
              color: tk.text,
              fontSize: 32,
              height: 1.15,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.6,
            ),
          ),
        ),
        if (count > 0)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              t.watchlist.titles(n: count),
              style: TextStyle(color: tk.textMuted, fontSize: 14),
            ),
          ),
      ],
    );
    final actions = Row(
      mainAxisSize: .min,
      children: [
        FocusableButton(
          focusNode: _addFocus,
          onPressed: add,
          onNavigateLeft: _toSidebar,
          onNavigateRight: _importFocus.requestFocus,
          onNavigateDown: focusActiveTabIfReady,
          child: AuroraButton(onPressed: add, height: 44, child: _buttonLabel(Symbols.add_rounded, t.watchlist.add)),
        ),
        const SizedBox(width: 12),
        FocusableButton(
          focusNode: _importFocus,
          onPressed: import,
          onNavigateLeft: _addFocus.requestFocus,
          onNavigateDown: focusActiveTabIfReady,
          child: GlassButton(
            onPressed: import,
            size: 44,
            child: _buttonLabel(Symbols.download_rounded, t.watchlist.import),
          ),
        ),
      ],
    );
    final chips = TabChipStrip(
      children: [
        for (final (index, kind) in _Kind.values.indexed) ...[
          if (index > 0) const SizedBox(width: 8),
          FocusableTabChip(
            label: _label(kind),
            isSelected: _kind == kind,
            focusNode: _chipFocus[kind],
            onSelect: () => setState(() => _kind = kind),
            onNavigateLeft: index == 0 ? _toSidebar : _chipFocus[_Kind.values[index - 1]]!.requestFocus,
            onNavigateRight: index + 1 < _Kind.values.length ? _chipFocus[_Kind.values[index + 1]]!.requestFocus : null,
            onNavigateUp: _addFocus.requestFocus,
            onNavigateDown: () => _chipFocus[kind]!.focusInDirection(TraversalDirection.down),
            onBack: _toSidebar,
          ),
        ],
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) => Column(
        crossAxisAlignment: .start,
        children: [
          if (constraints.maxWidth < 640) ...[
            // Phones have no room for the calendar in their bar.
            if (PlatformDetector.isMobile(context))
              Row(
                children: [
                  Expanded(child: title),
                  const SizedBox(width: 12),
                  _calendarButton(),
                ],
              )
            else
              title,
            const SizedBox(height: 16),
            FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: actions),
          ] else
            Row(
              children: [
                Expanded(child: title),
                if (PlatformDetector.isMobile(context)) ...[_calendarButton(), const SizedBox(width: 12)],
                actions,
              ],
            ),
          const SizedBox(height: 20),
          chips,
        ],
      ),
    );
  }

  Widget _calendarButton() {
    void open() => unawaited(
      Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const ReleaseCalendarScreen(onItsOwn: true))),
    );
    return FocusableButton(
      onPressed: open,
      child: GlassButton(
        onPressed: open,
        size: 44,
        child: _buttonLabel(Symbols.calendar_month_rounded, t.calendar.title),
      ),
    );
  }

  static Widget _buttonLabel(IconData icon, String label) =>
      Row(mainAxisSize: .min, children: [AppIcon(icon, size: 20), const SizedBox(width: 8), Text(label)]);

  static Widget _heading(double gutter, String text, int count) => SliverPadding(
    padding: EdgeInsets.fromLTRB(gutter, 28, gutter, 14),
    sliver: SliverToBoxAdapter(child: WatchlistHeading(text, count: count)),
  );

  Widget _newsRow() => HubSection(
    key: _newsKey,
    hub: MediaHub(id: 'watchlist.news', title: t.alerts.title, type: 'episode', items: _news, size: _news.length),
    focusMemory: _newsFocus,
    icon: Symbols.notifications_rounded,
    inset: true,
    onRefresh: (_) => unawaited(_loadNews()),
    onNavigateUp: focusActiveTabIfReady,
    onNavigateToSidebar: _toSidebar,
    onBack: _toSidebar,
  );

  Widget _readyGrid(double gutter, List<MediaItem> items) => SettingValueBuilder<int>(
    pref: SettingsService.libraryDensity,
    builder: (context, density, _) => MediaCardSliverLayout(
      viewMode: ViewMode.grid,
      itemCount: items.length,
      density: density,
      padding: EdgeInsets.symmetric(horizontal: gutter),
      itemBuilder: (context, position) {
        final item = items[position.index];
        return FocusableMediaCard(
          key: Key(item.globalKey),
          item: item,
          viewModeOverride: ViewMode.grid,
          onRefresh: _refreshItem,
          onListRefresh: refresh,
          onNavigateLeft: position.isFirstColumn ? _toSidebar : null,
          onBack: _toSidebar,
        );
      },
    ),
  );
}
