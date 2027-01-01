import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../i18n/app_locale_utils.dart';
import '../../i18n/server_names.dart';
import '../../i18n/strings.g.dart';
import '../../media/ids.dart';
import '../../media/media_item.dart';
import '../../media/year_review.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/formatters.dart';
import '../../utils/media_image_helper.dart';
import '../../utils/media_navigation_helper.dart';
import '../../utils/provider_extensions.dart';
import '../../widgets/home_stage.dart' show kBackdropFocus;
import '../../widgets/optimized_media_image.dart';

/// One page of the review: what it shows and the title behind it.
class ReviewPage {
  const ReviewPage({required this.build, this.backdrop});

  final WidgetBuilder build;
  final MediaItem? backdrop;
}

/// The pages [review] has something to say on.
List<ReviewPage> reviewPages(YearReview review, {required Map<String, MediaItem> titles, required String name}) {
  final film = review.topFilms.map((film) => titles[film.id]).nonNulls.firstOrNull;
  final series = review.topSeries.map((series) => titles[series.id]).nonNulls.firstOrNull;
  // Over all years the months say nothing.
  final hasMonths = review.year != null && review.busiestMonth != null;
  return [
    ReviewPage(backdrop: series ?? film, build: (_) => _HoursPage(review)),
    if (hasMonths) ReviewPage(build: (_) => _MonthsPage(review)),
    if (review.topFilms.isNotEmpty)
      ReviewPage(
        backdrop: film,
        build: (_) => _TitlesPage(
          heading: t.yearReview.topFilms,
          titles: [
            for (final film in review.topFilms)
              (name: film.name, detail: film.year == null ? '' : '${film.year}', item: titles[film.id]),
          ],
        ),
      ),
    if (review.topSeries.isNotEmpty)
      ReviewPage(
        backdrop: series,
        build: (_) => _TitlesPage(
          heading: t.yearReview.topSeries,
          titles: [
            for (final series in review.topSeries)
              (
                name: series.name,
                detail: [
                  if (series.episodes > 0) t.yearReview.episodes(n: series.episodes),
                  _time(series.watched),
                ].join(' · '),
                item: titles[series.id],
              ),
          ],
        ),
      ),
    if (review.genres.isNotEmpty) ReviewPage(build: (_) => _GenresPage(review)),
    ReviewPage(
      backdrop: film ?? series,
      build: (_) => _SummaryPage(review, name: name),
    ),
  ];
}

/// Whole hours, never days: the hours are what the pages compare.
String _time(Duration duration) => duration < const Duration(hours: 1)
    ? formatDurationTextual(duration.inMilliseconds)
    : t.yearReview.hours(n: (duration.inMinutes / 60).round());

/// The artwork behind a page, at rest in the background colour on the side
/// the text is on.
class ReviewBackdrop extends StatelessWidget {
  const ReviewBackdrop({super.key, required this.item});

  final MediaItem? item;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final item = this.item;
    final path = item?.artPath;
    return IgnorePointer(
      child: ExcludeSemantics(
        child: AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 700),
          child: item == null || path == null
              ? const SizedBox.expand()
              : LayoutBuilder(
                  key: ValueKey(path),
                  builder: (context, constraints) => Stack(
                    fit: StackFit.expand,
                    children: [
                      OptimizedMediaImage(
                        client: context.tryGetMediaClientForServer(serverIdOrNull(item.serverId)),
                        imagePath: path,
                        width: constraints.maxWidth,
                        height: constraints.maxHeight,
                        imageType: ImageType.art,
                        fit: BoxFit.cover,
                        alignment: kBackdropFocus,
                        placeholder: (_, _) => const SizedBox.shrink(),
                        errorWidget: (_, _, _) => const SizedBox.shrink(),
                      ),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [tk.bg.withValues(alpha: 0.62), tk.bg.withValues(alpha: 0.80), tk.bg],
                            stops: const [0, 0.5, 1],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}

/// Tells the parts of a page whether it is the one on screen, so they arrive
/// when it does.
class ReviewPageActive extends InheritedWidget {
  const ReviewPageActive({super.key, required this.active, required super.child});

  final bool active;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ReviewPageActive>()?.active ?? true;

  @override
  bool updateShouldNotify(ReviewPageActive oldWidget) => oldWidget.active != active;
}

/// Runs from 0 to 1 once the page is on screen, [order] steps after its first
/// part.
class _Arrive extends StatelessWidget {
  const _Arrive({required this.builder, this.order = 0, this.length = const Duration(milliseconds: 650)});

  final Widget Function(BuildContext context, double value) builder;
  final int order;
  final Duration length;

  static const _step = Duration(milliseconds: 90);

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return builder(context, 1);
    final wait = _step * order;
    final total = wait + length;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: ReviewPageActive.of(context) ? 1 : 0),
      duration: total,
      curve: Interval(wait.inMilliseconds / total.inMilliseconds, 1, curve: Easing.emphasizedDecelerate),
      builder: (context, value, _) => builder(context, value),
    );
  }
}

class _Rise extends StatelessWidget {
  const _Rise({required this.child, this.order = 0});

