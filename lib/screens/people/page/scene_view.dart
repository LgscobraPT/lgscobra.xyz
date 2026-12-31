import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../../people/scene_film.dart';
import '../../../widgets/home_stage.dart';
import 'reveal.dart';

/// Shows a [SceneFilm] all over its box, and keeps it running while it is in
/// sight.
class SceneView extends StatefulWidget {
  const SceneView({super.key, required this.film, this.focus});

  final SceneFilm film;

  /// Another part of its width than the scene itself says.
  final double? focus;

  /// How a scene is held in a box of another shape.
  static Alignment alignmentFor(double focus) => Alignment(focus * 2 - 1, kBackdropFocus.y);

  @override
  State<SceneView> createState() => _SceneViewState();
}

class _SceneViewState extends State<SceneView> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker((_) => widget.film.tick());
  ScrollPosition? _position;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final position = Scrollable.maybeOf(context)?.position;
    if (position != _position) {
      _position?.removeListener(_look);
      _position = position?..addListener(_look);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _look());
  }

  @override
  void didUpdateWidget(SceneView old) {
    super.didUpdateWidget(old);
    if (old.film != widget.film) _look();
  }

  void _look() {
    if (!mounted) return;
    final runs = widget.film.moves && isInView(context);
    if (runs == _ticker.isActive) return;
    if (runs) {
      _ticker.start();
    } else {
      _ticker.stop();
    }
  }

  @override
  void dispose() {
    _position?.removeListener(_look);
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: ListenableBuilder(
      listenable: widget.film,
      builder: (context, child) => AnimatedOpacity(
        opacity: widget.film.image == null ? 0 : 1,
        duration: canMove(context) ? const Duration(milliseconds: 700) : Duration.zero,
        curve: Curves.easeOut,
        child: child,
      ),
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: _ScenePainter(widget.film, SceneView.alignmentFor(widget.focus ?? widget.film.scene.focus)),
        ),
      ),
    ),
  );
}

class _ScenePainter extends CustomPainter {
  _ScenePainter(this.film, this.alignment) : super(repaint: film);

  final SceneFilm film;
  final Alignment alignment;

  @override
  void paint(Canvas canvas, Size size) {
    final image = film.image;
    if (image == null || size.isEmpty) return;
    final whole = Size(image.width.toDouble(), image.height.toDouble());
    canvas.drawImageRect(
      image,
      alignment.inscribe(applyBoxFit(BoxFit.cover, whole, size).source, Offset.zero & whole),
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.low,
    );
  }

  @override
  bool shouldRepaint(_ScenePainter old) => old.film != film || old.alignment != alignment;
}
