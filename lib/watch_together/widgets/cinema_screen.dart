import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../media/ids.dart';
import '../../media/media_item.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/media_image_helper.dart';
import '../../utils/provider_extensions.dart';
import '../../widgets/home_stage.dart' show kBackdropFocus;
import '../../widgets/optimized_media_image.dart';
import '../services/tonight_titles.dart';

/// The room's big screen: a title's artwork with its name over the lower
/// edge, and under it, off the picture, the [console]. Without a title it
/// shows a few of the library's posters.
class CinemaScreen extends StatelessWidget {
  const CinemaScreen({
    super.key,
    required this.title,
    this.item,
    this.posters = const [],
    this.label,
    this.labelIcon,
    this.details,
    this.console,
  });

  /// What stands above and under the picture on a page that shows everything
  /// at once: the header, the console and the seats.
  static const _reserved = 380.0;

  final MediaItem? item;

  /// What stands on it while [item] is null.
  final List<MediaItem> posters;
  final String title;

  /// A word above the title: next, playing, paused.
  final String? label;
  final Widget? labelIcon;
  final Widget? details;

  /// The buttons, or the remote.
  final Widget? console;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final compact = width < 560;
        final inset = stageInset(width);
        final radius = BorderRadius.circular(compact ? 20 : 26);
        final window = MediaQuery.sizeOf(context).height;
        // Never so tall that the seats under it leave the window.
        final item = this.item;
        final height = math
            .min(width * (item == null ? 0.42 : 9 / 16), math.max(window * 0.30, window - _reserved))
            .clamp(150.0, 900.0);
        final fan = item == null && posters.isNotEmpty ? _PosterFan.spanFor(width, height, posters.length) : 0.0;
        final words = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (label case final label?) ...[
              StageLabel(text: label, icon: labelIcon),
              SizedBox(height: compact ? 8 : 12),
            ],
            Text(
              title,
              maxLines: item == null ? 3 : 2,
              overflow: TextOverflow.ellipsis,
              style: stageTitleStyle(tk, width),
            ),
            if (details case final details?) ...[SizedBox(height: compact ? 6 : 10), details],
          ],
        );
        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            // A lit screen in a dark room.
            boxShadow: [
              BoxShadow(
                color: tk.auroraLight.withValues(alpha: tk.auroraLight.a * 0.42),
                blurRadius: compact ? 34 : 70,
                spreadRadius: -6,
              ),
            ],
          ),
          child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(borderRadius: radius, color: tk.surface),
            // Over the picture, or its veil would hide the upper edge.
            foregroundDecoration: BoxDecoration(
              borderRadius: radius,
              border: Border.all(color: tk.text.withValues(alpha: 0.12)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Stack(
                  children: [
                    Positioned.fill(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 420),
                        layoutBuilder: (current, previous) =>
                            Stack(fit: StackFit.expand, children: [...previous, ?current]),
                        child: item == null
                            ? _PosterFan(key: const ValueKey('posters'), posters: posters)
                            : OptimizedMediaImage(
                                key: ValueKey(item.globalKey),
                                client: context.tryGetMediaClientForServer(serverIdOrNull(item.serverId)),
                                imagePath: tonightArt(item),
                                width: width,
                                height: height,
                                imageType: ImageType.art,
                                alignment: kBackdropFocus,
                                errorWidget: (_, _, _) => const SizedBox.shrink(),
                              ),
                      ),
                    ),
                    if (item != null)
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.bottomCenter,
                              end: Alignment.topCenter,
                              // Ends in the console's own colour: one surface.
                              colors: [tk.surface, tk.surface.withValues(alpha: 0.70), tk.surface.withValues(alpha: 0)],
                              stops: const [0, 0.32, 0.78],
                            ),
                          ),
                        ),
                      ),
                    ConstrainedBox(
                      constraints: BoxConstraints(minHeight: height, minWidth: width),
                      child: Align(
                        alignment: item == null ? Alignment.centerLeft : Alignment.bottomLeft,
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(
                            inset,
                            item == null ? inset : height * 0.25,
                            // Words never run over the posters.
                            fan > 0 ? fan + inset * 0.5 : inset,
                            item == null ? inset : 14,
                          ),
                          child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760), child: words),
                        ),
                      ),
                    ),
                  ],
                ),
                if (console case final console?)
                  Padding(padding: EdgeInsets.fromLTRB(inset, item == null ? inset : 4, inset, inset), child: console),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Space between a stage [width] wide and what is on it.
double stageInset(double width) => width < 560
    ? 16
    : width < 1000
    ? 24
    : 32;

TextStyle stageTitleStyle(MonoTokens tk, double width) {
  final size = width < 440
      ? 24.0
      : width < 700
      ? 28.0
      : width < 1000
      ? 38.0
      : 50.0;
  return TextStyle(
    color: tk.text,
    fontSize: size,
    height: 1.1,
    fontWeight: FontWeight.w800,
    letterSpacing: -size * 0.028,
  );
}

/// The word above a title.
class StageLabel extends StatelessWidget {
  const StageLabel({super.key, required this.text, this.icon});

  final String text;
  final Widget? icon;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return DecoratedBox(
      decoration: BoxDecoration(gradient: tk.aurora, border: tk.auroraRim, borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        child: IconTheme.merge(
          data: IconThemeData(color: tk.onAurora, size: 15),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon case final icon?) ...[icon, const SizedBox(width: 6)],
              Flexible(
                child: Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: tk.onAurora, fontSize: 12.5, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A hand of posters on the right of the screen, beside the words.
class _PosterFan extends StatelessWidget {
  const _PosterFan({super.key, required this.posters});

  /// Of a poster's width, how much the next one leaves visible.
  static const _step = 0.56;
  static const _margin = 0.34;

  final List<MediaItem> posters;

  static int _countFor(double width, int posters) => math.min(
    posters,
    width < 440
        ? 2
        : width < 700
        ? 3
        : 5,
  );

  static double _posterWidth(double width, double height, int count) {
    // Leaves the words half of the screen.
    final widest = width * 0.50 / (1 + _step * (count - 1) + _margin);
    return math.min(height * 0.78 / 1.5, widest);
  }

  /// What the hand takes from the right edge.
  static double spanFor(double width, double height, int posters) {
    final count = _countFor(width, posters);
    return _posterWidth(width, height, count) * (1 + _step * (count - 1) + _margin);
  }

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [tk.auroraColors[1], Color.lerp(tk.auroraColors.first, tk.surface, 0.6)!, tk.surface],
          stops: const [0, 0.55, 1],
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final count = _countFor(constraints.maxWidth, posters.length);
          final width = _posterWidth(constraints.maxWidth, constraints.maxHeight, count);
          final height = width * 1.5;
          final left = constraints.maxWidth - width * (1 + _step * (count - 1) + _margin * 0.7);
          return Stack(
            children: [
              for (final (i, item) in posters.take(count).indexed)
                Positioned(
                  left: left + width * _step * i,
                  top: (constraints.maxHeight - height) / 2,
                  width: width,
                  height: height,
                  child: Transform.rotate(
                    angle: (i - (count - 1) / 2) * 0.06,
                    child: Container(
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(width * 0.08),
                        boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 18, offset: Offset(-6, 8))],
                      ),
                      child: OptimizedMediaImage(
                        client: context.tryGetMediaClientForServer(serverIdOrNull(item.serverId)),
                        imagePath: tonightPoster(item),
                        width: width,
                        height: height,
                        imageType: ImageType.poster,
                        errorWidget: (_, _, _) => ColoredBox(color: tk.surface),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
