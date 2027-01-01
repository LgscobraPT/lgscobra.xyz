import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../media/media_item.dart';
import '../../../media/media_server_client.dart';
import '../../../theme/aurora.dart';
import '../../../theme/mono_tokens.dart';
import '../../../utils/media_image_helper.dart';
import '../../../widgets/app_icon.dart';
import '../../../widgets/home_stage.dart';
import '../../../widgets/optimized_media_image.dart';
import '../../swipe/swipe_page.dart' show stillOf;
import 'arriving_picture.dart';

/// Shows what the smart downloads do without a word: the first picture was
/// seen and goes, the others move up, and a new one arrives at the end.
class EpisodeBelt extends StatefulWidget {
  const EpisodeBelt({super.key, required this.titles, required this.clientFor, this.visible = 2.6});

  /// What to show. Fewer pictures than places repeat, none leave plain tiles.
  final List<MediaItem> titles;
  final MediaServerClient? Function(MediaItem title) clientFor;

  /// How many pictures fit beside each other.
  final double visible;

  @override
  State<EpisodeBelt> createState() => _EpisodeBeltState();
}

class _EpisodeBeltState extends State<EpisodeBelt> with SingleTickerProviderStateMixin {
  static const _turn = Duration(milliseconds: 4200);
  static const _gap = 10.0;
  static const _places = 4;

  static const _seen = Interval(0.08, 0.20, curve: Curves.easeOut);
  static const _leaves = Interval(0.26, 0.40, curve: Curves.easeIn);
  static const _moves = Interval(0.34, 0.58, curve: Easing.emphasizedDecelerate);
  static const _arrives = Interval(0.58, 0.96, curve: Curves.easeInOut);

  late final AnimationController _belt = AnimationController(vsync: this, duration: _turn)..addStatusListener(_next);
  int _first = 0;

  void _next(AnimationStatus status) {
    if (status != AnimationStatus.completed || !mounted) return;
    setState(() => _first++);
    _belt.forward(from: 0);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.disableAnimationsOf(context) || !TickerMode.valuesOf(context).enabled;
    if (still) {
      _belt.stop();
    } else if (!_belt.isAnimating) {
      _belt.forward();
    }
  }

  @override
  void dispose() {
    _belt.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: IgnorePointer(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = (constraints.maxWidth - _gap * widget.visible.floor()) / widget.visible;
          final height = width * 9 / 16;
          final pictures = [for (var place = 0; place < _places; place++) _buildPicture(context, place, width, height)];
          return SizedBox(
            height: height,
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (bounds) => const LinearGradient(
                colors: [Colors.white, Colors.white, Colors.transparent],
                stops: [0, 0.74, 1],
              ).createShader(bounds),
              child: AnimatedBuilder(
                animation: _belt,
                builder: (context, _) {
                  final time = _belt.value;
                  final moved = _moves.transform(time);
                  return Stack(
                    clipBehavior: Clip.none,
                    children: [
                      for (var place = 0; place < _places; place++)
                        Positioned(
                          key: ValueKey(_first + place),
                          left: (place - moved) * (width + _gap),
                          width: width,
                          height: height,
                          child: _Place(
                            leaves: place == 0 ? _leaves.transform(time) : 0,
                            seen: place == 0 ? _seen.transform(time) : 0,
                            share: place == _places - 1 ? _arrives.transform(time) : 1,
                            child: pictures[place],
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          );
        },
      ),
    ),
  );

  Widget _buildPicture(BuildContext context, int place, double width, double height) {
    final tk = tokens(context);
    final titles = widget.titles;
    final title = titles.isEmpty ? null : titles[(_first + place) % titles.length];
    return ClipRRect(
      borderRadius: BorderRadius.circular(tk.radiusSm),
      child: DecoratedBox(
        decoration: BoxDecoration(gradient: tk.aurora, border: tk.auroraRim),
        child: title == null
            ? const SizedBox.expand()
            : OptimizedMediaImage(
                client: widget.clientFor(title),
                imagePath: stillOf(title),
                width: width,
                height: height,
                alignment: kBackdropFocus,
                imageType: ImageType.art,
              ),
      ),
    );
  }
}

/// A picture on its way over the belt. All of them are built alike, so that
/// none has to load again where it changes its part.
class _Place extends StatelessWidget {
  const _Place({required this.leaves, required this.seen, required this.share, required this.child});

  final double leaves;
  final double seen;
  final double share;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return Opacity(
      opacity: 1 - leaves,
      child: Transform.scale(
        scale: 1 - 0.12 * leaves,
        child: Stack(
          fit: StackFit.expand,
          children: [
            LitPicture(share: share, child: child),
            if (seen > 0)
              DecoratedBox(
                decoration: BoxDecoration(
                  color: tk.bg.withValues(alpha: 0.66 * seen),
                  borderRadius: BorderRadius.circular(tk.radiusSm),
                ),
                child: Center(
                  child: Transform.scale(
                    scale: 0.6 + 0.4 * seen,
                    child: AppIcon(Symbols.check_rounded, size: 30, color: tk.text.withValues(alpha: seen)),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
