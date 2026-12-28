import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../i18n/strings.g.dart';
import '../media/media_item.dart';
import '../media/media_item_types.dart';
import '../media/media_server_client.dart';
import '../providers/watch_state_store.dart';
import '../theme/aurora.dart';
import '../theme/mono_tokens.dart';
import '../utils/content_utils.dart';
import '../utils/formatters.dart';
import '../utils/media_image_helper.dart';
import '../utils/media_navigation_helper.dart';
import '../utils/tone_mapped_logo_image.dart';
import 'app_icon.dart';
import 'cycling_media_backdrop.dart';
import 'fitting_title_text.dart';
import 'optimized_media_image.dart';
import '../utils/platform_detector.dart';

/// Left edge shared by the stage and the rows under it.
const double kHomeGutter = PlatformDetector.desktopPageGutter;

/// Where a backdrop is held when it has to be cropped: faces sit in the upper
/// part of a still far more often than in its lower one.
const Alignment kBackdropFocus = Alignment(0, -0.7);

/// The featured titles at the top of a page: one fills the width with its
/// artwork, its name and its actions; the others wait at the lower right.
///
/// [index] and [progress] belong to whoever turns the pages.
class TitleStage extends StatelessWidget {
  const TitleStage({
    super.key,
    required this.items,
    required this.index,
    required this.progress,
    required this.height,
    required this.clientFor,
    required this.onSelected,
    this.active = true,
    this.blurArtwork,
    this.artworkTop = 0,
    this.hidesSummaryOf,
  });

  final List<MediaItem> items;
  final ValueListenable<int> index;
  final ValueListenable<double> progress;
  final double height;
  final MediaServerClient? Function(MediaItem item) clientFor;
  final ValueChanged<int> onSelected;

  /// Whether the page is showing; its artwork holds still otherwise.
  final bool active;
  final Widget Function(Widget artwork)? blurArtwork;

  /// Where the picture starts, for a page whose own controls lie over the top
  /// of the stage. The picture emerges from behind them instead of having
  /// them drawn across its faces.
  final double artworkTop;
  final bool Function(MediaItem item)? hidesSummaryOf;

