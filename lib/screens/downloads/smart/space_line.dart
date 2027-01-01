import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../theme/aurora.dart';
import '../../../theme/mono_tokens.dart';
import 'smart_contents.dart';

/// The space the episodes may use, with a piece for each of them: as long as
/// the episode is large, and lit as far as it is here. Those that are here
/// come first.
class SpaceLine extends StatelessWidget {
  const SpaceLine({super.key, required this.episodes, this.limit, this.height = 6});

  final List<SmartEpisode> episodes;

  /// In bytes. Without one the episodes fill the line.
  final int? limit;
  final double height;

  static const _gap = 2.0;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final used = episodes.fold(0, (sum, episode) => sum + episode.bytes);
    final whole = math.max(limit ?? used, used);
    final pieces = [...episodes.where((episode) => episode.isReady), ...episodes.where((episode) => !episode.isReady)];
    return ClipRRect(
      borderRadius: BorderRadius.circular(height / 2),
      child: ColoredBox(
        color: tk.text.withValues(alpha: 0.08),
        child: SizedBox(
          height: height,
          width: double.infinity,
          child: whole == 0
              ? null
              : LayoutBuilder(
                  builder: (context, constraints) => Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final episode in pieces)
                        _Piece(
                          key: ValueKey(episode.item.globalKey),
                          share: episode.share,
                          width: constraints.maxWidth * episode.bytes / whole,
                        ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}

class _Piece extends StatelessWidget {
  const _Piece({super.key, required this.share, required this.width});

  final double share;
  final double width;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    // A short episode would be nothing but gap.
    final gap = math.min(SpaceLine._gap, width / 4);
    return AnimatedContainer(
      duration: tk.slow,
      curve: Curves.easeOut,
      width: width - gap,
      margin: EdgeInsetsDirectional.only(end: gap),
      color: tk.text.withValues(alpha: 0.14),
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: share),
        duration: tk.slow,
        curve: Curves.easeOut,
        builder: (context, share, child) => FractionallySizedBox(
          alignment: AlignmentDirectional.centerStart,
          widthFactor: share,
          heightFactor: 1,
          child: child,
        ),
        child: DecoratedBox(decoration: BoxDecoration(gradient: tk.auroraLine)),
      ),
    );
  }
}