  final Widget child;
  final int order;

  @override
  Widget build(BuildContext context) => _Arrive(
    order: order,
    builder: (_, value) => Opacity(
      opacity: value,
      child: Transform.translate(offset: Offset(0, 28 * (1 - value)), child: child),
    ),
  );
}

/// Centres a page in its height, and lets it scroll where it is taller.
class _PageFrame extends StatelessWidget {
  const _PageFrame({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: constraints.maxHeight, minWidth: constraints.maxWidth),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: child),
        ),
      ),
    ),
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      text,
      style: TextStyle(
        fontSize: MediaQuery.sizeOf(context).width < 600 ? 32 : 48,
        height: 1.1,
        fontWeight: FontWeight.w800,
        letterSpacing: -1,
        color: tokens(context).text,
      ),
    ),
  );
}

TextStyle _bodyStyle(BuildContext context) => TextStyle(
  fontSize: MediaQuery.sizeOf(context).width < 600 ? 16 : 20,
  height: 1.4,
  color: tokens(context).textMuted,
);

class _HoursPage extends StatelessWidget {
  const _HoursPage(this.review);

  final YearReview review;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final size = MediaQuery.sizeOf(context);
    final inHours = review.watched >= const Duration(hours: 1);
    final amount = inHours ? (review.watched.inMinutes / 60).round() : review.watched.inMinutes;
    final days = review.watched.inDays;
    final number = NumberFormat.decimalPattern(LocaleSettings.currentLocale.intlLocaleName);
    final figure = math.min(size.width * 0.34, size.height * 0.36).clamp(96.0, 300.0);
    return _PageFrame(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Rise(
            child: _Heading(review.year == null ? t.yearReview.everything : t.yearReview.yours(year: review.year!)),
          ),
          Semantics(
            label: number.format(amount),
            excludeSemantics: true,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: _Arrive(
                order: 2,
                length: const Duration(milliseconds: 1500),
                builder: (_, value) => ShaderMask(
                  shaderCallback: (bounds) => LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      tk.text,
                      tk.accentFills ? tk.auroraLine.colors.last : Color.lerp(tk.text, tk.accent, 0.35)!,
                    ],
                  ).createShader(bounds),
                  child: Text(
                    number.format((amount * value).round()),
                    style: TextStyle(
                      fontSize: figure,
                      height: 1.05,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -figure * 0.04,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
          ),
          _Rise(
            order: 3,
            child: Text(
              inHours ? t.yearReview.hoursWatched(n: amount) : t.yearReview.minutesWatched(n: amount),
              style: _bodyStyle(context).copyWith(color: tk.text, fontWeight: FontWeight.w700, fontSize: 24),
            ),
          ),
          const SizedBox(height: 14),
          _Rise(
            order: 5,
            child: Text(
              [
                [
                  if (review.films > 0) t.yearReview.films(n: review.films),
                  if (review.episodes > 0) t.yearReview.episodes(n: review.episodes),
                ].join(' · '),
                if (days > 0) t.yearReview.fullDays(n: days),
              ].where((line) => line.isNotEmpty).join('\n'),
              style: _bodyStyle(context),
            ),
          ),
        ],
      ),
    );
  }
}

class _MonthsPage extends StatelessWidget {
  const _MonthsPage(this.review);

