import 'dart:math' as math;

import 'package:flutter/material.dart';

/// How much of a picture's width stays in sight at least: a little is given up
/// for a larger picture, but not enough to cut off a face at the side.
const double kKeptWidth = 0.86;

/// Where everything stands on the page, the same for every title, so that only
/// the titles change as one swipes.
class SwipeLayout {
  const SwipeLayout._({
    required this.wide,
    required this.gutter,
    required this.bar,
    required this.picture,
    required this.words,
  });

  factory SwipeLayout.of(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    final wide = size.width > size.height * 1.15;
    final gutter = size.shortestSide < 600 ? 20.0 : 40.0;
    final bar = Rect.fromLTWH(padding.left + gutter, padding.top + 8, size.width, 44);
    final floor = size.height - padding.bottom;
    if (wide) {
      final left = padding.left + gutter;
      final space = Rect.fromLTRB(left, bar.bottom + 12, size.width - padding.right - gutter, floor - 16);
      final width = math.min((size.width - padding.horizontal) * 0.5, (space.height - 4) * _shape);
      final height = width / _shape;
      final picture = Rect.fromLTWH(left, space.center.dy - height / 2, width, height);
      // The words are as high as the picture, or higher where it is a small one.
      final spare = (space.height - math.max(height, 300)) / 2;
      return SwipeLayout._(
        wide: true,
        gutter: left,
        bar: bar,
        picture: picture,
        words: Rect.fromLTRB(
          picture.right + 28,
          space.top + math.max(0, spare),
          space.right,
          space.bottom - math.max(0, spare),
        ),
      );
    }
    final height = math.min(size.width / _shape, size.height * 0.42);
    // On a tall phone the picture comes down a little, towards the middle.
    final spare = floor - bar.bottom - height - 350;
    final top = bar.bottom + 12 + (spare * 0.32).clamp(0.0, 110.0);
    return SwipeLayout._(
      wide: false,
      gutter: gutter,
      bar: bar,
      picture: Rect.fromLTWH(0, top, size.width, height),
      words: Rect.fromLTRB(gutter, top + height + 16, size.width - gutter, floor - (spare > 0 ? 46 : 16)),
    );
  }

  /// Of a 16:9 picture that has given up what [kKeptWidth] lets it.
  static const _shape = 16 / 9 * kKeptWidth;

  /// Whether the words stand beside the picture instead of below it.
  final bool wide;
  final double gutter;
  final Rect bar;
  final Rect picture;

  /// Name, facts, story and buttons.
  final Rect words;

  /// How a film of [aspect] stands in the space for its picture: as wide as
  /// that, and no higher than it can be without losing more of its sides.
  ({double height, Size film}) fit(double aspect) {
    final height = math.min(picture.height, picture.width / (aspect * kKeptWidth));
    final width = math.max(picture.width, height * aspect);
    return (height: height, film: Size(width, width / aspect));
  }
}
