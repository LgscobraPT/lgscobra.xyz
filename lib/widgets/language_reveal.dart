import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../i18n/strings.g.dart';
import '../services/settings_mutation_service.dart';
import '../services/settings_service.dart';
import '../theme/aurora.dart';
import '../theme/mono_tokens.dart';
import '../utils/app_logger.dart';

/// Changes the app's language in place: the page stays where it is, and flutters
/// once like the flag that was pressed. The language changes in the folds.
///
/// Pictures of the page in the old and in the new language hang as one piece of
/// cloth over the page itself, which is rebuilt below. What both have in common
/// runs through; only the words are different when the wave has passed.
class LanguageReveal extends StatefulWidget {
  const LanguageReveal({super.key, required this.child});

  final Widget child;

  static const Duration duration = Duration(milliseconds: 1150);

  /// Switches to [locale]. The wave starts on the side of the page where the
  /// widget [context] belongs to is. With [corners] that widget, rounded by
  /// them, stays in front of the cloth and goes on moving by itself. Does
  /// nothing while another switch is under way.
  static Future<void> switchTo(BuildContext context, AppLocale locale, {Radius? corners}) async {
    if (locale == LocaleSettings.currentLocale) return;
    final host = context.findAncestorStateOfType<_LanguageRevealState>();
    if (host == null) return _apply(context, locale);
    final box = context.findRenderObject();
    await host._switchTo(locale, from: box is RenderBox && box.hasSize ? box : null, corners: corners);
  }

  static Future<void> _apply(BuildContext context, AppLocale locale) async {
    await const SettingsMutationService().write(context, SettingsService.appLocale, locale, rebuildRoot: false);
    _rebuildEverything();
  }

  /// Most texts are read from the global `t`, which rebuilds nobody by itself.
  /// Marking what is on the tree keeps every page, scroll position and field,
  /// which starting the app over would lose.
  static void _rebuildEverything() {
    void mark(Element element) {
      element.markNeedsBuild();
      element.visitChildren(mark);
    }

    WidgetsBinding.instance.rootElement?.visitChildren(mark);
  }

  @override
  State<LanguageReveal> createState() => _LanguageRevealState();
}

class _LanguageRevealState extends State<LanguageReveal> with SingleTickerProviderStateMixin {
  final GlobalKey _pageKey = GlobalKey();
  late final AnimationController _progress = AnimationController(vsync: this, duration: LanguageReveal.duration);
  ui.Image? _before;
  ui.Image? _after;
  bool _fromRight = false;
  RRect? _inFront;
  bool _switching = false;

  @override
  void dispose() {
    _progress.dispose();
    _before?.dispose();
    _after?.dispose();
    super.dispose();
  }

