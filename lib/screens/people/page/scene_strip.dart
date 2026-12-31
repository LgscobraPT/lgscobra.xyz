import 'package:flutter/material.dart';

import '../../../focus/focusable_wrapper.dart';
import '../../../focus/input_mode_tracker.dart';
import '../../../people/scene_sheet.dart';
import '../../../people/scenes.dart';
import '../../../theme/mono_tokens.dart';
import 'reveal.dart';

/// A strip of film to choose a moment on: by a press, by dragging, or with the
/// arrow keys.
class SceneStrip extends StatefulWidget {
  const SceneStrip({
    super.key,
    required this.label,
    required this.sheet,
    required this.start,
    required this.span,
    required this.at,
    required this.onChanged,
    required this.keyStep,
    this.onDragging,
    this.height = 62,
  });

  final String label;

  /// Null while it is on its way.
  final SceneSheet? sheet;
  final Duration start;
  final Duration span;

  /// Where the scene begins.
  final Duration at;
  final ValueChanged<Duration> onChanged;
  final ValueChanged<bool>? onDragging;
  final Duration keyStep;
  final double height;

  @override
  State<SceneStrip> createState() => _SceneStripState();
}

class _SceneStripState extends State<SceneStrip> {
  bool _focused = false;

  /// From the finger to the beginning of the scene.
  double _hold = 0;

  /// The scene as it lies on the strip; never too small to be seen.
  (double, double) _window(double width) {
    final length = (width * (Scene.length.inMilliseconds / widget.span.inMilliseconds)).clamp(14.0, width);
    final from = width * ((widget.at - widget.start).inMilliseconds / widget.span.inMilliseconds);
    return (from.clamp(0, width - length), length);
  }

  void _take(double x, double width) {
    final (from, length) = _window(width);
    _hold = x >= from - 8 && x <= from + length + 8 ? x - from : length / 2;
    widget.onDragging?.call(true);
    _put(x, width);
  }

  void _put(double x, double width) =>
      widget.onChanged(widget.start + widget.span * ((x - _hold).clamp(0, width) / width));

  void _let() => widget.onDragging?.call(false);

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final lit = _focused && InputModeTracker.isKeyboardMode(context);
    return FocusableWrapper(
      disableScale: true,
      delegateFocusBorder: true,
      descendantsAreFocusable: false,
      semanticLabel: widget.label,
      onFocusChange: (focused) => setState(() => _focused = focused),
      onNavigateLeft: () => widget.onChanged(widget.at - widget.keyStep),
      onNavigateRight: () => widget.onChanged(widget.at + widget.keyStep),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          return MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (details) => _take(details.localPosition.dx, width),
              onTapUp: (_) => _let(),
              onTapCancel: _let,
              onHorizontalDragStart: (details) => _take(details.localPosition.dx, width),
              onHorizontalDragUpdate: (details) => _put(details.localPosition.dx, width),
              onHorizontalDragEnd: (_) => _let(),
              onHorizontalDragCancel: _let,
              child: SizedBox(
                height: widget.height,
                width: width,
                child: AnimatedSwitcher(
                  duration: canMove(context) ? tk.slow : Duration.zero,
                  layoutBuilder: (current, previous) => Stack(fit: StackFit.expand, children: [...previous, ?current]),
                  child: CustomPaint(
                    key: ValueKey(widget.sheet),
                    size: Size.infinite,
                    painter: _StripPainter(sheet: widget.sheet, window: _window(width), text: tk.text, lit: lit),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _StripPainter extends CustomPainter {
  _StripPainter({required this.sheet, required this.window, required this.text, required this.lit});

  final SceneSheet? sheet;
  final (double, double) window;
  final Color text;
  final bool lit;

  static const _inset = 5.0;

  @override
  void paint(Canvas canvas, Size size) {
    final film = Rect.fromLTWH(0, _inset, size.width, size.height - 2 * _inset);
    final body = RRect.fromRectAndRadius(film, const Radius.circular(11));
    canvas.drawRRect(body, Paint()..color = text.withValues(alpha: 0.07));
    final (from, length) = window;
    final chosen = RRect.fromRectAndRadius(
      Rect.fromLTWH(from, 1.5, length, size.height - 3),
      Radius.circular(length < 24 ? 6 : 11),
    );
    if (sheet case final sheet?) {
      canvas
        ..save()
        ..clipRRect(body);
      _paintFilm(canvas, film, sheet);
      // What is left out stays in the dark.
      canvas
        ..drawPath(
          Path()
            ..fillType = PathFillType.evenOdd
            ..addRect(film)
            ..addRRect(chosen),
          Paint()..color = Colors.black.withValues(alpha: 0.5),
        )
        ..restore();
    }
    canvas
      ..drawRRect(
        chosen,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..color = Colors.black.withValues(alpha: 0.45),
      )
      ..drawRRect(
        chosen,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = lit ? 4 : 2.5
          ..color = Colors.white,
      );
  }

  void _paintFilm(Canvas canvas, Rect film, SceneSheet sheet) {
    final count = (film.width / (film.height * 1.35)).round().clamp(5, ScenePiece.count);
    final width = film.width / count;
    final paint = Paint()..filterQuality = FilterQuality.low;
    for (var i = 0; i < count; i++) {
      final source = sheet.sourceOf(((i + 0.5) / count * ScenePiece.count).floor());
      final part = applyBoxFit(BoxFit.cover, source.size, Size(width, film.height)).source;
      canvas.drawImageRect(
        sheet.image,
        Alignment.center.inscribe(part, source.deflate(0.5)),
        // A trace over the next one, or a line would show between them.
        Rect.fromLTWH(film.left + i * width, film.top, width + 0.5, film.height),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_StripPainter old) =>
      old.sheet != sheet || old.window != window || old.text != text || old.lit != lit;
}
