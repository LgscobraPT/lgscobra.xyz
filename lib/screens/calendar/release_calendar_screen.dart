import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../calendar/airing.dart';
import '../../calendar/release_calendar.dart';
import '../../focus/focusable_button.dart';
import '../../focus/key_event_utils.dart';
import '../../i18n/strings.g.dart';
import '../../media/media_item.dart';
import '../../mixins/refreshable.dart';
import '../../mixins/tab_visibility_aware.dart';
import '../../models/catalog/catalog_item.dart';
import '../../navigation/main_screen_scope.dart';
import '../../services/settings_service.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_motion.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/app_logger.dart';
import '../../utils/media_navigation_helper.dart';
import '../../utils/platform_detector.dart';
import '../../utils/provider_extensions.dart';
import '../../utils/snackbar_helper.dart';
import '../../watchlist/library_titles.dart';
import '../../watchlist/request_desk.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/expressive_button_group.dart';
import '../../widgets/focusable_tab_chip.dart';
import '../../widgets/loading_indicator_box.dart';
import '../../widgets/sliver_cross_axis_layout_builder.dart';
import '../libraries/state_messages.dart';
import '../watchlist/request_flow.dart';
import '../watchlist/request_shelves.dart';
import '../watchlist/wanted_title.dart';
import 'airing_cards.dart';
import 'anime_scenes.dart';
import 'calendar_words.dart';
import 'day_stack.dart';
import 'month_mosaic.dart';
import 'week_wall.dart';

/// When the anime a person follows are released in Japan, by week or by month,
/// and everything else that airs there, to choose from.
class ReleaseCalendarScreen extends StatefulWidget {
  const ReleaseCalendarScreen({super.key, this.onItsOwn = false, this.now = DateTime.now});

  /// Opened over another page rather than as a section of the app.
  final bool onItsOwn;
  final DateTime Function() now;

  @override
  State<ReleaseCalendarScreen> createState() => _ReleaseCalendarScreenState();
}

