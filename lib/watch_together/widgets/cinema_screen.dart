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

/// The room's big screen: a title's artwork with words and actions over its
/// lower edge. Without a title it shows a few of the library's posters.
class CinemaScreen extends StatelessWidget {
  const CinemaScreen({
    super.key,
    required this.title,
    this.item,
    this.posters = const [],
    this.label,
    this.labelIcon,
    this.details,
    this.actions = const [],
    this.controls,
    this.low = false,
  });

  final MediaItem? item;

  /// What stands on it while [item] is null.
  final List<MediaItem> posters;
  final String title;

  /// A word above the title: next, playing, paused.
  final String? label;
  final Widget? labelIcon;
  final Widget? details;
  final List<Widget> actions;

  /// Under everything else, over the full width.
  final Widget? controls;

  /// Leaves the room under it to something that matters more.
  final bool low;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final compact = width < 560;
        final inset = compact ? 18.0 : 32.0;
        // Never so tall that the seats under it leave the window.
        final height = math.min(width * 9 / 16, MediaQuery.sizeOf(context).height * (low ? 0.36 : 0.52));
        final item = this.item;
        return Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(compact ? 18 : 24),
            color: tk.auroraColors.first,
          ),
          // Over the picture, or its veil would hide the lower edge.
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(compact ? 18 : 24),
            border: Border.all(color: tk.text.withValues(alpha: 0.12)),
          ),
          child: Stack(
            children: [
              Positioned.fill(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 420),
                  layoutBuilder: (current, previous) => Stack(fit: StackFit.expand, children: [...previous, ?current]),
                  child: item == null
                      ? _PosterFan(key: const ValueKey('posters'), posters: posters, compact: compact)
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
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      colors: [
                        tk.bg.withValues(alpha: 0.96),
                        tk.bg.withValues(alpha: 0.72),
                        tk.bg.withValues(alpha: compact ? 0.30 : 0.10),
                      ],
                      stops: const [0, 0.45, 1],
                    ),
                  ),
                ),
              ),
              ConstrainedBox(
                constraints: BoxConstraints(minHeight: height, minWidth: width),
                child: Align(
                  alignment: Alignment.bottomLeft,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      inset,
                      compact
                          ? 122
                          : low
                          ? 36
                          : 72,
                      inset,
                      compact ? 18 : 28,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (label case final label?) ...[
                          _Label(text: label, icon: labelIcon),
                          const SizedBox(height: 10),
                        ],
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 620),
                          child: Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: tk.text,
                              fontSize: compact ? 25 : 38,
                              height: 1.1,
                              fontWeight: FontWeight.w800,
                              letterSpacing: compact ? -0.6 : -1.1,
                            ),
                          ),
                        ),
                        if (details case final details?) ...[
                          const SizedBox(height: 10),
                          ConstrainedBox(constraints: const BoxConstraints(maxWidth: 620), child: details),
                        ],
                        if (actions.isNotEmpty) ...[
                          SizedBox(height: compact ? 16 : 20),
                          Wrap(spacing: 10, runSpacing: 10, children: actions),
                        ],
                        if (controls case final controls?) ...[SizedBox(height: compact ? 14 : 18), controls],
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Label extends StatelessWidget {
  const _Label({required this.text, this.icon});

  final String text;
  final Widget? icon;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return DecoratedBox(
      decoration: BoxDecoration(gradient: tk.aurora, borderRadius: BorderRadius.circular(20)),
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

/// A hand of posters: beside the words where there is room, above them
/// otherwise.
class _PosterFan extends StatelessWidget {
  const _PosterFan({super.key, required this.posters, required this.compact});

  final List<MediaItem> posters;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final shown = posters.take(4).toList();
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [tk.auroraColors[1], Color.lerp(tk.auroraColors.first, tk.bg, 0.5)!],
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final height = constraints.maxHeight * (compact ? 0.56 : 0.60);
          final width = height / 1.5;
          final step = width * 0.60;
          final span = step * (shown.length - 1) + width;
          final left = compact ? (constraints.maxWidth - span) / 2 : constraints.maxWidth - span - width * 0.30;
          return Stack(
            children: [
              for (final (i, item) in shown.indexed)
                Positioned(
                  left: left + step * i,
                  top: compact ? 14 : constraints.maxHeight * 0.10,
                  width: width,
                  height: height,
                  child: Transform.rotate(
                    angle: (i - (shown.length - 1) / 2) * 0.07,
                    child: Container(
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(width * 0.07),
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
