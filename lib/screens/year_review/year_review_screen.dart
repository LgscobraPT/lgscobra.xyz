import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../focus/focusable_button.dart';
import '../../focus/key_event_utils.dart';
import '../../i18n/strings.g.dart';
import '../../media/media_item.dart';
import '../../media/year_review.dart';
import '../../mixins/mounted_set_state_mixin.dart';
import '../../profiles/active_profile_provider.dart';
import '../../services/jellyfin_client.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/app_logger.dart';
import '../../utils/platform_detector.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_menu.dart';
import '../profile/viewer_accounts.dart';
import 'year_review_pages.dart';

/// Opens the year in review of the active profile.
Future<void> openYearReview(BuildContext context) =>
    Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(builder: (_) => const YearReviewScreen()));

/// What the active profile watched, told a page at a time: the hours, the
/// months, the films, the series, the genres, and all of it at once.
class YearReviewScreen extends StatefulWidget {
  const YearReviewScreen({super.key, this.load, this.now});

  /// Replaces the server in tests.
  final Future<WatchDiary> Function()? load;
  final DateTime? now;

  @override
  State<YearReviewScreen> createState() => _YearReviewScreenState();
}

class _YearReviewScreenState extends State<YearReviewScreen> with MountedSetStateMixin {
  final _pages = PageController();
  final _nextFocus = FocusNode(debugLabel: 'YearReview:Next');
  final _yearFocus = FocusNode(debugLabel: 'YearReview:Year');
  final _yearMenu = GlobalKey<AppMenuButtonState<int>>();

  /// Stands for everything in the year menu.
  static const _allTime = 0;