class _ReleaseCalendarScreenState extends State<ReleaseCalendarScreen>
    with Refreshable, ManualRefreshable, FullRefreshable, FocusableTab, TabVisibilityAware {
  late final ReleaseCalendar _calendar = context.read<ReleaseCalendar>();
  final _scopeFocus = {
    for (final scope in CalendarScope.values) scope: FocusNode(debugLabel: 'Calendar:${scope.name}'),
  };
  late final AnimeScenes _scenes = AnimeScenes(
    idOnServer: (anime) => _calendar.titleOnServer(anime)?.id,
    itemsOnServer: (ids) => context.read<ServerTitles>().items(ids),
    clientFor: (item) => mounted ? context.getMediaClientForItemOrNull(item) : null,
    lookUp: _lookUp,
  );
  final _backFocus = FocusNode(debugLabel: 'Calendar:Back');
  final _weekFocus = FocusNode(debugLabel: 'Calendar:Week');
  final _scroll = ScrollController();
  final _dayKeys = <DateTime, GlobalKey>{};

  CalendarScope _scope = CalendarScope.mine;
  late CalendarClock _clock = SettingsService.instance.read(SettingsService.calendarClock);
  late bool _byMonth = SettingsService.instance.read(SettingsService.calendarByMonth);

  /// Any day of what is shown; for every anime, the day itself.
  late DateTime _day = _today;
  Timer? _minute;

  DateTime get _today => _clock.dayOf(widget.now());

  @override
  void initState() {
    super.initState();
    _calendar.addListener(_changed);
    _scenes.addListener(_changed);
    // The time that is left is part of the page.
    _minute = Timer.periodic(const Duration(seconds: 30), (_) => _changed());
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_load()));
  }

  @override
  void dispose() {
    _calendar.removeListener(_changed);
    _scenes.dispose();
    _minute?.cancel();
    for (final node in _scopeFocus.values) {
      node.dispose();
    }
    _backFocus.dispose();
    _weekFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted && TickerMode.valuesOf(context).enabled) setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Nothing was drawn while another page covered this one.
    TickerMode.valuesOf(context);
  }

  bool get _isMonth => _scope == CalendarScope.mine && _byMonth;

  ({DateTime from, DateTime to}) get _days {
    if (_isMonth) return MonthMosaic.daysOf(monthOf(_day));
    final monday = weekOf(_day);
    return (from: monday, to: DateTime.utc(monday.year, monday.month, monday.day + 7));
  }

  /// Today and the week after it.
  ({DateTime from, DateTime to}) get _soon {
    final today = _today;
    return (from: today, to: DateTime.utc(today.year, today.month, today.day + 8));
  }

  Future<void> _load({bool again = false}) async {
    final (:from, :to) = _days;
    final scope = _scope;
    await _calendar.show(scope, from, to, again: again);
    if (!mounted || scope != CalendarScope.mine || _scope != scope) return;
    // What is on the server and airs in the coming days, to choose from.
    final soon = _soon;
    await _calendar.suggest(soon.from, soon.to);
  }

  void _show(DateTime day) {
    setState(() => _day = day);
    unawaited(_load());
  }

  void _step(int by) {
    final day = _day;
    if (_isMonth) return _show(DateTime.utc(day.year, day.month + by));
    final to = DateTime.utc(day.year, day.month, day.day + 7 * by);
    // A week is entered at its start, but for the one that is now.
    _show(weekOf(to) == weekOf(_today) ? _today : weekOf(to));
  }

  void _setScope(CalendarScope scope) {
    if (scope == _scope) return;
    setState(() {
      _scope = scope;
      if (_scroll.hasClients) _scroll.jumpTo(0);
    });
    unawaited(_load());
  }

  void _setByMonth(bool byMonth) {
    final today = _today;
    // Today stays on the page where it was on it.
    final isNow = _byMonth ? monthOf(_day) == monthOf(today) : weekOf(_day) == weekOf(today);
    setState(() {
      _byMonth = byMonth;
      if (isNow) _day = today;
    });
    unawaited(SettingsService.instance.write(SettingsService.calendarByMonth, byMonth));
    unawaited(_load());
  }

  void _setClock(CalendarClock clock) {
    final wasToday = _day == _today;
    setState(() {
      _clock = clock;
      if (wasToday) _day = _today;
    });
    unawaited(SettingsService.instance.write(SettingsService.calendarClock, clock));
    unawaited(_load());
  }

  /// From the month to the week of one of its days.
  void _openDay(DateTime day) {
    setState(() => _byMonth = false);
    _show(day);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final place = _dayKeys[day]?.currentContext;
      if (place != null && place.mounted) {
        unawaited(
          Scrollable.ensureVisible(place, duration: tokens(context).slow, curve: Curves.easeOutCubic, alignment: 0.1),
        );
      }
    });
  }

  Future<void> _open(CalendarAnime anime) async {
    final title = _calendar.titleOnServer(anime);
    if (title != null) {
      MediaItem? item;
      try {
        item = (await context.read<ServerTitles>().items([title.id])).firstOrNull;
      } catch (error) {
        appLogger.w('Calendar: a title could not be fetched', error: error);
      }
      if (!mounted) return;
      if (item != null) {
        await navigateToMediaItemDetails(context, item);
        return;
      }
    }
    if (mounted) await openWantedTitle(context, _calendar.entryOf(anime));
  }

  void _follow(CalendarAnime anime) {
    final followed = !_calendar.follows(anime);
    _calendar.setFollowed(anime, followed: followed);
    setState(() {});
    // Several are chosen in a row, and only the last one is news.
    ScaffoldMessenger.of(context).clearSnackBars();
    showAppSnackBar(
      context,
      followed ? t.calendar.followed(title: anime.title) : t.calendar.unfollowed(title: anime.title),
    );
  }

  AiringView _view(Airing airing) => AiringView(
    airing: airing,
    clock: _clock,
    now: widget.now(),
    seriesOnServer: _calendar.titleOnServer(airing.anime) != null,
    onServer: _calendar.episodeOnServer(airing) != null,
    onOpen: () => unawaited(_open(airing.anime)),
  );

  @override
  void refresh() => unawaited(_load());

  @override
  void manualRefresh() => unawaited(_load(again: true));

  @override
  void fullRefresh() => unawaited(_load(again: true));

  @override
  void primeRefresh() => unawaited(_load());

  @override
  void onTabShown() {
    setState(() {});
    unawaited(_load());
  }

  @override
  void onTabHidden() {}

  @override
  void focusActiveTabIfReady() => _scopeFocus[_scope]!.requestFocus();

  void _leave() => widget.onItsOwn ? Navigator.maybePop(context) : MainScreenFocusScope.focusSidebarOf(context);

  VoidCallback? get _toSidebar => widget.onItsOwn ? null : () => MainScreenFocusScope.focusSidebarOf(context);

  void _toHeader() => _scopeFocus[_scope]!.requestFocus();

  /// Steps into the days, also from above or below an empty one.
  VoidCallback _intoWeek(TraversalDirection direction) =>
      () => _weekFocus.context != null
      ? _weekFocus.requestFocus()
      : FocusManager.instance.primaryFocus?.focusInDirection(direction);

  Future<CatalogItem?> _lookUp(CalendarAnime anime) async {
    final desk = mounted ? context.read<RequestDesk?>() : null;
    return desk != null && await desk.connect() ? desk.lookUp(_calendar.entryOf(anime)) : null;
  }

  // ---------- The page ----------

  @override
  Widget build(BuildContext context) {
    final topNavigation = !widget.onItsOwn && PlatformDetector.usesTopNavigation(context);
    final gutter = PlatformDetector.pageGutter(context);
    Widget padded(Widget child, {double top = 0}) => SliverPadding(
      padding: EdgeInsets.fromLTRB(gutter, top, gutter, 0),
      sliver: SliverToBoxAdapter(child: child),
    );

    final page = Scaffold(
      backgroundColor: topNavigation ? Colors.transparent : null,
      body: SafeArea(
        // The page passes behind the top bar, like the ones with a picture.
        top: !topNavigation,
        bottom: false,
        child: CustomScrollView(
          controller: _scroll,
          primary: false,
          slivers: [
            padded(_header(context), top: topNavigation ? MediaQuery.paddingOf(context).top + 28 : 16),
            ...switch (_scope) {
              CalendarScope.mine => _mine(context, padded),
              CalendarScope.everything => _everything(context, gutter, padded),
            },
            SliverPadding(
              padding: EdgeInsets.fromLTRB(gutter, 28, gutter, 28 + MediaQuery.paddingOf(context).bottom),
              sliver: SliverToBoxAdapter(
                child: Text(t.calendar.credit, style: TextStyle(color: tokens(context).textMuted, fontSize: 12.5)),
              ),
            ),
          ],
        ),
      ),
    );
    if (!widget.onItsOwn) return page;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (_, event) => handleBackKeyNavigation(context, event),
      child: page,
    );
  }

  Widget _header(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final narrow = constraints.maxWidth < 900;
      final below = Padding(
        padding: EdgeInsets.only(top: narrow ? 10 : 6),
        child: _subtitle(context),
      );
      if (narrow) {
        return Column(
          crossAxisAlignment: .start,
          children: [
            Row(
              children: [
                if (widget.onItsOwn) _back(),
                Expanded(child: _pages(context, size: 24)),
              ],
            ),
            below,
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(child: _scopes()),
                const SizedBox(width: 10),
                _add(context),
              ],
            ),
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(spacing: 10, children: _ways()),
            ),
          ],
        );
      }
      return Row(
        crossAxisAlignment: .start,
        children: [
          if (widget.onItsOwn) _back(),
          Expanded(
            child: Column(crossAxisAlignment: .start, children: [_pages(context, size: 34), below]),
          ),
          const SizedBox(width: 24),
          Row(mainAxisSize: .min, spacing: 14, children: [_scopes(), ..._ways(), _add(context)]),
        ],
      );
    },
  );

  Widget _back() => Padding(
    padding: const EdgeInsets.only(right: 12),
    child: FocusableButton(
      focusNode: _backFocus,
      onPressed: _leave,
      child: GlassButton(
        onPressed: _leave,
        round: true,
        size: 40,
        tooltip: t.common.back,
        child: const AppIcon(Symbols.arrow_back_rounded),
      ),
    ),
  );

  Widget _add(BuildContext context) {
    void add() => unawaited(openAddTitles(context));
    return FocusableButton(
      onPressed: add,
      onNavigateDown: _intoWeek(TraversalDirection.down),
      onBack: _leave,
      child: GlassButton(
        onPressed: add,
        size: 40,
        round: true,
        tooltip: t.watchlist.add,
        child: const AppIcon(Symbols.add_rounded),
      ),
    );
  }

  Widget _scopes() => TabChipStrip(
    children: [
      for (final (index, scope) in CalendarScope.values.indexed) ...[
        if (index > 0) const SizedBox(width: 6),
        FocusableTabChip(
          label: scope == CalendarScope.mine ? t.calendar.mine : t.calendar.everything,
          isSelected: _scope == scope,
          focusNode: _scopeFocus[scope],
          onSelect: () => _setScope(scope),
          onNavigateLeft: index == 0
              ? () => _scopeFocus[scope]!.focusInDirection(TraversalDirection.left)
              : _scopeFocus[CalendarScope.values[index - 1]]!.requestFocus,
          onNavigateRight: index + 1 < CalendarScope.values.length
              ? _scopeFocus[CalendarScope.values[index + 1]]!.requestFocus
              : () => _scopeFocus[scope]!.focusInDirection(TraversalDirection.right),
          onNavigateUp: () => _scopeFocus[scope]!.focusInDirection(TraversalDirection.up),
          onNavigateDown: _intoWeek(TraversalDirection.down),
          onBack: _leave,
        ),
      ],
    ],
  );

  /// Week or month, and whose clock.
  List<Widget> _ways() {
    void turn() => _setClock(_clock.other);
    return [
      if (_scope == CalendarScope.mine)
        ExpressiveButtonGroup<bool>(
          expandSegments: false,
          segments: [
            ButtonSegment(value: false, label: Text(t.calendar.week)),
            ButtonSegment(value: true, label: Text(t.calendar.month)),
          ],
          selected: _byMonth,
          onChanged: _setByMonth,
        ),
      FocusableButton(
        onPressed: turn,
        onNavigateDown: _intoWeek(TraversalDirection.down),
        onBack: _leave,
        child: Tooltip(
          message: _clock.other.label,
          child: GlassButton(
            onPressed: turn,
            size: 40,
            child: Row(
              mainAxisSize: .min,
              children: [
                const AppIcon(Symbols.swap_horiz_rounded, size: 19),
                const SizedBox(width: 8),
                Text(_clock.label, style: const TextStyle(fontSize: 14)),
              ],
            ),
          ),
        ),
      ),
    ];
  }

  /// The days that are shown, and the way to the ones before and after.
  Widget _pages(BuildContext context, {required double size}) {
    final tk = tokens(context);
    final isNow = _isMonth ? monthOf(_day) == monthOf(_today) : weekOf(_day) == weekOf(_today);
    Widget arrow(IconData icon, String tooltip, int by, {VoidCallback? onNavigateLeft}) => FocusableButton(
      onPressed: () => _step(by),
      onNavigateLeft: onNavigateLeft,
      onNavigateDown: _intoWeek(TraversalDirection.down),
      onBack: _leave,
      child: GlassButton(onPressed: () => _step(by), round: true, size: 36, tooltip: tooltip, child: AppIcon(icon)),
    );
    void now() => _show(_today);
    final name = _isMonth ? monthName(_day) : weekName(weekOf(_day));
    return Row(
      children: [
        Flexible(
          child: AnimatedSwitcher(
            duration: MonoMotion.shape(context),
            layoutBuilder: (current, previous) =>
                Stack(alignment: Alignment.centerLeft, children: [...previous, ?current]),
            child: FittedBox(
              key: ValueKey(name),
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                name,
                maxLines: 1,
                style: TextStyle(
                  color: tk.text,
                  fontSize: size,
                  height: 1.2,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -size * 0.022,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 18),
        arrow(Symbols.chevron_left_rounded, t.calendar.earlier, -1, onNavigateLeft: _toSidebar),
        const SizedBox(width: 6),
        arrow(Symbols.chevron_right_rounded, t.calendar.later, 1),
        if (!isNow) ...[
          const SizedBox(width: 12),
          FocusableButton(
            onPressed: now,
            onNavigateDown: _intoWeek(TraversalDirection.down),
            onBack: _leave,
            child: TitlePill(icon: Symbols.today_rounded, label: t.calendar.today, onTap: now),
          ),
        ],
        if (_calendar.isBusy) ...[const SizedBox(width: 14), LoadingIndicatorBox(size: 18)],
      ],
    );
  }

  /// What comes next of all, and on a click the day it is on.
  Widget _subtitle(BuildContext context) {
    final tk = tokens(context);
    final soft = TextStyle(color: tk.textMuted, fontSize: 15, height: 1.35);
    if (_scope == CalendarScope.everything) return Text(t.calendar.followHint, style: soft);
    final next = _calendar.next(_clock);
    if (next == null) return Text(t.calendar.intro, style: soft);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _openDay(next.day),
        child: Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: [
                  next.anime.isMovie ? t.calendar.nextFilm : t.calendar.next,
                  if (next.hasHour) untilThen(next.at, widget.now()),
                ].join(' '),
                style: TextStyle(color: tk.text, fontWeight: FontWeight.w600),
              ),
              TextSpan(text: '   ${next.anime.title}'),
            ],
          ),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: soft,
        ),
      ),
    );
  }

  Widget? _trouble() => !_calendar.failed || _calendar.isBusy
      ? null
      : Row(
          children: [
            AppIcon(Symbols.cloud_off_rounded, size: 18, color: tokens(context).textMuted),
            const SizedBox(width: 8),
            Flexible(
              child: Text(t.calendar.failed, style: TextStyle(color: tokens(context).textMuted, fontSize: 14)),
            ),
            const SizedBox(width: 14),
            FocusableButton(
              onPressed: () => unawaited(_load(again: true)),
              child: TitlePill(
                icon: Symbols.refresh_rounded,
                label: t.common.retry,
                onTap: () => unawaited(_load(again: true)),
              ),
            ),
          ],
        );

  // ---------- What the person follows ----------

  List<Widget> _mine(BuildContext context, Widget Function(Widget child, {double top}) padded) {
    final (:from, :to) = _days;
    final today = _today;
    final trouble = _trouble();
    if (!_calendar.isReady) {
      return [if (trouble != null) padded(trouble, top: 28) else LoadingIndicatorBox.sliver];
    }
    if (_calendar.followsNothing) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 44),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: StateMessageWidget(
                  message: t.calendar.empty,
                  subtitle: t.calendar.emptyMessage,
                  icon: Symbols.calendar_month_rounded,
                  iconSize: 64,
                  actionLabel: t.calendar.pick,
                  actionIcon: Symbols.add_rounded,
                  onAction: () => _setScope(CalendarScope.everything),
                  onActionBack: _leave,
                ),
              ),
            ),
          ),
        ),
        ?_suggestions(context),
      ];
    }

    final airings = [for (final airing in _calendar.between(CalendarScope.mine, from, to, _clock)) _view(airing)];
    _wantScenes([for (final view in airings) view.airing.anime]);
    final hasDays = _calendar.hasDays(CalendarScope.mine, from, to);
    // What the days above already show is not said again below them, and days
    // gone by have nothing to come.
    final shown = {for (final view in airings) view.airing.anime.id};
    final coming = to.isAfter(today)
        ? [
            for (final anime in _calendar.comingAfter(startInJapan(to)))
              if (!shown.contains(anime.id)) anime,
          ]
        : const <CalendarAnime>[];
    return [
      if (trouble != null) padded(trouble, top: 18),
      if (airings.isEmpty && hasDays && !_isMonth)
        padded(Text(t.calendar.quietWeek, style: TextStyle(color: tokens(context).textMuted, fontSize: 16)), top: 34)
      else
        padded(
          top: 22,
          _isMonth
              ? MonthMosaic(
                  month: monthOf(_day),
                  today: today,
                  airings: airings,
                  scenes: _scenes,
                  entryFocus: _weekFocus,
                  onDay: _openDay,
                  onNavigateLeft: _toSidebar,
                  onNavigateUp: _toHeader,
                  onBack: _leave,
                )
              : _week(context, [
                  for (final day in _daysFrom(from))
                    (
                      day: day,
                      airings: [
                        for (final view in airings)
                          if (view.airing.day == day) view,
                      ],
                      note: null,
                    ),
                ]),
        ),
      if (coming.isNotEmpty) _coming(context, coming),
      ?_suggestions(context, belowWeek: coming.isEmpty),
    ];
  }

  static List<DateTime> _daysFrom(DateTime monday) => [
    for (var index = 0; index < 7; index++) DateTime.utc(monday.year, monday.month, monday.day + index),
  ];

  void _wantScenes(List<CalendarAnime> anime) => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && anime.isNotEmpty) unawaited(_scenes.want(anime));
  });

  /// The day that is open: the chosen one, or else the nearest that has
  /// anything, rather one to come.
  DateTime _openOf(List<WeekDay> days) {
    final full = [
      for (final day in days)
        if (day.airings.isNotEmpty) day.day,
    ];
    return full.where((day) => !day.isBefore(_day)).firstOrNull ?? full.lastOrNull ?? _day;
  }

  Widget _week(BuildContext context, List<WeekDay> days, {bool everything = false}) => LayoutBuilder(
    builder: (context, constraints) {
      final open = _openOf(days);
      void choose(DateTime day) => setState(() => _day = day);
      final monday = days.first.day;
      if (constraints.maxWidth < WeekWall.minWidth) {
        return DayStack(
          key: ValueKey(monday),
          days: days,
          today: _today,
          open: open,
          onOpen: choose,
          scenes: _scenes,
          entryFocus: _weekFocus,
          keyOf: (day) => _dayKeys[day] ??= GlobalKey(),
          onNavigateLeft: _toSidebar,
          onBack: _leave,
        );
      }
      final screen = MediaQuery.sizeOf(context).height;
      final time = _clock.read(widget.now());
      return WeekWall(
        key: ValueKey((monday, everything)),
        days: days,
        today: _today,
        passed: (time.hour * 60 + time.minute) / (24 * 60),
        open: open,
        onOpen: choose,
        scenes: _scenes,
        height: everything ? (screen * 0.36).clamp(250.0, 500.0) : (screen * 0.56).clamp(340.0, 780.0),
        opensOnHover: !everything,
        focusNode: _weekFocus,
        onNavigateLeft: _toSidebar,
        onNavigateUp: _toHeader,
        onBack: _leave,
      );
    },
  );

  double _cardWidth(BuildContext context) => switch (MediaQuery.sizeOf(context).width) {
    < 720 => 128,
    < 1800 => 156,
    _ => 190,
  };

  Widget _coming(BuildContext context, List<CalendarAnime> coming) {
    final width = _cardWidth(context);
    final today = _today;
    return SliverToBoxAdapter(
      child: RequestShelf(
        title: t.calendar.coming,
        height: FollowCard.heightFor(context, width, button: false),
        count: coming.length,
        itemBuilder: (context, index) {
          final anime = coming[index];
          final next = anime.next?.at;
          final day = next == null ? null : CalendarClock.japan.dayOf(next);
          final date = day == null ? anime.start : RoughDate(day.year, day.month, day.day);
          final note = switch (date) {
            null => t.calendar.noDate,
            // One that took a break.
            RoughDate(:final exact?) when anime.state != AnimeState.upcoming => t.calendar.back(date: shortDate(exact)),
            _ => roughDay(date, today),
          };
          return SizedBox(
            width: width,
            child: FollowCard(
              key: ValueKey(anime.id),
              anime: anime,
              note: note,
              semantics: '${anime.title}, $note',
              followed: true,
              onFollow: null,
              onOpen: () => unawaited(_open(anime)),
              onNavigateLeft: index == 0 ? _toSidebar : null,
              onNavigateUp: _intoWeek(TraversalDirection.up),
              onBack: _leave,
            ),
          );
        },
      ),
    );
  }

  Widget? _suggestions(BuildContext context, {bool belowWeek = false}) {
    final (:from, :to) = _soon;
    final found = _calendar.onServerToo(from, to, _clock);
    if (found.isEmpty) return null;
    final width = _cardWidth(context);
    return SliverToBoxAdapter(
      child: RequestShelf(
        title: t.calendar.alsoOnServer,
        height: FollowCard.heightFor(context, width),
        count: found.length,
        itemBuilder: (context, index) => SizedBox(
          width: width,
          child: _followCard(
            context,
            found[index],
            withDay: true,
            onNavigateLeft: index == 0 ? _toSidebar : null,
            onNavigateUp: belowWeek ? _intoWeek(TraversalDirection.up) : null,
          ),
        ),
      ),
    );
  }

  Widget _followCard(
    BuildContext context,
    Airing airing, {
    bool withDay = false,
    VoidCallback? onNavigateLeft,
    VoidCallback? onNavigateUp,
  }) {
    final view = _view(airing);
    return FollowCard(
      key: ValueKey(airing.key),
      anime: airing.anime,
      note: [
        if (withDay) shortWeekday(airing.day) else if (airing.hasHour) _clock.hour(context, airing.at),
        episodesInShort(airing),
      ].join(' · '),
      semantics: view.semantics(context),
      followed: _calendar.follows(airing.anime),
      // The row that names the day is all about what is on the server.
      onServer: view.onServer && !withDay,
      onOpen: view.onOpen,
      onFollow: () => _follow(airing.anime),
      onNavigateLeft: onNavigateLeft,
      onNavigateUp: onNavigateUp,
      onBack: _leave,
    );
  }

  // ---------- Every anime ----------

  List<Widget> _everything(BuildContext context, double gutter, Widget Function(Widget child, {double top}) padded) {
    final monday = weekOf(_day);
    final to = DateTime.utc(monday.year, monday.month, monday.day + 7);
    final trouble = _trouble();
    final week = _calendar.between(CalendarScope.everything, monday, to, _clock);
    final days = [for (final day in _daysFrom(monday)) _bestOf(day, week)];
    final day = _openOf(days);
    final airings = [
      for (final airing in week)
        if (airing.day == day) airing,
    ];
    final hasDays = _calendar.hasDays(CalendarScope.everything, monday, to);
    _wantScenes([
      for (final day in days)
        for (final view in day.airings) view.airing.anime,
    ]);
    return [
      if (trouble != null) padded(trouble, top: 18),
      if (week.isNotEmpty) ...[
        padded(
          MediaQuery.sizeOf(context).width - 2 * gutter < WeekWall.minWidth
              ? _DayStrip(
                  monday: monday,
                  chosen: day,
                  today: _today,
                  onDay: (day) => setState(() => _day = day),
                  onNavigateLeft: _toSidebar,
                  onBack: _leave,
                )
              : _week(context, days, everything: true),
          top: 22,
        ),
      ],
      if (airings.isEmpty && !hasDays && trouble == null)
        LoadingIndicatorBox.sliver
      else if (airings.isEmpty && hasDays)
        padded(Text(t.calendar.quietDay, style: TextStyle(color: tokens(context).textMuted, fontSize: 15)), top: 28)
      else
        SliverPadding(
          padding: EdgeInsets.fromLTRB(gutter, 22, gutter, 0),
          sliver: SliverCrossAxisLayoutBuilder(
            builder: (context, extent) {
              const spacing = 18.0;
              final wanted = _cardWidth(context) + (extent < 720 ? -20 : 12);
              final columns = ((extent + spacing) / (wanted + spacing)).round().clamp(2, 14);
              final width = (extent - spacing * (columns - 1)) / columns;
              return SliverGrid.builder(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  crossAxisSpacing: spacing,
                  mainAxisSpacing: 26,
                  mainAxisExtent: FollowCard.heightFor(context, width),
                ),
                itemCount: airings.length,
                itemBuilder: (context, index) =>
                    _followCard(context, airings[index], onNavigateLeft: index % columns == 0 ? _toSidebar : null),
              );
            },
          ),
        ),
    ];
  }

  /// The best known of a day stands for all of it.
  WeekDay _bestOf(DateTime day, List<Airing> week) {
    Airing? best;
    var count = 0;
    for (final airing in week) {
      if (airing.day != day) continue;
      count++;
      if (best == null || airing.anime.popularity > best.anime.popularity) best = airing;
    }
    return (day: day, airings: [if (best != null) _view(best)], note: count > 1 ? t.calendar.more(n: count - 1) : null);
  }
}

