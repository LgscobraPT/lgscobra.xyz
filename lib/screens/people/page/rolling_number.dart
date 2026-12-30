import 'package:flutter/material.dart';

import 'reveal.dart';

/// A number that rolls into place like the counter of a tape machine: each
/// digit on its own wheel, the last ones turning furthest.
class RollingNumber extends StatelessWidget {
  const RollingNumber(this.text, {super.key, required this.shown, required this.style});

  /// The number as it is written, with whatever goes between its digits.
  final String text;
  final Animation<double> shown;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final flat = style.copyWith(height: 1.1, fontFeatures: const [FontFeature.tabularFigures()]);
    final scaler = MediaQuery.textScalerOf(context);
    final measure = TextPainter(
      text: TextSpan(text: '0', style: flat),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout();
    final cell = measure.size;
    measure.dispose();
    return Semantics(
      label: text,
      excludeSemantics: true,
      child: SizedBox(
        height: cell.height,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          textDirection: TextDirection.ltr,
          children: [
            for (final (i, sign) in text.characters.indexed)
              if (int.tryParse(sign) case final digit?)
                SizedBox(
                  width: cell.width,
                  height: cell.height,
                  child: ClipRect(
                    child: AnimatedBuilder(
                      animation: shown,
                      builder: (context, _) {
                        final value = part(shown.value, 0, 0.7 + 0.3 * (i + 1) / text.length, Curves.easeOutQuart);
                        return CustomPaint(
                          painter: _WheelPainter(
                            at: value * (digit + 10 * (1 + i)),
                            style: flat,
                            scaler: scaler,
                            height: cell.height,
                          ),
                        );
                      },
                    ),
                  ),
                )
              else
                Text(sign, style: flat),
          ],
        ),
      ),
    );
  }
}

/// A wheel of digits stopped at [at]; the next one shows below.
class _WheelPainter extends CustomPainter {
  const _WheelPainter({required this.at, required this.style, required this.scaler, required this.height});

  final double at;
  final TextStyle style;
  final TextScaler scaler;
  final double height;

  @override
  void paint(Canvas canvas, Size size) {
    final first = at.floor();
    for (var i = 0; i < 2; i++) {
      final top = (first + i - at) * height;
      if (top.abs() >= height) continue;
      final digit = TextPainter(
        text: TextSpan(text: '${(first + i) % 10}', style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout();
      digit
        ..paint(canvas, Offset((size.width - digit.width) / 2, top))
        ..dispose();
    }
  }

  @override
  bool shouldRepaint(_WheelPainter old) => old.at != at || old.style != style || old.height != height;
}
