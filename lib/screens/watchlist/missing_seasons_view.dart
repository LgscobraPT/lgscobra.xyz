import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../focus/focusable_button.dart';
import '../../focus/focusable_wrapper.dart';
import '../../i18n/strings.g.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/app_logger.dart';
import '../../utils/media_navigation_helper.dart';
import '../../utils/platform_detector.dart';
import '../../utils/snackbar_helper.dart';
import '../../watchlist/library_titles.dart';
import '../../watchlist/missing_seasons.dart';
import '../../watchlist/season_gaps.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/home_stage.dart';
import '../../widgets/optimized_media_image.dart';
import '../../widgets/sliver_cross_axis_layout_builder.dart';
import 'add_titles_screen.dart';
import 'request_shelves.dart';
import 'season_shelf.dart';
import 'wanted_title.dart';

/// Tells how an ask went, but only what the page does not show by itself.
Future<void> _follow(BuildContext context, SeasonAsk? ask) async {
  final outcome = await ask?.outcome;
  if (outcome == null || !context.mounted) return;
  final asked = t.missingSeasons.seasons(n: outcome.seasons);
  if (outcome.limited) {
    showErrorSnackBar(context, t.missingSeasons.limited(seasons: asked));
  } else if (outcome.turnedDown.isNotEmpty) {
    showErrorSnackBar(context, t.requests.askFailed(title: outcome.turnedDown.map((each) => each.name).join(', ')));
  } else if (outcome.seasons > 0) {
    showSuccessSnackBar(context, t.missingSeasons.done(seasons: asked));
  }
}

/// Every series on the server that has seasons missing, and a button that asks
/// for all of them.
class MissingSeasonsView extends StatelessWidget {
  const MissingSeasonsView({super.key, this.firstFocusNode, this.onNavigateLeft, this.onNavigateUp});

  final FocusNode? firstFocusNode;
  final VoidCallback? onNavigateLeft;
  final VoidCallback? onNavigateUp;

  @override
  Widget build(BuildContext context) {
    final finder = context.watch<MissingSeasons>();
    final gutter = PlatformDetector.pageGutter(context);
    final open = <GappedSeries>[];
    final asked = <GappedSeries>[];
    final leftOut = <GappedSeries>[];
    for (final series in finder.series) {
      if (finder.isLeftOut(series)) {
        leftOut.add(series);
      } else {
        (series.missing.isNotEmpty || finder.isJustAsked(series) ? open : asked).add(series);
      }
    }
    final tk = tokens(context);
    return SliverMainAxisGroup(
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(gutter, 24, gutter, 0),
          sliver: SliverToBoxAdapter(
            child: _Summary(
              shown: open,
              focusNode: firstFocusNode,
              onNavigateLeft: onNavigateLeft,
              onNavigateUp: onNavigateUp,
            ),
          ),
        ),
        if (open.isNotEmpty) ...[
          const SliverToBoxAdapter(child: SizedBox(height: 20)),
          _GapGrid(series: open, onNavigateLeft: onNavigateLeft),
        ],
        if (asked.isNotEmpty) ...[_heading(t.requests.stepAsked, asked.length, gutter), _GapGrid(series: asked)],
        if (leftOut.isNotEmpty) ...[
          _heading(t.missingSeasons.leftOut, leftOut.length, gutter),
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: gutter),
            sliver: SliverToBoxAdapter(
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final series in leftOut)
                    Tooltip(
                      message: t.missingSeasons.bringBack,
                      child: FocusableButton(
                        onPressed: () => finder.leaveOut(series, leftOut: false),
                        child: TitlePill(
                          icon: Symbols.undo_rounded,
                          label: series.name,
                          onTap: () => finder.leaveOut(series, leftOut: false),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
        if (finder.unknown.isNotEmpty && !finder.checking)
          SliverPadding(
            padding: EdgeInsets.fromLTRB(gutter, 28, gutter, 0),
            sliver: SliverToBoxAdapter(
              child: Text(
                t.missingSeasons.unknown(names: finder.unknown.join(', ')),
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: tk.textMuted, fontSize: 13, height: 1.5),
              ),
            ),
          ),
      ],
    );
  }