/// The days of a week to choose one from.
class _DayStrip extends StatefulWidget {
  const _DayStrip({
    required this.monday,
    required this.chosen,
    required this.today,
    required this.onDay,
    this.onNavigateLeft,
    this.onBack,
  });

  final DateTime monday;
  final DateTime chosen;
  final DateTime today;
  final ValueChanged<DateTime> onDay;
  final VoidCallback? onNavigateLeft;
  final VoidCallback? onBack;

  @override
  State<_DayStrip> createState() => _DayStripState();
}

class _DayStripState extends State<_DayStrip> {
  final _places = [for (var index = 0; index < 7; index++) GlobalKey()];

  @override
  void initState() {
    super.initState();
    _bringIn(Duration.zero);
  }

  @override
  void didUpdateWidget(_DayStrip old) {
    super.didUpdateWidget(old);
    if (old.chosen != widget.chosen) _bringIn(const Duration(milliseconds: 260));
  }

  /// A phone does not show all seven, so the one that counts is moved to the
  /// middle. Only the strip moves, not the page it is on.
  void _bringIn(Duration duration) => WidgetsBinding.instance.addPostFrameCallback((_) {
    final index = widget.chosen.difference(widget.monday).inDays;
    final place = index < 0 || index > 6 ? null : _places[index].currentContext;
    final chip = place?.findRenderObject();
    if (place == null || chip == null) return;
    unawaited(
      Scrollable.of(
        place,
        axis: Axis.horizontal,
      ).position.ensureVisible(chip, alignment: 0.5, duration: duration, curve: Curves.easeOutCubic),
    );
  });

  @override
  Widget build(BuildContext context) => TabChipStrip(
    children: [
      for (var index = 0; index < 7; index++)
        if (DateTime.utc(widget.monday.year, widget.monday.month, widget.monday.day + index) case final day)
          Padding(
            key: _places[index],
            padding: EdgeInsets.only(left: index == 0 ? 0 : 8),
            child: Builder(
              builder: (context) => FocusableTabChip(
                label: '${day == widget.today ? t.calendar.today : capital(shortWeekday(day))} ${day.day}',
                isSelected: day == widget.chosen,
                onSelect: () => widget.onDay(day),
                onNavigateLeft: index == 0
                    ? widget.onNavigateLeft
                    : () => FocusScope.of(context).focusInDirection(TraversalDirection.left),
                onNavigateRight: index == 6
                    ? null
                    : () => FocusScope.of(context).focusInDirection(TraversalDirection.right),
                onNavigateUp: () => FocusScope.of(context).focusInDirection(TraversalDirection.up),
                onNavigateDown: () => FocusScope.of(context).focusInDirection(TraversalDirection.down),
                onBack: widget.onBack,
              ),
            ),
          ),
    ],
  );
}
