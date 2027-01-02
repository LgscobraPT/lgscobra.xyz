import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../calendar/airing.dart';
import '../../services/device_performance.dart';
import '../../theme/mono_motion.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/media_image_helper.dart';
import '../../widgets/home_stage.dart';
import '../../widgets/optimized_media_image.dart';
import 'anime_scenes.dart';

/// The picture of a day: the cover while it is narrow, and the wide scene once
/// it has [open]ed. Its sides melt into whatever is next to it.
class DayPicture extends StatelessWidget {
  const DayPicture({
    super.key,
    required this.anime,
    required this.scene,
    required this.open,
    required this.light,
    required this.openSize,
    required this.coverWidth,
    required this.melt,
    this.onLost,
  });

  final CalendarAnime anime;
  final AnimeScene? scene;

  /// From 0, closed, to 1.
  final double open;
  final double light;

  /// The room there is once it is open. The pictures have that size all the
  /// time, and more or less of them shows.
  final Size openSize;

  /// The widest it gets while closed.
  final double coverWidth;

  /// How much of either side melts away.
  final double melt;

  /// Called where [scene] could not be fetched.
  final VoidCallback? onLost;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final size = constraints.biggest;
      final edge = (melt / size.width).clamp(0.0, 0.5);
      return ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (bounds) {
          final ink = Colors.black.withValues(alpha: light);
          final some = Colors.black.withValues(alpha: light * 0.2);
          final most = Colors.black.withValues(alpha: light * 0.8);
          return LinearGradient(
            colors: [Colors.transparent, some, most, ink, ink, most, some, Colors.transparent],
            stops: [0, edge * 0.3, edge * 0.7, edge, 1 - edge, 1 - edge * 0.7, 1 - edge * 0.3, 1],
          ).createShader(bounds);
        },
        // Between two pixels the mask would leave a thin line of the picture.
        child: Padding(
          padding: const EdgeInsets.all(1),
          child: ClipRect(
            child: Stack(
              fit: StackFit.expand,
              children: [
                // From a title with a scene to one without, the cover moves
                // aside while the scene fades.
                TweenAnimationBuilder<double>(
                  tween: Tween(end: scene == null ? 1 : 0),
                  duration: MonoMotion.shape(context),
                  curve: MonoMotion.emphasized,
                  builder: (context, alone, _) => _cover(context, size, open * alone),
                ),
                Opacity(
                  opacity: open,
                  child: OverflowBox(
                    minWidth: openSize.width,
                    maxWidth: openSize.width,
                    child: _Scene(anime: anime, scene: scene, size: openSize, onLost: onLost),
                  ),
                ),
                // The words of an open day stand here.
                if (open > 0)
                  DecoratedBox(
                    decoration: BoxDecoration(
                      backgroundBlendMode: BlendMode.dstOut,
                      gradient: RadialGradient(
                        center: Alignment.bottomLeft,
                        radius: 1,
                        transform: const _Stretched(0.78, 0.95),
                        colors: [
                          Colors.black.withValues(alpha: 0.9 * open),
                          Colors.black.withValues(alpha: 0.62 * open),
                          Colors.transparent,
                        ],
                        stops: const [0, 0.5, 1],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );

  /// In the middle while closed. Where there is no wide picture it moves to
  /// the right, out of the way of the words, and its colours fill the rest:
  /// [aside] is how far it has got.
  Widget _cover(BuildContext context, Size size, double aside) {
    final cover = anime.cover;
    final width = math.max(size.height * 0.7, coverWidth);
    // Its sides never show where the day is wider than the cover.
    final soft = ((size.width - width) / 120).clamp(0.0, 1.0);
    final side = Colors.black.withValues(alpha: 1 - soft);
    return Stack(
      fit: StackFit.expand,
      children: [
        if (aside > 0 && cover != null && !DevicePerformance.isReduced)
          Opacity(
            opacity: 0.55 * aside,
            child: OverflowBox(
              minWidth: openSize.width,
              maxWidth: openSize.width,
              child: ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: 44, sigmaY: 44, tileMode: TileMode.mirror),
                child: FittedBox(
                  fit: BoxFit.cover,
                  // The same size as below, so that it is there already.
                  child: _HeldCover(cover: cover, width: width, height: size.height),
                ),
              ),
            ),
          ),
        if (cover != null)
          OverflowBox(
            // It stays itself while the one before it comes and goes.
            key: const ValueKey('cover'),
            minWidth: width,
            maxWidth: width,
            alignment: Alignment(aside, 0),
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (bounds) => LinearGradient(
                colors: [side, Colors.black, Colors.black, aside > 0 ? Colors.black : side],
                stops: const [0, 0.5, 0.6, 1],
              ).createShader(bounds),
              child: _HeldCover(cover: cover, width: width, height: size.height),
            ),
          ),
      ],
    );
  }
}

/// A [CoverImage] that leaves the one before it in place while it comes in, so
/// that a day is never empty on the way from one title to the next.
class _HeldCover extends StatefulWidget {
  const _HeldCover({required this.cover, required this.width, required this.height});

  final String cover;
  final double width;
  final double height;

  @override
  State<_HeldCover> createState() => _HeldCoverState();
}

class _HeldCoverState extends State<_HeldCover> {
  String? _before;

  @override
  void didUpdateWidget(_HeldCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.cover != oldWidget.cover) _before = oldWidget.cover;
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: widget.width,
    height: widget.height,
    child: Stack(
      children: [
        for (final cover in [?_before, widget.cover])
          CoverImage(key: ValueKey(cover), cover: cover, width: widget.width, height: widget.height),
      ],
    ),
  );
}

/// The cover of an anime in a box, held where the faces are. It comes in from
/// the dark rather than from a grey card.
class CoverImage extends StatelessWidget {
  const CoverImage({super.key, required this.cover, required this.width, required this.height});

  final String? cover;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: height,
    child: OptimizedMediaImage.poster(
      imagePath: cover,
      width: width,
      height: height,
      alignment: const Alignment(0, -0.5),
      placeholder: (_, _) => const SizedBox.expand(),
      errorWidget: (_, _, _) => const SizedBox.expand(),
    ),
  );
}

/// A cover in a wide box. As wide as the box it would be cut down to a chest or
/// a pair of legs, so it stands to the right, [inset] from the edge, and comes
/// out of its own colour.
class CoverAside extends StatelessWidget {
  const CoverAside({super.key, required this.anime, required this.width, required this.height, this.inset = 0});