  final YearReview review;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final size = MediaQuery.sizeOf(context);
    final locale = LocaleSettings.currentLocale.intlLocaleName;
    final best = review.busiestMonth!;
    final most = review.months[best].inSeconds;
    final height = (size.height * 0.34).clamp(120.0, 340.0);
    String month(int index, DateFormat format) => format.format(DateTime(2024, index + 1));
    final long = DateFormat.MMMM(locale);
    final short = size.width < 600 ? DateFormat('LLLLL', locale) : DateFormat.MMM(locale);
    return _PageFrame(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Rise(child: _Heading(t.yearReview.busiestMonth(month: month(best, long)))),
          const SizedBox(height: 10),
          _Rise(
            order: 1,
            child: Text(t.yearReview.inMonth(time: _time(review.months[best])), style: _bodyStyle(context)),
          ),
          const SizedBox(height: 36),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 980),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var i = 0; i < 12; i++)
                  Expanded(
                    child: Tooltip(
                      message: '${month(i, long)}: ${_time(review.months[i])}',
                      child: Column(
                        children: [
                          _Arrive(
                            order: i,
                            builder: (_, value) => Container(
                              // An empty month keeps a trace of a bar.
                              height: math.max(3, height * review.months[i].inSeconds / most * value),
                              margin: EdgeInsets.symmetric(horizontal: size.width < 600 ? 3 : 7),
                              decoration: BoxDecoration(
                                color: i == best ? null : tk.text.withValues(alpha: 0.18),
                                gradient: i == best
                                    ? LinearGradient(
                                        begin: Alignment.bottomCenter,
                                        end: Alignment.topCenter,
                                        colors: tk.auroraLine.colors,
                                      )
                                    : null,
                                borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            month(i, short),
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: i == best ? FontWeight.w700 : FontWeight.w500,
                              color: i == best ? tk.text : tk.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

typedef _RankedTitle = ({String name, String detail, MediaItem? item});

/// Five titles in order. Side by side, the posters step down from the first;
/// on a phone the first stands over a list of the others.
class _TitlesPage extends StatelessWidget {
  const _TitlesPage({required this.heading, required this.titles});

  final String heading;
  final List<_RankedTitle> titles;

  static const _steps = [1.0, 0.86, 0.75, 0.66, 0.59];
  static const _gap = 24.0;
  static const _captionHeight = 86.0;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return _PageFrame(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Rise(child: _Heading(heading)),
          const SizedBox(height: 24),
          if (size.width < 600) _buildList(context) else _buildSteps(size.height),
        ],
      ),
    );
  }

  Widget _buildSteps(double screenHeight) => LayoutBuilder(
    builder: (context, constraints) {
      final room = constraints.maxWidth - _gap * (_steps.length - 1);
      final widest = room / _steps.reduce((a, b) => a + b);
      final width = math.min(widest, (screenHeight * 0.46).clamp(140.0, 480.0) / 1.5);
      return Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final (i, title) in titles.indexed) ...[
            if (i > 0) const SizedBox(width: _gap),
            SizedBox(
              width: width * _steps[i],
              child: _Rise(
                order: i + 1,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _Poster(title: title, width: width * _steps[i]),
                    const SizedBox(height: 10),
                    SizedBox(
                      height: _captionHeight,
                      child: _Caption(rank: i + 1, title: title),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      );
    },
  );

  Widget _buildList(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final (i, title) in titles.indexed)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _Rise(
            order: i + 1,
            child: Row(
              children: [
                _Poster(title: title, width: i == 0 ? 116 : 48),
                const SizedBox(width: 16),
                Expanded(
                  child: _Caption(rank: i + 1, title: title, large: i == 0),
                ),
              ],
            ),
          ),
        ),
    ],
  );
}

class _Caption extends StatelessWidget {
  const _Caption({required this.rank, required this.title, this.large = false});

  final int rank;
  final _RankedTitle title;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$rank. ${title.name}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: large ? 20 : 16, height: 1.25, fontWeight: FontWeight.w700, color: tk.text),
        ),
        if (title.detail.isNotEmpty)
          Text(
            title.detail,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13.5, height: 1.4, color: tk.textMuted),
          ),
      ],
    );
  }
}

/// A title's poster; opens the title.
class _Poster extends StatelessWidget {
  const _Poster({required this.title, required this.width});