  JellyfinClient? _client;
  WatchDiary? _diary;
  YearReview? _review;
  Map<String, MediaItem> _titles = const {};
  bool _failed = false;
  int _page = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _pages.dispose();
    _nextFocus.dispose();
    _yearFocus.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setStateIfMounted(() => _failed = false);
    try {
      final load = widget.load;
      final WatchDiary diary;
      if (load != null) {
        diary = await load();
      } else {
        final profiles = context.read<ActiveProfileProvider>();
        final account = accountOf(profiles, profiles.active);
        final client = account == null ? null : await clientFor(context, account);
        if (client == null) throw StateError('No server to read the history from');
        _client = client;
        diary = await client.fetchWatchDiary();
      }
      if (!mounted) return;
      _diary = diary;
      _show(diary.yearToShow(widget.now ?? DateTime.now()));
      _focusAction();
    } catch (error, stackTrace) {
      appLogger.w('Year in review unavailable', error: error, stackTrace: stackTrace);
      setStateIfMounted(() => _failed = true);
      _focusAction();
    }
  }

  /// Puts the keyboard or remote on the page's button, which was not there
  /// while loading.
  void _focusAction() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && _nextFocus.context != null) _nextFocus.requestFocus();
  });

  void _show(int? year) {
    final review = YearReview.of(_diary!, year: year);
    if (_pages.hasClients) _pages.jumpToPage(0);
    setState(() {
      _review = review;
      _page = 0;
    });
    unawaited(_loadTitles(review));
  }

  /// The pictures. The figures are there without them.
  Future<void> _loadTitles(YearReview review) async {
    final client = _client;
    if (client == null) return;
    final ids = [for (final film in review.topFilms) film.id, for (final series in review.topSeries) series.id];
    try {
      final titles = await client.fetchTitles(ids);
      if (_review == review) setStateIfMounted(() => _titles = titles);
    } catch (error, stackTrace) {
      appLogger.d('Pictures for the year in review unavailable', error: error, stackTrace: stackTrace);
    }
  }

  void _go(int page, int count) {
    if (page < 0 || page >= count) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _pages.jumpToPage(page);
    } else {
      unawaited(
        _pages.animateToPage(page, duration: const Duration(milliseconds: 520), curve: Easing.emphasizedDecelerate),
      );
    }
  }

  KeyEventResult _handleKey(KeyEvent event, int count) {
    if (event is! KeyUpEvent) {
      switch (event.logicalKey) {
        case LogicalKeyboardKey.arrowRight || LogicalKeyboardKey.pageDown:
          _go(_page + 1, count);
          return KeyEventResult.handled;
        case LogicalKeyboardKey.arrowLeft || LogicalKeyboardKey.pageUp:
          _go(_page - 1, count);
          return KeyEventResult.handled;
        case LogicalKeyboardKey.arrowUp:
          _yearFocus.requestFocus();
          return KeyEventResult.handled;
        case LogicalKeyboardKey.arrowDown:
          _nextFocus.requestFocus();
          return KeyEventResult.handled;
      }
    }
    return handleBackKeyNavigation(context, event);
  }

  @override
  Widget build(BuildContext context) {
    final review = _review;
    final name = context.select<ActiveProfileProvider?, String?>((profiles) => profiles?.active?.displayName) ?? '';
    final pages = review == null || review.isEmpty
        ? const <ReviewPage>[]
        : reviewPages(review, titles: _titles, name: name);
    final compact = MediaQuery.sizeOf(context).width < 600;
    final edge = compact ? 20.0 : PlatformDetector.desktopPageGutter;

    return Focus(
      autofocus: true,
      onKeyEvent: (_, event) => _handleKey(event, pages.length),
      child: Scaffold(
        body: AuroraBackground(
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (pages.isNotEmpty) ReviewBackdrop(item: pages[_page.clamp(0, pages.length - 1)].backdrop),
              SafeArea(
                child: Column(
                  children: [
                    Padding(padding: EdgeInsets.fromLTRB(edge, 16, edge, 8), child: _buildTop(context)),
                    Expanded(child: _buildBody(context, pages, edge)),
                    if (pages.isNotEmpty)
                      Padding(
                        padding: EdgeInsets.fromLTRB(edge, 8, edge, compact ? 16 : 28),
                        child: _buildBottom(context, pages.length),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context, List<ReviewPage> pages, double edge) {
    if (_failed) {
      return _Message(
        title: t.yearReview.failed,
        action: FocusableButton(
          focusNode: _nextFocus,
          onPressed: _load,
          child: AuroraButton(onPressed: _load, child: Text(t.common.retry)),
        ),
      );
    }
    if (_review == null) return const Center(child: CircularProgressIndicator());
    if (pages.isEmpty) return _Message(title: t.yearReview.empty, hint: t.yearReview.emptyHint);
    return PageView.builder(
      controller: _pages,
      itemCount: pages.length,
      onPageChanged: (page) => setState(() => _page = page),
      itemBuilder: (context, i) => Padding(
        padding: EdgeInsets.symmetric(horizontal: edge),
        child: ReviewPageActive(active: i == _page, child: pages[i].build(context)),
      ),
    );
  }

  Widget _buildTop(BuildContext context) {
    final tk = tokens(context);
    final diary = _diary;
    final review = _review;
    void leave() => Navigator.of(context).pop();
    void chooseYear() => unawaited(_yearMenu.currentState?.showButtonMenu());
    return Row(
      children: [
        FocusableButton(
          useBackgroundFocus: true,
          onPressed: leave,
          child: GlassButton(
            onPressed: leave,
            size: 44,
            round: true,
            tooltip: t.common.back,
            child: const AppIcon(Symbols.arrow_back_rounded, fill: 1),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Text(
            t.yearReview.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: tk.text),
          ),
        ),
        if (diary != null && review != null && diary.titles.isNotEmpty)
          FocusableButton(
            focusNode: _yearFocus,
            useBackgroundFocus: true,
            onPressed: chooseYear,
            child: AppMenuButton<int>(
              key: _yearMenu,
              anchorAlignment: AppMenuAnchorAlignment.end,
              entriesBuilder: (_) => [
                for (final year in diary.years)
                  AppMenuItem<int>(value: year, label: '$year', selected: review.year == year),
                AppMenuItem<int>(value: _allTime, label: t.yearReview.allTime, selected: review.year == null),
              ],
              onSelected: (year) => _show(year == _allTime ? null : year),
              child: Container(
                height: 44,
                padding: const EdgeInsets.only(left: 18, right: 10),
                decoration: BoxDecoration(
                  color: tk.text.withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: tk.text.withValues(alpha: 0.18)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      review.year == null ? t.yearReview.allTime : '${review.year}',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: tk.text),
                    ),
                    const SizedBox(width: 4),
                    AppIcon(Symbols.expand_more_rounded, size: 22, color: tk.text),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildBottom(BuildContext context, int count) {
    final tk = tokens(context);
    final last = _page >= count - 1;
    void back() => _go(_page - 1, count);
    void next() => last ? Navigator.of(context).pop() : _go(_page + 1, count);
    return Row(
      children: [
        for (var i = 0; i < count; i++)
          Semantics(
            button: true,
            selected: i == _page,
            label: '${i + 1} / $count',
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _go(i, count),
                child: Padding(
                  padding: const EdgeInsets.only(right: 6, top: 18, bottom: 18),
                  child: AnimatedContainer(
                    duration: tk.expressive,
                    curve: Easing.emphasizedDecelerate,
                    width: i == _page ? 34 : 14,
                    height: 4,
                    decoration: BoxDecoration(
                      gradient: i == _page ? tk.auroraLine : null,
                      color: i == _page ? null : tk.text.withValues(alpha: i < _page ? 0.5 : 0.22),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ),
            ),
          ),
        const Spacer(),
        if (_page > 0) ...[
          ExcludeFocus(
            child: GlassButton(
              onPressed: back,
              round: true,
              tooltip: t.yearReview.previous,
              child: const AppIcon(Symbols.arrow_back_rounded),
            ),
          ),
          const SizedBox(width: 12),
        ],
        FocusableButton(
          focusNode: _nextFocus,
          onPressed: next,
          child: AuroraButton(onPressed: next, child: Text(last ? t.common.close : t.yearReview.next)),
        ),
      ],
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.title, this.hint, this.action});

  final String title;
  final String? hint;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: tk.text),
            ),
            if (hint case final hint?) ...[
              const SizedBox(height: 10),
              Text(
                hint,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15, color: tk.textMuted),
              ),
            ],
            if (action case final action?) ...[const SizedBox(height: 24), action],
          ],
        ),
      ),
    );
  }
}