  static const _compactWidth = 720.0;
  static const _deckGap = 32.0;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final compact = width < _compactWidth;
          return ValueListenableBuilder<int>(
            valueListenable: index,
            builder: (context, index, _) {
              final current = index.clamp(0, items.length - 1);
              final item = items[current];
              return Stack(
                clipBehavior: Clip.none,
                fit: StackFit.expand,
                children: [
                  IgnorePointer(child: _buildArtwork(context, item, width)),
                  if (compact)
                    _buildCompact(context, item, current)
                  else
                    _buildWide(context, item, current, width - 2 * kHomeGutter),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildWide(BuildContext context, MediaItem item, int current, double width) {
    final detailsWidth = math.min(580.0, items.length > 1 ? width * 0.56 : width);
    return Positioned(
      left: kHomeGutter,
      right: kHomeGutter,
      bottom: 52,
      child: Row(
        crossAxisAlignment: .end,
        children: [
          SizedBox(width: detailsWidth, child: _details(item, centered: false)),
          const SizedBox(width: _deckGap),
          if (items.length > 1)
            Expanded(
              child: Align(
                alignment: Alignment.bottomRight,
                child: StageDeck(
                  items: items,
                  index: current,
                  progress: progress,
                  clientFor: clientFor,
                  onSelected: onSelected,
                  maxWidth: width - detailsWidth - _deckGap,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildCompact(BuildContext context, MediaItem item, int current) => Positioned(
    left: 20,
    right: 20,
    bottom: 14,
    child: Column(
      mainAxisSize: .min,
      children: [
        _details(item, centered: true),
        if (items.length > 1) ...[
          const SizedBox(height: 16),
          StageMarks(count: items.length, index: current, progress: progress, onSelected: onSelected),
        ],
      ],
    ),
  );

  Widget _details(MediaItem item, {required bool centered}) => StageDetails(
    item: item,
    client: clientFor(item),
    hideSummary: hidesSummaryOf?.call(item) ?? false,
    centered: centered,
    summaryLines: height < 620 ? 2 : 3,
    logoHeight: centered
        ? 92
        : height < 620
        ? 96
        : 130,
  );

  /// The picture keeps its own shape as far as it can: on a wide window it
  /// stands at the right and dissolves into the page, rather than being blown
  /// up until heads leave the frame.
  Widget _buildArtwork(BuildContext context, MediaItem item, double width) {
    final artHeight = height - artworkTop;
    final art = math.min(width, math.max(artHeight * 16 / 9, width * 0.74));
    final tk = tokens(context);
    final aspectRatio = art / artHeight;
    final backdrop = CyclingMediaBackdrop(
      key: ValueKey(item.globalKey),
      mediaKey: item.globalKey,
      imagePaths: item.heroRotationPaths(containerAspectRatio: aspectRatio),
      fallbackImagePaths: item.heroArtCandidates(containerAspectRatio: aspectRatio),
      client: clientFor(item),
      active: active,
      width: art,
      height: artHeight,
      alignment: kBackdropFocus,
      fallbackColor: Colors.transparent,
    );
    final fadesLeft = art < width;
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (bounds) => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          if (artworkTop > 0) Colors.transparent else Colors.black,
          Colors.black,
          Colors.black,
          Colors.transparent,
        ],
        stops: [artworkTop / height, (artworkTop + 56) / height, 0.6, 1],
      ).createShader(bounds),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Align(
            alignment: Alignment.bottomRight,
            child: SizedBox(
              width: art,
              height: artHeight,
              child: _maybeFadeLeft(
                fadesLeft,
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 700),
                  switchInCurve: Curves.easeInOut,
                  switchOutCurve: Curves.easeInOut,
                  layoutBuilder: (current, previous) => Stack(fit: StackFit.expand, children: [...previous, ?current]),
                  child: KeyedSubtree(key: ValueKey(item.globalKey), child: blurArtwork?.call(backdrop) ?? backdrop),
                ),
              ),
            ),
          ),
          // Behind the text, and behind the page's own bar.
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: width < _compactWidth ? Alignment.bottomCenter : Alignment.centerLeft,
                end: width < _compactWidth ? Alignment.topCenter : Alignment.centerRight,
                colors: [tk.bg.withValues(alpha: 0.88), tk.bg.withValues(alpha: 0.5), tk.bg.withValues(alpha: 0)],
                stops: const [0, 0.36, 0.66],
              ),
            ),
          ),
          Align(
            alignment: Alignment.topCenter,
            child: SizedBox(
              height: 130,
              width: double.infinity,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [tk.bg.withValues(alpha: 0.72), tk.bg.withValues(alpha: 0)],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _maybeFadeLeft(bool fades, Widget child) => fades
      ? ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) =>
              const LinearGradient(colors: [Colors.transparent, Colors.black], stops: [0, 0.42]).createShader(bounds),
          child: child,
        )
      : child;
}

/// Turns the pages of a [TitleStage].
class StageRotation {
  StageRotation({this.dwell = const Duration(seconds: 9)});

  final Duration dwell;
  final ValueNotifier<int> index = ValueNotifier(0);
  final ValueNotifier<double> progress = ValueNotifier(0);

  static const _tick = Duration(milliseconds: 200);
  Timer? _timer;
  int _count = 0;

  /// Runs over [count] titles while [running]; keeps its place otherwise.
  void update({required int count, required bool running}) {
    if (count != _count) {
      _count = count;
      if (index.value >= count) index.value = 0;
      progress.value = 0;
    }
    if (!running || count < 2) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    _timer ??= Timer.periodic(_tick, (_) {
      final next = progress.value + _tick.inMilliseconds / dwell.inMilliseconds;
      if (next < 1) {
        progress.value = next;
      } else {
        show((index.value + 1) % _count);
      }
    });
  }

  void show(int page) {
    progress.value = 0;
    index.value = page;
  }

  void dispose() {
    _timer?.cancel();
    index.dispose();
    progress.dispose();
  }
}

/// Name, facts, a line of story and the actions of the title on stage. A
/// change of [item] rises in as the old one falls away.
class StageDetails extends StatelessWidget {
  const StageDetails({
    super.key,
    required this.item,
    required this.client,
    required this.hideSummary,
    this.centered = false,
    this.summaryLines = 3,
    this.logoHeight = 130,
  });

  final MediaItem item;
  final MediaServerClient? client;
  final bool hideSummary;
  final bool centered;
  final int summaryLines;
  final double logoHeight;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 650),
      reverseDuration: const Duration(milliseconds: 180),
      switchInCurve: Easing.emphasizedDecelerate,
      switchOutCurve: Curves.easeIn,
      layoutBuilder: (current, previous) =>
          Stack(alignment: centered ? Alignment.bottomCenter : Alignment.bottomLeft, children: [...previous, ?current]),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween(begin: const Offset(0, 0.10), end: Offset.zero).animate(animation),
          child: child,
        ),
      ),
      child: KeyedSubtree(key: ValueKey(item.globalKey), child: _buildDetails(context)),
    );
  }