  final _RankedTitle title;
  final double width;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final item = title.item;
    final poster = ClipRRect(
      borderRadius: BorderRadius.circular(width < 80 ? 6 : 12),
      child: SizedBox(
        width: width,
        height: width * 1.5,
        child: item == null
            ? ColoredBox(color: tk.text.withValues(alpha: 0.08))
            : OptimizedMediaImage(
                client: context.tryGetMediaClientForServer(serverIdOrNull(item.serverId)),
                imagePath: item.thumbPath,
                width: width,
                height: width * 1.5,
                imageType: ImageType.poster,
              ),
      ),
    );
    if (item == null) return poster;
    return Semantics(
      button: true,
      label: title.name,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(onTap: () => navigateToMediaItemDetails(context, item), child: poster),
      ),
    );
  }
}

class _GenresPage extends StatelessWidget {
  const _GenresPage(this.review);

  final YearReview review;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final compact = MediaQuery.sizeOf(context).width < 600;
    final most = review.genres.first.watched.inSeconds;
    return _PageFrame(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 980),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Rise(child: _Heading(t.yearReview.topGenre(genre: serverNameInAppLanguage(review.genres.first.name)))),
            const SizedBox(height: 32),
            for (final (i, genre) in review.genres.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 20),
                child: _Rise(
                  order: i + 1,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              serverNameInAppLanguage(genre.name),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: compact ? 17 : 20,
                                fontWeight: FontWeight.w600,
                                color: tk.text,
                              ),
                            ),
                          ),
                          Text(_time(genre.watched), style: TextStyle(fontSize: 15, color: tk.textMuted)),
                        ],
                      ),
                      const SizedBox(height: 8),
                      _Arrive(
                        order: i + 2,
                        length: const Duration(milliseconds: 900),
                        builder: (_, value) => FractionallySizedBox(
                          widthFactor: math.max(0.01, genre.watched.inSeconds / most * value),
                          child: Container(
                            height: 10,
                            decoration: BoxDecoration(
                              gradient: i == 0 ? tk.auroraLine : null,
                              color: i == 0 ? null : tk.text.withValues(alpha: 0.22),
                              borderRadius: BorderRadius.circular(5),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// All of it on one page, to take a picture of.
class _SummaryPage extends StatelessWidget {
  const _SummaryPage(this.review, {required this.name});

  final YearReview review;
  final String name;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final compact = MediaQuery.sizeOf(context).width < 600;
    final lists = [
      (t.yearReview.topFilms, [for (final film in review.topFilms) film.name]),
      (t.yearReview.topSeries, [for (final series in review.topSeries) series.name]),
      (t.libraries.tabs.genres, [for (final genre in review.genres) serverNameInAppLanguage(genre.name)]),
    ].where((list) => list.$2.isNotEmpty).toList();
    Widget list((String, List<String>) entry) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(entry.$1, style: TextStyle(fontSize: 14, color: tk.textMuted)),
        const SizedBox(height: 8),
        for (final (i, name) in entry.$2.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: i == 0 ? 20 : 16,
                height: 1.3,
                fontWeight: i == 0 ? FontWeight.w700 : FontWeight.w500,
                color: tk.text,
              ),
            ),
          ),
      ],
    );
    return _PageFrame(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1100),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Rise(
              child: _Heading(
                review.year == null
                    ? t.yearReview.summaryAll(name: name)
                    : t.yearReview.summary(name: name, year: review.year!),
              ),
            ),
            const SizedBox(height: 10),
            _Rise(
              order: 1,
              child: Text(
                [
                  _time(review.watched),
                  if (review.films > 0) t.yearReview.films(n: review.films),
                  if (review.episodes > 0) t.yearReview.episodes(n: review.episodes),
                ].join(' · '),
                style: _bodyStyle(context).copyWith(color: tk.text, fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(height: 32),
            _Rise(
              order: 2,
              child: compact
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final entry in lists)
                          Padding(padding: const EdgeInsets.only(bottom: 20), child: list(entry)),
                      ],
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final (i, entry) in lists.indexed) ...[
                          if (i > 0) const SizedBox(width: 40),
                          Expanded(child: list(entry)),
                        ],
                      ],
                    ),
            ),
            const SizedBox(height: 28),
            _Rise(
              order: 4,
              child: Text(t.yearReview.howCounted, style: TextStyle(fontSize: 13, height: 1.45, color: tk.textMuted)),
            ),
          ],
        ),
      ),
    );
  }
}