  static Widget _heading(String text, int count, double gutter) => SliverPadding(
    padding: EdgeInsets.fromLTRB(gutter, 32, gutter, 14),
    sliver: SliverToBoxAdapter(child: WatchlistHeading(text, count: count)),
  );
}

/// The way to [MissingSeasonsView] from the page above it: the first series
/// with something missing, as a row.
class MissingSeasonsRow extends StatelessWidget {
  const MissingSeasonsRow({super.key, required this.onSeeAll, this.onNavigateLeft});

  final VoidCallback onSeeAll;
  final VoidCallback? onNavigateLeft;

  static const _shown = 10;

  @override
  Widget build(BuildContext context) {
    final finder = context.watch<MissingSeasons>();
    final series = [
      for (final each in finder.series)
        if (!finder.isLeftOut(each) && (each.missing.isNotEmpty || finder.isJustAsked(each))) each,
    ];
    if (series.isEmpty) return const SizedBox.shrink();
    final width = math.min(400.0, MediaQuery.sizeOf(context).width - 56);
    return RequestShelf(
      title: t.missingSeasons.title,
      height: GapCard.heightOf(context),
      count: math.min(_shown, series.length),
      onSeeAll: onSeeAll,
      itemBuilder: (context, index) => SizedBox(
        width: width,
        child: GapCard(
          key: ValueKey(series[index].tmdb),
          series: series[index],
          onNavigateLeft: index == 0 ? onNavigateLeft : null,
        ),
      ),
    );
  }
}

class _GapGrid extends StatelessWidget {
  const _GapGrid({required this.series, this.onNavigateLeft});

  final List<GappedSeries> series;
  final VoidCallback? onNavigateLeft;

  static const _widest = 560.0;
  static const _space = 16.0;

  @override
  Widget build(BuildContext context) => SliverPadding(
    padding: EdgeInsets.symmetric(horizontal: PlatformDetector.pageGutter(context)),
    sliver: SliverCrossAxisLayoutBuilder(
      builder: (context, extent) {
        final columns = math.max(1, (extent / _widest).ceil());
        return SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: _space,
            mainAxisSpacing: _space,
            mainAxisExtent: GapCard.heightOf(context),
          ),
          itemCount: series.length,
          itemBuilder: (context, index) => GapCard(
            key: ValueKey(series[index].tmdb),
            series: series[index],
            onNavigateLeft: index % columns == 0 ? onNavigateLeft : null,
          ),
        );
      },
    ),
  );
}

/// What is missing altogether, the button that asks for it, and the covers of
/// it all. They light up one after the other as they are asked for.
class _Summary extends StatelessWidget {
  const _Summary({required this.shown, this.focusNode, this.onNavigateLeft, this.onNavigateUp});

  final List<GappedSeries> shown;
  final FocusNode? focusNode;
  final VoidCallback? onNavigateLeft;
  final VoidCallback? onNavigateUp;