  final CalendarAnime anime;
  final double width;
  final double height;
  final double inset;

  @override
  Widget build(BuildContext context) {
    final part = height * 1.1;
    if (width < part * 1.2) return CoverImage(cover: anime.cover, width: width, height: height);
    final bg = tokens(context).bg;
    final color = Color(0xFF000000 | (anime.color ?? 0));
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            for (final much in const [0.14, 0.5]) Color.lerp(bg, color, anime.color == null ? 0 : much)!,
          ],
        ),
      ),
      child: Stack(
        children: [
          AnimatedPositioned(
            duration: MonoMotion.shape(context),
            curve: MonoMotion.emphasized,
            right: inset,
            width: part,
            height: height,
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (bounds) => const LinearGradient(
                colors: [Colors.transparent, Colors.black],
                stops: [0, 0.55],
              ).createShader(bounds),
              child: CoverImage(cover: anime.cover, width: part, height: height),
            ),
          ),
        ],
      ),
    );
  }
}

class _Scene extends StatelessWidget {
  const _Scene({required this.anime, required this.scene, required this.size, required this.onLost});

  final CalendarAnime anime;
  final AnimeScene? scene;
  final Size size;
  final VoidCallback? onLost;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: MonoMotion.shape(context),
    layoutBuilder: (current, previous) => Stack(fit: StackFit.expand, children: [...previous, ?current]),
    child: switch (scene) {
      final scene? => SceneImage(
        key: ValueKey(anime.id),
        scene: scene,
        width: size.width,
        height: size.height,
        onLost: onLost,
      ),
      null => const SizedBox.expand(),
    },
  );
}

/// An [AnimeScene] in a box, held where the faces are.
class SceneImage extends StatelessWidget {
  const SceneImage({super.key, required this.scene, required this.width, required this.height, this.onLost});

  final AnimeScene scene;
  final double width;
  final double height;

  /// Called where it could not be fetched.
  final VoidCallback? onLost;

  @override
  Widget build(BuildContext context) => OptimizedMediaImage(
    client: scene.client,
    imagePath: scene.at((width * MediaQuery.devicePixelRatioOf(context)).round()),
    width: width,
    height: height,
    imageType: ImageType.art,
    alignment: kBackdropFocus,
    placeholder: (_, _) => const SizedBox.expand(),
    errorWidget: (_, _, error) {
      // Without a server there is no address yet, which is no failure.
      if (error is! UnresolvedImageUrl && onLost != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => onLost!());
      }
      return const SizedBox.expand();
    },
  );
}

/// Turns the circle of a gradient into an ellipse that reaches [width] and
/// [height] of the box, from its bottom left corner.
class _Stretched extends GradientTransform {
  const _Stretched(this.width, this.height);

  final double width;
  final double height;

  @override
  Matrix4? transform(Rect bounds, {TextDirection? textDirection}) {
    final short = bounds.shortestSide;
    return Matrix4.identity()
      ..translateByDouble(bounds.left, bounds.bottom, 0, 1)
      ..scaleByDouble(bounds.width * width / short, bounds.height * height / short, 1, 1)
      ..translateByDouble(-bounds.left, -bounds.bottom, 0, 1);
  }
}
