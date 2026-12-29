import 'package:flutter/material.dart';

/// [child] fading into the page towards its bottom.
///
/// The page is painted over the picture rather than masked out of it, because a
/// clip shows through the page from behind.
class FadingPicture extends StatelessWidget {
  const FadingPicture({super.key, required this.color, required this.child});

  /// The colour of the page.
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    clipBehavior: Clip.none,
    children: [
      child,
      Positioned(
        top: 0,
        left: 0,
        right: 0,
        // A picture mostly ends in the middle of a pixel. Were the page to end
        // there too, neither would cover it, and a line would shine through.
        bottom: -1,
        child: IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [color.withValues(alpha: 0), color, color],
                stops: const [0.3, 0.98, 1],
              ),
            ),
          ),
        ),
      ),
    ],
  );
}