  Widget _buildDetails(BuildContext context) {
    final tk = tokens(context);
    final fresh = context.withFreshWatchState(item);
    final title = item.grandparentTitle ?? item.displayTitle;
    final episode = item.isEpisode && item.parentIndex != null && item.index != null
        ? 'S${item.parentIndex} E${item.index} · ${item.title ?? ''}'
        : null;
    final summary = item.summary;
    final minutesLeft = fresh.hasActiveProgress ? ((fresh.durationMs! - fresh.viewOffsetMs!) / 60000).round() : null;
    final titleAlignment = centered ? Alignment.bottomCenter : Alignment.bottomLeft;
    final textAlign = centered ? TextAlign.center : TextAlign.start;
    final buttonHeight = centered ? 46.0 : 52.0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: centered ? CrossAxisAlignment.center : CrossAxisAlignment.start,
      children: [
        ClearLogoImage(
          client: client,
          logoPath: item.clearLogoPath,
          width: centered ? 280 : 420,
          height: logoHeight,
          fallbackWidth: 580,
          alignment: titleAlignment,
          logoToneTarget: logoToneTargetFor(surface: tk.bg, foreground: tk.text),
          fallbackBuilder: (context) => FittingTitleText(
            title,
            style: TextStyle(
              color: tk.text,
              fontSize: centered ? 40 : 58,
              height: 1.02,
              fontWeight: FontWeight.w800,
              letterSpacing: centered ? -1.0 : -1.8,
            ),
            alignment: titleAlignment,
          ),
        ),
        SizedBox(height: centered ? 12 : 18),
        MediaFacts(item: item, fontSize: centered ? 13 : 14, centered: centered),
        if (episode != null) ...[
          const SizedBox(height: 12),
          Text(
            episode,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: textAlign,
            style: TextStyle(color: tk.text, fontSize: centered ? 14 : 16, fontWeight: FontWeight.w700),
          ),
        ],
        if (!hideSummary && !centered && summary != null && summary.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            summary,
            maxLines: summaryLines,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: tk.text.withValues(alpha: 0.78), fontSize: 15.5, height: 1.5),
          ),
        ],
        SizedBox(height: centered ? 16 : 24),
        // Wraps rather than run into what stands beside it: a resume label
        // takes twice the room of a play label, more in some languages.
        Wrap(
          spacing: 12,
          runSpacing: 10,
          alignment: centered ? WrapAlignment.center : WrapAlignment.start,
          children: [
            AuroraButton(
              height: buttonHeight,
              onPressed: () => navigateToMediaItem(context, fresh, playDirectly: true),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const AppIcon(Symbols.play_arrow_rounded, fill: 1, size: 28),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      minutesLeft == null
                          ? t.common.play
                          : '${t.common.resume} · ${t.discover.minutesLeft(minutes: minutesLeft)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            GlassButton(
              size: buttonHeight,
              onPressed: () => navigateToMediaItem(context, item),
              child: Text(t.cinema.moreInfo, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
      ],
    );
  }
}

/// Rating, year, length, age rating and genres on one line.
class MediaFacts extends StatelessWidget {
  const MediaFacts({super.key, required this.item, this.fontSize = 14, this.maxGenres = 2, this.centered = false});

  final MediaItem item;
  final double fontSize;
  final int maxGenres;
  final bool centered;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final style = TextStyle(color: tk.text.withValues(alpha: 0.82), fontSize: fontSize, fontWeight: FontWeight.w600);
    final rating = item.rating;
    final facts = [
      if (item.year != null) '${item.year}',
      if (item.durationMs != null && !item.isShow) formatDurationTextual(item.durationMs!),
      ...?item.genres?.take(maxGenres),
    ];
    return Wrap(
      spacing: 12,
      runSpacing: 6,
      alignment: centered ? WrapAlignment.center : WrapAlignment.start,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (rating != null)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ShaderMask(
                blendMode: BlendMode.srcIn,
                shaderCallback: (bounds) => tk.auroraLine.createShader(bounds),
                child: AppIcon(Symbols.star_rounded, fill: 1, size: fontSize + 5),
              ),
              const SizedBox(width: 4),
              Text(formatRating(rating), style: style.copyWith(color: tk.text)),
            ],
          ),
        if (item.contentRating case final contentRating?)
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border.all(color: tk.text.withValues(alpha: 0.35)),
              borderRadius: BorderRadius.circular(5),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              child: Text(formatContentRating(contentRating), style: style.copyWith(fontSize: fontSize - 2)),
            ),
          ),
        for (final fact in facts) Text(fact, style: style),
      ],
    );
  }
}

/// The other featured titles as a hand of small stills. The current one is
/// lit and its edge fills while it is on stage; clicking one brings it on.
///
/// Shows as many as fit in [maxWidth], and [StageMarks] where that is hardly
/// any, so that it never reaches the text beside it.
class StageDeck extends StatelessWidget {
  const StageDeck({
    super.key,
    required this.items,
    required this.index,
    required this.progress,
    required this.clientFor,
    required this.onSelected,
    required this.maxWidth,
  });

