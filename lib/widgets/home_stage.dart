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
import 'fitting_title_text.dart';
import 'optimized_media_image.dart';
import '../utils/platform_detector.dart';

/// Left edge shared by the stage and the rows under it.
const double kHomeGutter = PlatformDetector.desktopPageGutter;

/// The featured title on the desktop home page: name, facts, a line of story
/// and its actions. A change of [item] rises in as the old one falls away.
class StageDetails extends StatelessWidget {
  const StageDetails({super.key, required this.item, required this.client, required this.hideSummary});

  final MediaItem item;
  final MediaServerClient? client;
  final bool hideSummary;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 650),
      reverseDuration: const Duration(milliseconds: 180),
      switchInCurve: Easing.emphasizedDecelerate,
      switchOutCurve: Curves.easeIn,
      layoutBuilder: (current, previous) => Stack(alignment: Alignment.bottomLeft, children: [...previous, ?current]),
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
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 580),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClearLogoImage(
            client: client,
            logoPath: item.clearLogoPath,
            width: 420,
            height: 130,
            fallbackWidth: 580,
            alignment: Alignment.bottomLeft,
            logoToneTarget: logoToneTargetFor(surface: tk.bg, foreground: tk.text),
            fallbackBuilder: (context) => FittingTitleText(
              title,
              style: TextStyle(
                color: tk.text,
                fontSize: 58,
                height: 1.02,
                fontWeight: FontWeight.w800,
                letterSpacing: -1.8,
              ),
              alignment: Alignment.bottomLeft,
            ),
          ),
          const SizedBox(height: 18),
          MediaFacts(item: item),
          if (episode != null) ...[
            const SizedBox(height: 12),
            Text(
              episode,
              style: TextStyle(color: tk.text, fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ],
          if (!hideSummary && summary != null && summary.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              summary,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: tk.text.withValues(alpha: 0.78), fontSize: 15.5, height: 1.5),
            ),
          ],
          const SizedBox(height: 26),
          Row(
            children: [
              AuroraButton(
                height: 52,
                onPressed: () => navigateToMediaItem(context, fresh, playDirectly: true),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const AppIcon(Symbols.play_arrow_rounded, fill: 1, size: 28),
                    const SizedBox(width: 8),
                    Text(
                      minutesLeft == null
                          ? t.common.play
                          : '${t.common.resume} · ${t.discover.minutesLeft(minutes: minutesLeft)}',
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              GlassButton(
                size: 52,
                onPressed: () => navigateToMediaItem(context, item),
                child: Text(t.cinema.moreInfo),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Rating, year, length, age rating and genres on one line.
class MediaFacts extends StatelessWidget {
  const MediaFacts({super.key, required this.item, this.fontSize = 14, this.maxGenres = 2});

  final MediaItem item;
  final double fontSize;
  final int maxGenres;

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
class StageDeck extends StatelessWidget {
  const StageDeck({
    super.key,
    required this.items,
    required this.index,
    required this.progress,
    required this.clientFor,
    required this.onSelected,
  });

  final List<MediaItem> items;
  final int index;
  final ValueListenable<double> progress;
  final MediaServerClient? Function(MediaItem item) clientFor;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (final (i, item) in items.indexed)
          Padding(
            padding: const EdgeInsets.only(left: 10),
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

  @override
  State<_DeckCard> createState() => _DeckCardState();
}

class _DeckCardState extends State<_DeckCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final width = widget.selected ? 152.0 : 104.0;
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