  static const _wide = 820.0;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final finder = context.watch<MissingSeasons>();
    final gaps = [
      for (final series in shown)
        for (final season in series.seasons)
          if (season.standing == SeasonStanding.missing ||
              (season.standing == SeasonStanding.asked && finder.isJustAsked(series)))
            (season: season, series: series),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= _wide;
        final words = _words(context, finder, wide: wide);
        final height = wide ? 164.0 : 108.0;
        final covers = gaps.isEmpty ? null : _Covers(gaps: gaps, height: height);
        return Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(tk.radiusLg),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [tk.auroraColors[1].withValues(alpha: 0.55), tk.auroraColors[0].withValues(alpha: 0.2)],
            ),
            border: Border.all(color: tk.text.withValues(alpha: 0.08)),
          ),
          child: Column(
            crossAxisAlignment: .stretch,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(wide ? 32 : 18, wide ? 28 : 18, wide ? 28 : 18, wide ? 28 : 18),
                child: wide
                    ? ConstrainedBox(
                        constraints: BoxConstraints(minHeight: height),
                        child: Row(
                          children: [
                            Expanded(flex: 5, child: words),
                            const SizedBox(width: 32),
                            Expanded(flex: 6, child: covers ?? const SizedBox.shrink()),
                          ],
                        ),
                      )
                    : Column(
                        crossAxisAlignment: .stretch,
                        children: [
                          if (covers != null) ...[covers, const SizedBox(height: 18)],
                          words,
                        ],
                      ),
              ),
              _Line(value: _progress(finder)),
            ],
          ),
        );
      },
    );
  }

  /// How far the look, or the asking, has come; null when there is neither.
  static double? _progress(MissingSeasons finder) {
    final ask = finder.askForAll;
    if (ask != null && !ask.isWaiting) return ask.series.isEmpty ? null : ask.done / ask.series.length;
    if (!finder.checking) return null;
    return finder.total == 0 ? 0 : finder.checked / finder.total;
  }

  /// A number stays on the line of what it counts.
  static String _together(String counted) => counted.replaceAll(' ', '\u00A0');

  Widget _words(BuildContext context, MissingSeasons finder, {required bool wide}) {
    final tk = tokens(context);
    final wanted = finder.wanted;
    final ask = finder.askForAll;
    final looking = t.missingSeasons.progress(done: finder.checked, total: finder.total);
    final counted = [
      if (finder.checking && finder.total > 0)
        '${t.missingSeasons.looking}: $looking'
      else if (finder.completeCount > 0)
        t.missingSeasons.complete(n: finder.completeCount),
    ].join();
    final (String title, String? more) = switch (ask) {
      SeasonAsk(isWaiting: true) => (
        t.missingSeasons.asking(seasons: t.missingSeasons.seasons(n: ask.seasons)),
        t.missingSeasons.askingHint,
      ),
      SeasonAsk() => (
        t.missingSeasons.asking(seasons: t.missingSeasons.seasons(n: ask.seasons)),
        t.missingSeasons.progress(
          done: ask.done,
          total: t.missingSeasons.series(n: ask.series.length),
        ),
      ),
      null when wanted.isNotEmpty => (
        t.missingSeasons.summary(
          seasons: _together(t.missingSeasons.seasons(n: wanted.fold(0, (sum, each) => sum + each.missing.length))),
          series: _together(t.missingSeasons.series(n: wanted.length)),
        ),
        [
          '${t.missingSeasons.episodes(n: wanted.fold(0, (sum, each) => sum + each.episodes))}.',
          if (counted.isNotEmpty) counted,
        ].join(' '),
      ),
      null when finder.checking => (t.missingSeasons.looking, finder.total == 0 ? null : looking),
      null when finder.failed || finder.checkedAt == null => (t.requests.loadFailed, null),
      null when finder.series.any((each) => !finder.isLeftOut(each)) => (t.missingSeasons.allAsked, counted),
      null when finder.series.isNotEmpty => (t.missingSeasons.allComplete, counted),
      null => (t.missingSeasons.allComplete, t.missingSeasons.allCompleteMessage),
    };
    void askForAll() => unawaited(_follow(context, finder.everything()));
    void lookAgain() => unawaited(finder.check(again: true));
    // Looking again is then all there is to press, and stands beside the words.
    final alone = ask == null && (wanted.isEmpty || !finder.canAskForAll);
    final buttons = [
      if (ask != null && ask.isWaiting)
        FocusableButton(
          focusNode: focusNode,
          onPressed: () => finder.takeBack(ask),
          onNavigateLeft: onNavigateLeft,
          onNavigateUp: onNavigateUp,
          child: GlassButton(
            onPressed: () => finder.takeBack(ask),
            child: _UndoLabel(ask: ask),
          ),
        )
      else if (ask != null)
        FocusableButton(
          focusNode: focusNode,
          onPressed: () => finder.stop(ask),
          onNavigateLeft: onNavigateLeft,
          onNavigateUp: onNavigateUp,
          child: GlassButton(onPressed: () => finder.stop(ask), child: Text(t.missingSeasons.stop)),
        )
      else ...[
        if (!alone) ...[
          FocusableButton(
            focusNode: focusNode,
            onPressed: askForAll,
            onNavigateLeft: onNavigateLeft,
            onNavigateUp: onNavigateUp,
            child: AuroraButton(
              onPressed: askForAll,
              child: Row(
                mainAxisSize: .min,
                children: [
                  const AppIcon(Symbols.add_to_queue_rounded, size: 22),
                  const SizedBox(width: 10),
                  Text(t.missingSeasons.requestAll),
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
        ],
        FocusableButton(
          focusNode: alone ? focusNode : null,
          onPressed: finder.checking ? null : lookAgain,
          onNavigateUp: onNavigateUp,
          child: GlassButton(
            round: true,
            tooltip: t.missingSeasons.again,
            onPressed: finder.checking ? null : lookAgain,
            child: AppIcon(Symbols.refresh_rounded, semanticLabel: t.missingSeasons.again),
          ),
        ),
      ],
    ];
    final text = Column(
      mainAxisSize: .min,
      crossAxisAlignment: .start,
      children: [
        Text(
          title,
          style: TextStyle(
            color: tk.text,
            fontSize: wide ? 26 : 20,
            height: 1.2,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.4,
          ),
        ),
        if (more != null && more.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(more, style: TextStyle(color: tk.textMuted, fontSize: 14, height: 1.45)),
        ],
      ],
    );
    if (alone) {
      return Row(
        children: [
          Flexible(fit: wide ? FlexFit.loose : FlexFit.tight, child: text),
          SizedBox(width: wide ? 24 : 14),
          ...buttons,
        ],
      );
    }
    return Column(
      mainAxisSize: .min,
      crossAxisAlignment: .start,
      children: [
        text,
        const SizedBox(height: 20),
        Row(mainAxisSize: .min, children: buttons),
      ],
    );
  }
}

/// A thin line along the bottom that fills while something is going on.
class _Line extends StatelessWidget {
  const _Line({required this.value});

  final double? value;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return SizedBox(
      height: 3,
      child: AnimatedOpacity(
        opacity: value == null ? 0 : 1,
        duration: tk.slow,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: value ?? 1),
          duration: tk.slow,
          curve: Curves.easeOut,
          builder: (context, value, child) => FractionallySizedBox(
            alignment: AlignmentDirectional.centerStart,
            widthFactor: value.clamp(0.0, 1.0),
            child: child,
          ),
          child: DecoratedBox(decoration: BoxDecoration(gradient: tk.auroraLine)),
        ),
      ),
    );
  }
}