  final List<MediaItem> items;
  final int index;
  final ValueListenable<double> progress;
  final MediaServerClient? Function(MediaItem item) clientFor;
  final ValueChanged<int> onSelected;
  final double maxWidth;

  static const _gap = 10.0;
  static const _fewest = 3;

  @override
  Widget build(BuildContext context) {
    final others = ((maxWidth - _DeckCard.selectedWidth - _gap) / (_DeckCard.width + _gap)).floor();
    final shown = math.min(items.length, others + 1);
    if (shown < math.min(_fewest, items.length)) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 20),
        child: StageMarks(count: items.length, index: index, progress: progress, onSelected: onSelected),
      );
    }
    final first = (index - shown ~/ 2).clamp(0, items.length - shown);
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (final (i, item) in items.indexed.skip(first).take(shown))
          Padding(
            key: ValueKey(item.globalKey),
            padding: const EdgeInsets.only(left: _gap),
            child: _DeckCard(
              item: item,
              client: clientFor(item),
              selected: i == index,
              progress: progress,
              onTap: () => onSelected(i),
            ),
          ),
      ],
    );
  }
}

/// A short bar for each featured title; the current one fills as it plays.
class StageMarks extends StatelessWidget {
  const StageMarks({
    super.key,
    required this.count,
    required this.index,
    required this.progress,
    required this.onSelected,
  });

  final int count;
  final int index;
  final ValueListenable<double> progress;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < count; i++)
          MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onSelected(i),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 8),
                child: AnimatedContainer(
                  duration: tk.expressive,
                  curve: Easing.emphasizedDecelerate,
                  width: i == index ? 34 : 12,
                  height: 4,
                  clipBehavior: Clip.antiAlias,
                  alignment: Alignment.centerLeft,
                  decoration: BoxDecoration(
                    color: tk.text.withValues(alpha: 0.28),
                    borderRadius: BorderRadius.circular(2),
                  ),
                  child: i != index
                      ? null
                      : ValueListenableBuilder(
                          valueListenable: progress,
                          builder: (context, value, _) => FractionallySizedBox(
                            widthFactor: value.clamp(0.0, 1.0),
                            heightFactor: 1,
                            child: DecoratedBox(decoration: BoxDecoration(gradient: tk.auroraLine)),
                          ),
                        ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _DeckCard extends StatefulWidget {
  const _DeckCard({
    required this.item,
    required this.client,
    required this.selected,
    required this.progress,
    required this.onTap,
  });

  final MediaItem item;
  final MediaServerClient? client;
  final bool selected;
  final ValueListenable<double> progress;
  final VoidCallback onTap;

  static const width = 104.0;
  static const selectedWidth = 152.0;

  @override
  State<_DeckCard> createState() => _DeckCardState();
}

class _DeckCardState extends State<_DeckCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final width = widget.selected ? _DeckCard.selectedWidth : _DeckCard.width;
    final paths = widget.item.heroArtCandidates(containerAspectRatio: 16 / 9);
    return Semantics(
      button: true,
      selected: widget.selected,
      label: widget.item.grandparentTitle ?? widget.item.displayTitle,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: tk.expressive,
            curve: Easing.emphasizedDecelerate,
            width: width,
            height: width * 9 / 16,
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              gradient: widget.selected ? tk.auroraLine : null,
              color: widget.selected ? null : tk.text.withValues(alpha: _hovered ? 0.6 : 0.16),
              borderRadius: BorderRadius.circular(12),
              boxShadow: widget.selected
                  ? [BoxShadow(color: tk.auroraColors[1].withValues(alpha: 0.45), blurRadius: 22)]
                  : null,
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  OptimizedMediaImage(
                    client: widget.client,
                    imagePath: paths.firstOrNull,
                    width: 152,
                    height: 86,
                    imageType: ImageType.art,
                  ),
                  AnimatedOpacity(
                    opacity: widget.selected || _hovered ? 0 : 0.45,
                    duration: tk.normal,
                    child: ColoredBox(color: tk.bg),
                  ),
                  if (widget.selected)
                    Align(
                      alignment: Alignment.bottomLeft,
                      child: AnimatedBuilder(
                        animation: widget.progress,
                        builder: (context, _) => FractionallySizedBox(
                          widthFactor: widget.progress.value.clamp(0.0, 1.0),
                          child: SizedBox(
                            height: 3,
                            child: DecoratedBox(decoration: BoxDecoration(gradient: tk.auroraLine)),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Height of a [TitleStage] in a window of [size]: most of a desktop window,
/// with the first row in sight, and less of a phone, held upright or not.
double stageHeight(Size size) => size.width < TitleStage._compactWidth
    ? (size.height * 0.62).clamp(320.0, 520.0)
    : (size.height * 0.80).clamp(500.0, 980.0);