  Future<void> _switchTo(AppLocale locale, {RenderBox? from, Radius? corners}) async {
    if (_switching) return;
    _switching = true;
    try {
      if (!MediaQuery.disableAnimationsOf(context)) {
        WidgetsBinding.instance.scheduleFrame();
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted) return;
        // Two pictures of this very frame. The first is there at once and holds
        // the page still while the one for the wave is on its way.
        final still = _takeStill();
        final ready = _takePicture();
        final page = _page;
        // On the page itself, which a television shows enlarged.
        final origin = from == null || page == null || !from.attached
            ? null
            : MatrixUtils.transformRect(from.getTransformTo(page), Offset.zero & from.size);
        setState(() {
          _before = still;
          _fromRight = origin != null && origin.center.dx > page!.size.width / 2;
          _inFront = origin == null || corners == null ? null : RRect.fromRectAndRadius(origin, corners);
        });
        final before = await ready;
        if (!mounted) {
          before?.dispose();
          return;
        }
        setState(() => _before = before);
        still?.dispose();
      }
      await LanguageReveal._apply(context, locale);
      if (_before == null) return;
      // The rebuild is one long frame. The motion starts after it.
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final after = await _takePicture();
      if (!mounted) {
        after?.dispose();
        return;
      }
      if (after == null) return;
      setState(() => _after = after);
      await _progress.forward(from: 0).orCancel;
    } on TickerCanceled {
      // The app closed halfway.
    } finally {
      _switching = false;
      if (mounted) {
        final pictures = [_before, _after];
        setState(() => _before = _after = null);
        _progress.value = 0;
        for (final picture in pictures) {
          picture?.dispose();
        }
      }
    }
  }

  RenderRepaintBoundary? get _page {
    final page = _pageKey.currentContext?.findRenderObject();
    return page is RenderRepaintBoundary && page.hasSize ? page : null;
  }

  /// The page as a picture that stays with the graphics thread. Never draw one
  /// through a shader: the engine compares the shaders of a canvas on this
  /// thread, and with Skia, as on Windows, that reaches into the memory of the
  /// graphics thread. It closed the app now and then.
  ui.Image? _takeStill() {
    try {
      return _page?.toImageSync(pixelRatio: MediaQuery.devicePixelRatioOf(context));
    } catch (error, stackTrace) {
      appLogger.w('No still for the language switch', error: error, stackTrace: stackTrace);
      return null;
    }
  }

  /// The page as a picture in ordinary memory, safe to draw in any way.
  Future<ui.Image?> _takePicture() async {
    try {
      return await _page?.toImage(pixelRatio: MediaQuery.devicePixelRatioOf(context));
    } catch (error, stackTrace) {
      // The language still changes, only without the motion.
      appLogger.w('No picture for the language switch', error: error, stackTrace: stackTrace);
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final before = _before;
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(key: _pageKey, child: widget.child),
        if (before != null)
          IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: LanguageWavePainter(
                  before: before,
                  after: _after,
                  progress: _progress,
                  fromRight: _fromRight,
                  inFront: _inFront,
                  sheen: Color.lerp(tokens(context).auroraLine.colors.last, Colors.white, 0.6)!,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// The page as cloth: a wave runs over it from one side, [before] ahead of it
/// and [after] behind it.
///
/// A mesh lies over the page. Its points stay where they are and only look up
/// the picture a little beside themselves, so the cloth never leaves the edges
/// of the window bare.
@visibleForTesting
class LanguageWavePainter extends CustomPainter {
  LanguageWavePainter({
    required this.before,
    required this.after,
    required this.progress,
    required this.fromRight,
    required this.inFront,
    required this.sheen,
  }) : super(repaint: progress);

  final ui.Image before;

  /// Null until the page has been rebuilt; [before] lies still until then. From
  /// then on both go through shaders and must be in ordinary memory.
  final ui.Image? after;
  final Animation<double> progress;
  final bool fromRight;

  /// Left open, so that what is there on the page itself shows.
  final RRect? inFront;

  /// The light on the folds.
  final Color sheen;

  static const _motion = Cubic(0.35, 0.1, 0.45, 1);

  /// Folds in the wave. An odd number puts its middle, where the language
  /// changes, in the shade.
  static const _folds = 3;

  /// The cloth is pinned where [inFront] is, and hangs free further away. So
  /// the pictures of it stay hidden behind it.
  double _slack(double x, double y, double cell) {
    final pin = inFront?.outerRect.inflate(cell);
    if (pin == null) return 1;
    final dx = math.max(0.0, math.max(pin.left - x, x - pin.right));
    final dy = math.max(0.0, math.max(pin.top - y, y - pin.bottom));
    return Curves.easeInOut.transform((math.sqrt(dx * dx + dy * dy) / 90).clamp(0.0, 1.0));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final after = this.after;
    final page = Offset.zero & size;
    final cloth = Path()..addRect(page);
    if (inFront case final inFront?) {
      cloth
        ..addRRect(inFront)
        ..fillType = PathFillType.evenOdd;
    }
    canvas.clipPath(cloth);
    if (after == null || progress.value == 0) {
      canvas.drawImageRect(
        before,
        Offset.zero & Size(before.width.toDouble(), before.height.toDouble()),
        page,
        Paint()..filterQuality = FilterQuality.none,
      );
      return;
    }

    // Leaning a little, as cloth held at its top corner does.
    const lean = 0.34;
    final norm = 1 / math.sqrt(1 + lean * lean);
    final length = (size.width + size.height * lean) * norm;
    final wave = (length * 0.72).clamp(340.0, 1300.0);
    final front = _motion.transform(progress.value) * (length + wave);
    final rise = (size.shortestSide * 0.019).clamp(8.0, 18.0);

    // Fine enough for a fold, and no finer: the points move on every frame.
    final cell = math.max(wave / _folds / 14, math.sqrt(size.width * size.height / 9000));
    final columns = (size.width / cell).ceil();
    final rows = (size.height / cell).ceil();
    final count = (columns + 1) * (rows + 1);
    final points = Float32List(count * 2);
    final looks = Float32List(count * 2);
    final fade = Int32List(count);
    final light = Int32List(count);
    final sheenRgb = sheen.toARGB32() & 0xFFFFFF;

    var i = 0;
    for (var row = 0; row <= rows; row++) {
      final y = size.height * row / rows;
      for (var column = 0; column <= columns; column++, i++) {
        final x = size.width * column / columns;
        final along = ((fromRight ? size.width - x : x) + y * lean) * norm;
        final at = ((front - along) / wave).clamp(0.0, 1.0);
        points[i * 2] = x;
        points[i * 2 + 1] = y;
        looks[i * 2] = x;
        looks[i * 2 + 1] = y;
        fade[i] = at < 0.5 ? 0x00FFFFFF : 0xFFFFFFFF;
        // Most of the page lies still at any moment.
        if (at <= 0 || at >= 1) continue;

        final arch = math.sin(math.pi * at);
        final swell = arch * arch;
        final phase = 2 * math.pi * _folds * at;
        final height = math.sin(phase) * swell * rise * _slack(x, y, cell);
        looks[i * 2] += (fromRight ? -height : height) * 0.45;
        looks[i * 2 + 1] += height;

        final shown = Curves.easeInOut.transform(((at - 0.45) / 0.10).clamp(0.0, 1.0));
        fade[i] = (shown * 255).round() << 24 | 0xFFFFFF;
        final slope = math.cos(phase) * swell;
        light[i] = slope > 0 ? (slope * 0.17 * 255).round() << 24 | sheenRgb : (-slope * 0.42 * 255).round() << 24;
      }
    }

    final corners = Uint16List(columns * rows * 6);
    var c = 0;
    for (var row = 0; row < rows; row++) {
      for (var column = 0; column < columns; column++) {
        final a = row * (columns + 1) + column;
        final b = a + columns + 1;
        corners
          ..[c++] = a
          ..[c++] = a + 1
          ..[c++] = b
          ..[c++] = a + 1
          ..[c++] = b + 1
          ..[c++] = b;
      }
    }

    void lay({ui.Image? picture, Int32List? colors}) {
      final paint = Paint();
      if (picture != null) {
        paint.shader = ui.ImageShader(
          picture,
          TileMode.clamp,
          TileMode.clamp,
          Matrix4.diagonal3Values(size.width / picture.width, size.height / picture.height, 1).storage,
          filterQuality: FilterQuality.low,
        );
      }
      final mesh = ui.Vertices.raw(
        VertexMode.triangles,
        points,
        textureCoordinates: picture == null ? null : looks,
        colors: colors,
        indices: corners,
      );
      canvas.drawVertices(mesh, picture == null ? BlendMode.dst : BlendMode.modulate, paint);
      mesh.dispose();
      paint.shader?.dispose();
    }

    lay(picture: before);
    lay(picture: after, colors: fade);
    lay(colors: light);
  }

  @override
  bool shouldRepaint(LanguageWavePainter old) =>
      old.before != before ||
      old.after != after ||
      old.fromRight != fromRight ||
      old.inFront != inFront ||
      old.sheen != sheen;
}