/// Covers of what is missing, as many as fit, taken from all of it alike.
class _Covers extends StatelessWidget {
  const _Covers({required this.gaps, required this.height});

  final List<({ShelfSeason season, GappedSeries series})> gaps;
  final double height;

  static const _gap = 6.0;
  static const _narrowest = 34.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final fits = math.max(1, ((constraints.maxWidth + _gap) / (_narrowest + _gap)).floor());
      final count = math.min(fits, gaps.length);
      final width = math.min(height * 2 / 3, (constraints.maxWidth - _gap * (count - 1)) / count);
      return ExcludeSemantics(
        child: SizedBox(
          height: height,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              for (var place = 0; place < count; place++)
                () {
                  final (:season, :series) = gaps[place * gaps.length ~/ count];
                  return Padding(
                    padding: EdgeInsets.only(left: place == 0 ? 0 : _gap),
                    child: Tooltip(
                      message: '${series.name}: ${seasonState(season)}',
                      child: SizedBox(
                        width: width,
                        height: height,
                        child: SeasonBox(
                          key: ValueKey((series.tmdb, season.number)),
                          season: season,
                          height: height,
                          fallbackUrl: series.listing.posterUrl,
                        ),
                      ),
                    ),
                  );
                }(),
            ],
          ),
        ),
      );
    },
  );
}

