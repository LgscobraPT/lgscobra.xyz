import 'package:flutter/material.dart';

import '../theme/aurora.dart';
import '../theme/mono_tokens.dart';

/// Reusable media progress bar widget for displaying watch progress
///
/// Shows a linear progress indicator based on viewOffset and duration.
/// Uses theme defaults when colors are not provided.
class MediaProgressBar extends StatelessWidget {
  final int viewOffset; // Progress position in milliseconds
  final int duration; // Total duration in milliseconds
  final Color? backgroundColor;
  final Color? valueColor;
  final double? minHeight;

  const MediaProgressBar({
    super.key,
    required this.viewOffset,
    required this.duration,
    this.backgroundColor,
    this.valueColor,
    this.minHeight,
  });

  @override
  Widget build(BuildContext context) {
    final progress = duration > 0 ? viewOffset / duration : 0.0;

    final bar = LinearProgressIndicator(
      value: progress.clamp(0.0, 1.0),
      backgroundColor: backgroundColor ?? Theme.of(context).colorScheme.surfaceContainerHighest,
      valueColor: AlwaysStoppedAnimation<Color>(valueColor ?? Colors.transparent),
      minHeight: minHeight ?? 4,
    );
    if (valueColor != null) return bar;
    return Stack(
      children: [
        bar,
        Positioned.fill(
          child: FractionallySizedBox(
            alignment: AlignmentDirectional.centerStart,
            widthFactor: progress.clamp(0.0, 1.0),
            child: DecoratedBox(decoration: BoxDecoration(gradient: tokens(context).auroraLine)),
          ),
        ),
      ],
    );
  }
}
