import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../focus/input_mode_tracker.dart';
import '../../../media/media_item.dart';
import '../../../media/media_server_client.dart';
import '../../../theme/mono_tokens.dart';
import '../../../utils/media_image_helper.dart';
import '../../../widgets/optimized_media_image.dart';
import '../person_tiles.dart';
import 'person_light.dart';
import 'reveal.dart';

/// The titles someone put up on their page, held like a hand of cards. It
/// opens when it comes into view; the one pointed at comes forward.
class PersonPicks extends StatefulWidget {
  const PersonPicks({
    super.key,
    required this.titles,
    required this.client,
    required this.tone,
    required this.onOpen,
    this.posterWidth = 176,
  });

  final List<MediaItem> titles;
  final MediaServerClient? client;
  final LightTone tone;
  final ValueChanged<MediaItem> onOpen;

  /// At most; less where there is no room.
  final double posterWidth;

  @override
  State<PersonPicks> createState() => _PersonPicksState();
}

class _PersonPicksState extends State<PersonPicks> {
  static const _tilt = 0.075;

  int? _lit;

  void _light(int index, bool lit) {
    // Asked for while the tiles build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (lit && _lit != index) setState(() => _lit = index);
      if (!lit && _lit == index) setState(() => _lit = null);
    });
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.titles.length;
    return LayoutBuilder(
      builder: (context, constraints) {
        // Half a poster more for the corners that stick out.
        final width = math.min(widget.posterWidth, constraints.maxWidth / (count * 0.9 + 0.42));
        final height = width * 1.5;
        final step = width * 0.9;
        final middle = (count - 1) / 2;
        final move = canMove(context) ? const Duration(milliseconds: 380) : Duration.zero;
        return Reveal(
          duration: const Duration(milliseconds: 1100),
          builder: (context, shown) => SizedBox(
            width: step * (count - 1) + width * 1.36,
            height: height * 1.16 + 10,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                // The lit one is painted last, over its neighbours.
                for (final i in [
                  for (var i = 0; i < count; i++)
                    if (i != _lit) i,
                  ?_lit,
                ])
                  if (i < count)
                    // Where it will lie, from the start: a remote control goes
                    // by the places of things.
                    Positioned(
                      key: ValueKey(widget.titles[i].globalKey),
                      left: width * 0.18 + i * step,
                      top: 14 + (i - middle) * (i - middle) * width * 0.028,
                      child: _card(context, shown, i, middle, width, height, move),
                    ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _card(
    BuildContext context,
    Animation<double> shown,
    int i,
    double middle,
    double width,
    double height,
    Duration move,
  ) {
    final tk = tokens(context);
    final title = widget.titles[i];
    final away = i - middle;
    return LitTile(
      label: title.displayTitle,
      radius: width * 0.07,
      drawsFocus: true,
      onTap: () => widget.onOpen(title),
      builder: (context, lit) {
        _light(i, lit);
        final focused = lit && InputModeTracker.isKeyboardMode(context);
        final card = AnimatedContainer(
          duration: move,
          curve: Easing.emphasizedDecelerate,
          width: width,
          height: height,
          transformAlignment: Alignment.center,
          transform: lit
              ? (Matrix4.translationValues(0, -10, 0)
                  ..multiply(Matrix4.rotationZ(-away * _tilt))
                  ..multiply(Matrix4.diagonal3Values(1.07, 1.07, 1)))
              : Matrix4.identity(),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(width * 0.07),
            boxShadow: [
              BoxShadow(
                color: lit ? widget.tone.glow.withValues(alpha: 0.75) : Colors.black.withValues(alpha: 0.5),
                blurRadius: lit ? 34 : 18,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(width * 0.07),
            border: Border.all(
              color: tk.text.withValues(
                alpha: focused
                    ? 1
                    : lit
                    ? 0.55
                    : 0.14,
              ),
              width: focused ? 3 : 1.5,
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(width * 0.07),
            child: OptimizedMediaImage(
              client: widget.client,
              imagePath: title.grandparentThumbPath ?? title.thumbPath,
              width: width,
              height: height,
              imageType: ImageType.poster,
            ),
          ),
        );
        // Dealt from one pile in the middle.
        return AnimatedBuilder(
          animation: shown,
          builder: (context, child) {
            final open = part(shown.value, 0.06 * i, 0.6 + 0.1 * i, Curves.easeOutBack);
            return Opacity(
              opacity: part(shown.value, 0, 0.3),
              child: Transform(
                alignment: Alignment.center,
                transform: Matrix4.translationValues(-away * width * 0.9 * (1 - open), (1 - open) * 40, 0)
                  ..rotateZ(away * open * _tilt),
                child: child,
              ),
            );
          },
          child: card,
        );
      },
    );
  }
}