/// The word for taking it back, in a ring that runs out with the time for it.
class _UndoLabel extends StatelessWidget {
  const _UndoLabel({required this.ask});

  final SeasonAsk ask;

  @override
  Widget build(BuildContext context) {
    final left = ask.patience - DateTime.now().difference(ask.madeAt);
    final share = (left.inMilliseconds / ask.patience.inMilliseconds).clamp(0.0, 1.0);
    return Row(
      mainAxisSize: .min,
      children: [
        TweenAnimationBuilder<double>(
          tween: Tween(begin: share, end: 0),
          duration: left.isNegative ? Duration.zero : left,
          builder: (context, value, _) => SizedBox.square(
            dimension: 16,
            child: CircularProgressIndicator(value: value, strokeWidth: 2.4, color: tokens(context).text),
          ),
        ),
        const SizedBox(width: 9),
        Text(t.requests.takeBack),
      ],
    );
  }
}

/// A series, its seasons on a shelf, and the button that asks for those that
/// are missing.
class GapCard extends StatefulWidget {
  const GapCard({super.key, required this.series, this.onNavigateLeft});

  final GappedSeries series;
  final VoidCallback? onNavigateLeft;

  static const _shelf = 96.0;
  static const _controls = 36.0;
  static const _padding = 18.0;

  static double heightOf(BuildContext context) =>
      2 * _padding + 14 + _shelf + 10 + 12 + _controls + MediaQuery.textScalerOf(context).scale(64) + 2;

  @override
  State<GapCard> createState() => _GapCardState();
}

class _GapCardState extends State<GapCard> {
  ShelfSeason? _pointed;
  bool _opening = false;

  Future<void> _open() async {
    if (_opening) return;
    _opening = true;
    try {
      final items = await context.read<ServerTitles>().items([widget.series.title.id]);
      if (!mounted) return;
      if (items.firstOrNull case final item?) {
        await navigateToMediaItem(context, item);
        return;
      }
      showErrorSnackBar(context, t.requests.loadFailed);
    } catch (error, stackTrace) {
      appLogger.w('Missing seasons: the series could not be opened', error: error, stackTrace: stackTrace);
      if (mounted) showErrorSnackBar(context, t.requests.loadFailed);
    } finally {
      _opening = false;
    }
  }

