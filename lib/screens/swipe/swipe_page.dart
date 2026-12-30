import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../i18n/strings.g.dart';
import '../../media/media_item.dart';
import '../../media/media_server_client.dart';
import '../../swipe/clip_reel.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/media_image_helper.dart';
import '../../utils/tone_mapped_logo_image.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/fitting_title_text.dart';
import '../../widgets/home_stage.dart';
import '../../widgets/optimized_media_image.dart';
import '../what_next/watchlist_button.dart';
import 'swipe_layout.dart';

/// The picture that stands in for [title] until a piece of it plays.
String? stillOf(MediaItem title) => title.heroArtCandidates(containerAspectRatio: 16 / 9).firstOrNull;

/// A title on its page: its picture, and below it everything one can do.
class SwipePage extends StatelessWidget {
  const SwipePage({
    super.key,
    required this.title,
    required this.client,
    required this.layout,
    required this.page,
    required this.index,
    required this.clip,
    required this.onTapPicture,
    required this.sound,
    required this.onSound,
    required this.onPlayAnyway,
    required this.onPlay,
    required this.onDetails,
  });

  final MediaItem title;
  final MediaServerClient? client;
  final SwipeLayout layout;

  /// How far one has swiped, in pages.
  final ValueListenable<double> page;
  final int index;

  /// Null where no pieces play.
  final ReelClip? clip;
  final VoidCallback? onTapPicture;

  /// Whether there is sound, or null when there is nothing to hear.
  final bool? sound;
  final VoidCallback onSound;