  String _caption() {
    final series = widget.series;
    // The one pointed at may have changed since.
    final pointed = series.seasons.where((season) => season.number == _pointed?.number).firstOrNull;
    if (pointed != null) return seasonState(pointed);
    String told(List<ShelfSeason> seasons, String Function(int n, String list) words) =>
        words(seasons.length, seasonList(seasons));
    return [
      if (series.missing.isNotEmpty) told(series.missing, (n, list) => t.missingSeasons.missing(n: n, list: list)),
      if (series.asked.isNotEmpty) told(series.asked, (n, list) => t.missingSeasons.asked(n: n, list: list)),
      if (series.failed.isNotEmpty) told(series.failed, (n, list) => t.missingSeasons.failed(n: n, list: list)),
    ].join('. ');
  }

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final series = widget.series;
    final finder = context.watch<MissingSeasons>();
    final here = series.seasons.where(
      (season) => season.standing == SeasonStanding.onServer || season.standing == SeasonStanding.partly,
    );
    final panel = Color.alphaBlend(tk.auroraColors[1].withValues(alpha: 0.3), tk.bg);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: panel,
        borderRadius: BorderRadius.circular(tk.radiusMd),
        border: Border.all(color: tk.text.withValues(alpha: 0.08)),
      ),
      child: Stack(
        children: [
          if (series.listing.backdropUrl case final url?)
            Positioned(
              top: 0,
              right: 0,
              child: _Backdrop(url: url, panel: panel),
            ),
          Padding(
            padding: const EdgeInsets.all(GapCard._padding),
            child: Column(
              crossAxisAlignment: .start,
              children: [
                FocusableWrapper(
                  semanticLabel: '${series.name}, ${_caption()}',
                  borderRadius: tk.radiusXs,
                  disableScale: true,
                  onSelect: _open,
                  onNavigateLeft: widget.onNavigateLeft,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _open,
                      child: SizedBox(
                        width: double.infinity,
                        child: Column(
                          crossAxisAlignment: .start,
                          children: [
                            Text(
                              series.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: tk.text, fontSize: 17, height: 1.25, fontWeight: FontWeight.w800),
                            ),
                            Text(
                              t.missingSeasons.have(have: here.length, total: series.seasons.length),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: tk.textMuted, fontSize: 13, height: 1.5),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                SeasonShelf(
                  seasons: series.seasons,
                  height: GapCard._shelf,
                  fallbackUrl: series.listing.posterUrl,
                  onPointedAt: (season) => setState(() => _pointed = season),
                ),
                const SizedBox(height: 10),
                Text(
                  _caption(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: tk.text, fontSize: 13, height: 1.4, fontWeight: FontWeight.w600),
                ),
                const Spacer(),
                SizedBox(height: GapCard._controls, child: _controls(context, finder)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _controls(BuildContext context, MissingSeasons finder) {
    final series = widget.series;
    final ask = finder.askOf(series);
    void request() => unawaited(_follow(context, finder.ask(series)));
    void leaveOut() => finder.leaveOut(series, leftOut: true);
    final Widget main;
    if (ask != null && ask.isWaiting) {
      main = FocusableButton(
        onPressed: () => finder.takeBack(ask),
        onNavigateLeft: widget.onNavigateLeft,
        child: GlassButton(
          size: GapCard._controls,
          onPressed: () => finder.takeBack(ask),
          child: _UndoLabel(ask: ask),
        ),
      );
    } else if (series.missing.isEmpty) {
      main = TitlePill(icon: Symbols.schedule_rounded, label: t.seerr.statusRequested);
    } else {
      final able = ask == null && finder.canAsk;
      main = FocusableButton(
        onPressed: able ? request : null,
        onNavigateLeft: widget.onNavigateLeft,
        child: TitlePill(
          filled: true,
          icon: Symbols.add_rounded,
          label: t.missingSeasons.request(n: series.missing.length),
          onTap: able ? request : null,
          busy: ask != null,
        ),
      );
    }
    return Row(
      children: [
        Expanded(
          child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: main),
        ),
        if (series.missing.isNotEmpty && ask == null)
          FocusableButton(
            onPressed: leaveOut,
            child: GlassButton(
              round: true,
              size: GapCard._controls,
              tooltip: t.missingSeasons.leaveOut,
              onPressed: leaveOut,
              child: AppIcon(Symbols.visibility_off_rounded, size: 18, semanticLabel: t.missingSeasons.leaveOut),
            ),
          ),
      ],
    );
  }
}

/// A picture of the series in the corner of its card, gone before it reaches
/// anything that has to be read.
class _Backdrop extends StatelessWidget {
  const _Backdrop({required this.url, required this.panel});

  final String url;
  final Color panel;

  static const _size = Size(300, 169);

  @override
  Widget build(BuildContext context) {
    Widget fade(Alignment from, Alignment to, double start) => DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: from,
          end: to,
          colors: [
            panel,
            panel.withValues(alpha: start),
          ],
        ),
      ),
    );
    return IgnorePointer(
      child: SizedBox.fromSize(
        size: _size,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // A little smaller than what covers it, or its edge shows as a line.
            Padding(
              padding: const EdgeInsets.only(left: 2, bottom: 2),
              child: OptimizedMediaImage(
                imagePath: url,
                width: _size.width,
                height: _size.height,
                alignment: kBackdropFocus,
                placeholder: (_, _) => const SizedBox.expand(),
                errorWidget: (_, _, _) => const SizedBox.expand(),
              ),
            ),
            fade(Alignment.centerLeft, Alignment.centerRight, 0.25),
            fade(Alignment.bottomCenter, Alignment.topCenter, 0),
          ],
        ),
      ),
    );
  }
}