  /// Given while the piece is held back to spare mobile data.
  final VoidCallback? onPlayAnyway;
  final VoidCallback onPlay;
  final VoidCallback onDetails;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned.fromRect(
        rect: layout.picture,
        child: _Picture(title: title, client: client, layout: layout, clip: clip, onTap: onTapPicture),
      ),
      if (clip case final clip?)
        Positioned(
          left: layout.picture.left,
          width: layout.picture.width,
          top: layout.picture.bottom + 8,
          height: 3,
          child: _ClipLine(clip: clip),
        ),
      Positioned.fromRect(
        rect: layout.words,
        // The words of two titles are never both readable.
        child: ValueListenableBuilder<double>(
          valueListenable: page,
          builder: (context, page, child) =>
              Opacity(opacity: (1 - (page - index).abs() * 2.2).clamp(0.0, 1.0), child: child),
          child: LayoutBuilder(builder: _buildWords),
        ),
      ),
    ],
  );

  Widget _buildWords(BuildContext context, BoxConstraints space) {
    final tk = tokens(context);
    final scaler = MediaQuery.textScalerOf(context);
    final tight = space.maxHeight < 260;
    final logoHeight = tight ? 52.0 : 74.0;
    final story = title.summary ?? '';
    final factsHeight = math.max(20.0, scaler.scale(21));
    const storySize = 15.0;
    final held = onPlayAnyway != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onDetails,
            child: LayoutBuilder(
              builder: (context, room) => ClipRect(
                child: OverflowBox(
                  alignment: Alignment.topLeft,
                  minHeight: 0,
                  // Where not even the name and the facts fit, they are cut off below.
                  maxHeight: math.max(room.maxHeight, logoHeight + 22 + factsHeight),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ClearLogoImage(
                        client: client,
                        logoPath: title.clearLogoPath,
                        width: math.min(space.maxWidth, 280),
                        height: logoHeight,
                        fallbackWidth: math.min(space.maxWidth, 420),
                        alignment: Alignment.bottomLeft,
                        logoToneTarget: logoToneTargetFor(surface: tk.bg, foreground: tk.text),
                        fallbackBuilder: (context) => FittingTitleText(
                          title.displayTitle,
                          alignment: Alignment.bottomLeft,
                          style: TextStyle(
                            color: tk.text,
                            fontSize: tight ? 28 : 34,
                            height: 1.06,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.8,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      // One line of them: a genre that does not fit is left out.
                      ClipRect(
                        child: SizedBox(
                          height: factsHeight,
                          child: MediaFacts(item: title, fontSize: 14),
                        ),
                      ),
                      if (story.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Flexible(
                          child: LayoutBuilder(
                            builder: (context, room) {
                              final lines = math.min(5, room.maxHeight ~/ (scaler.scale(storySize) * 1.5));
                              if (lines < 1) return const SizedBox.shrink();
                              return Text(
                                story,
                                maxLines: lines,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: tk.text.withValues(alpha: 0.78),
                                  fontSize: storySize,
                                  height: 1.5,
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        if (held) _buildHeld(context),
        const SizedBox(height: 16),
        _buildActions(),
      ],
    );
  }

  double get _buttonHeight => layout.wide && layout.words.width < 400 ? 44 : 50;

  Widget _buildHeld(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Row(
      children: [
        Expanded(
          child: Text(
            t.swipe.picturesOnly,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: tokens(context).textMuted, fontSize: 14, height: 1.35),
          ),
        ),
        const SizedBox(width: 12),
        GlassButton(size: 40, onPressed: onPlayAnyway, child: Text(t.swipe.playAnyway, maxLines: 1)),
      ],
    ),
  );

  Widget _buildActions() => Row(
    children: [
      Expanded(
        child: AuroraButton(
          height: _buttonHeight,
          expand: true,
          onPressed: onPlay,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const AppIcon(Symbols.play_arrow_rounded, fill: 1, size: 26),
              const SizedBox(width: 6),
              // Between so many buttons a long word gets smaller, not cut off.
              Flexible(
                child: FittedBox(fit: BoxFit.scaleDown, child: Text(t.common.play, maxLines: 1)),
              ),
            ],
          ),
        ),
      ),
      WatchlistButton(film: title, size: _buttonHeight),
      const SizedBox(width: 12),
      GlassButton(
        size: _buttonHeight,
        round: true,
        tooltip: t.cinema.moreInfo,
        onPressed: onDetails,
        child: const AppIcon(Symbols.info_rounded),
      ),
      if (sound case final sound?) ...[
        const SizedBox(width: 12),
        GlassButton(
          size: _buttonHeight,
          round: true,
          tooltip: sound ? t.swipe.soundOff : t.swipe.soundOn,
          onPressed: onSound,
          child: AppIcon(sound ? Symbols.volume_up_rounded : Symbols.volume_off_rounded, fill: 1),
        ),
      ],
    ],
  );
}

/// The still, then the film. The frame closes in on a wide film from above and
/// below, as the curtains of a cinema do, rather than show black bars.
class _Picture extends StatelessWidget {
  const _Picture({
    required this.title,
    required this.client,
    required this.layout,
    required this.clip,
    required this.onTap,
  });

  final MediaItem title;
  final MediaServerClient? client;
  final SwipeLayout layout;
  final ReelClip? clip;
  final VoidCallback? onTap;

  /// Some phones leave a few rows of rubbish below the picture of the decoder.
  static const _overhang = 1.012;

  @override
  Widget build(BuildContext context) {
    final clip = this.clip;
    if (clip == null) return _frame(context, null);
    return Semantics(
      button: true,
      label: title.displayTitle,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ListenableBuilder(listenable: clip, builder: (context, _) => _frame(context, clip)),
      ),
    );
  }

  Widget _frame(BuildContext context, ReelClip? clip) {
    final space = layout.picture.size;
    final player = clip?.player;
    final playing = clip?.showsFilm ?? false;
    final fit = layout.fit(clip?.aspect ?? space.aspectRatio / kKeptWidth);
    final still = OptimizedMediaImage(
      client: client,
      imagePath: stillOf(title),
      width: space.width,
      height: space.height,
      alignment: kBackdropFocus,
      imageType: ImageType.art,
    );
    return Center(
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: playing ? fit.height : space.height),
        duration: const Duration(milliseconds: 700),
        curve: Easing.emphasizedDecelerate,
        builder: (context, height, child) => SizedBox(
          width: space.width,
          height: height,
          child: ClipRRect(borderRadius: BorderRadius.circular(layout.wide ? 14 : 0), child: child),
        ),
        child: Stack(
          fit: StackFit.expand,
          alignment: Alignment.center,
          children: [
            if (player != null && clip!.hasPicture)
              OverflowBox(
                // Where an old, narrow film loses some of its height, more of
                // it goes from below than from the heads.
                alignment: const Alignment(0, -0.5),
                minWidth: 0,
                minHeight: 0,
                maxWidth: double.infinity,
                maxHeight: double.infinity,
                child: SizedBox(
                  width: fit.film.width,
                  height: fit.film.height * _overhang,
                  child: Builder(builder: player.build),
                ),
              ),
            AnimatedOpacity(
              opacity: playing ? 0 : 1,
              duration: const Duration(milliseconds: 450),
              child: OverflowBox(
                minHeight: space.height,
                maxHeight: space.height,
                child: _Drift(moving: clip?.state == ClipState.loading, child: still),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Comes a little closer while the film is on its way, so that waiting for it
/// does not look like nothing is happening.
class _Drift extends StatelessWidget {
  const _Drift({required this.moving, required this.child});

  final bool moving;
  final Widget child;

  @override
  Widget build(BuildContext context) => MediaQuery.disableAnimationsOf(context)
      ? child
      : AnimatedScale(
          scale: moving ? 1.07 : 1,
          duration: moving ? const Duration(seconds: 12) : const Duration(milliseconds: 700),
          curve: moving ? Curves.easeOutSine : Curves.easeOut,
          child: child,
        );
}

/// How far the piece has come; while it loads a light runs along the line.
class _ClipLine extends StatefulWidget {
  const _ClipLine({required this.clip});

  final ReelClip clip;

  @override
  State<_ClipLine> createState() => _ClipLineState();
}

class _ClipLineState extends State<_ClipLine> with SingleTickerProviderStateMixin {
  late final AnimationController _run = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));

  @override
  void initState() {
    super.initState();
    widget.clip.addListener(_follow);
    _follow();
  }

  @override
  void didUpdateWidget(_ClipLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.clip == widget.clip) return;
    oldWidget.clip.removeListener(_follow);
    widget.clip.addListener(_follow);
    _follow();
  }

  @override
  void dispose() {
    widget.clip.removeListener(_follow);
    _run.dispose();
    super.dispose();
  }

  void _follow() {
    if (widget.clip.state == ClipState.loading) {
      if (!_run.isAnimating) unawaited(_run.repeat());
    } else {
      _run.stop();
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final state = widget.clip.state;
    final shows = state != ClipState.still && state != ClipState.failed;
    return RepaintBoundary(
      child: AnimatedOpacity(
        opacity: shows ? 1 : 0,
        duration: tk.normal,
        child: ColoredBox(
          color: tk.text.withValues(alpha: 0.12),
          child: state == ClipState.loading
              ? AnimatedBuilder(
                  animation: _run,
                  builder: (context, _) => FractionallySizedBox(
                    alignment: Alignment(-1.8 + 3.6 * Curves.easeInOut.transform(_run.value), 0),
                    widthFactor: 0.28,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            tk.auroraLine.colors.last.withValues(alpha: 0),
                            tk.auroraLine.colors.last,
                            tk.auroraLine.colors.last.withValues(alpha: 0),
                          ],
                        ),
                      ),
                    ),
                  ),
                )
              : ValueListenableBuilder<double>(
                  valueListenable: widget.clip.progress,
                  builder: (context, progress, _) => TweenAnimationBuilder<double>(
                    // It hears from the film a few times a second.
                    tween: Tween(end: progress),
                    duration: const Duration(milliseconds: 280),
                    builder: (context, progress, _) => FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: progress,
                      child: DecoratedBox(decoration: BoxDecoration(gradient: tk.auroraLine)),
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

/// Says how to get to the next title, until someone has done it once.
class SwipeHint extends StatefulWidget {
  const SwipeHint({super.key, required this.visible});

  final bool visible;

  @override
  State<SwipeHint> createState() => _SwipeHintState();
}

class _SwipeHintState extends State<SwipeHint> with SingleTickerProviderStateMixin {
  late final AnimationController _rise = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _follow();
  }

  @override
  void didUpdateWidget(SwipeHint oldWidget) {
    super.didUpdateWidget(oldWidget);
    _follow();
  }

  void _follow() {
    final moves = widget.visible && !MediaQuery.disableAnimationsOf(context);
    if (moves == _rise.isAnimating) return;
    moves ? unawaited(_rise.repeat()) : _rise.stop();
  }

  @override
  void dispose() {
    _rise.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final muted = tokens(context).textMuted;
    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: widget.visible ? 1 : 0,
        duration: const Duration(milliseconds: 250),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedBuilder(
              animation: _rise,
              builder: (context, child) {
                final way = Curves.easeInOutCubic.transform(_rise.value);
                return Opacity(
                  opacity: _rise.isAnimating ? math.sin(way * math.pi) : 1,
                  child: Transform.translate(offset: Offset(0, 7 - 14 * way), child: child),
                );
              },
              child: AppIcon(Symbols.keyboard_arrow_up_rounded, size: 24, color: muted),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                t.swipe.next,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: muted, fontSize: 14, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
