import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../i18n/strings.g.dart';
import '../services/settings_mutation_service.dart';
import '../services/settings_service.dart';
import '../theme/aurora.dart';
import '../theme/mono_tokens.dart';
import '../utils/app_logger.dart';

/// Changes the app's language in place: the page stays where it is, and the new
/// language spreads over it from the button that was pressed.
///
/// A picture of the page in the old language lies on top while the page below
/// is rebuilt in the new one; then a circle opens in the picture. Back to the
/// base language the picture closes into the button instead.
class LanguageReveal extends StatefulWidget {
  const LanguageReveal({super.key, required this.child});

  final Widget child;

  static const Duration duration = Duration(milliseconds: 820);

  /// Switches to [locale], starting from the middle of the widget [context]
  /// belongs to. Does nothing while another switch is under way.
  static Future<void> switchTo(BuildContext context, AppLocale locale) async {
    if (locale == LocaleSettings.currentLocale) return;
    final host = context.findAncestorStateOfType<_LanguageRevealState>();
    if (host == null) return _apply(context, locale);
    final box = context.findRenderObject();
    final origin = box is RenderBox && box.hasSize ? box.localToGlobal(box.size.center(Offset.zero)) : null;
    await host._switchTo(locale, origin: origin);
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
  Offset _origin = Offset.zero;
  bool _closing = false;
  bool _switching = false;

  @override
  void dispose() {
    _progress.dispose();
    _before?.dispose();
    super.dispose();
  }

  Future<void> _switchTo(AppLocale locale, {Offset? origin}) async {
    if (_switching) return;
    _switching = true;
    try {
      if (!MediaQuery.disableAnimationsOf(context)) await _takePicture(origin);
      if (!mounted) return;
      _closing = locale == AppLocale.en;
      await LanguageReveal._apply(context, locale);
      if (_before == null) return;
      // The rebuild is one long frame. The motion starts after it.
      await WidgetsBinding.instance.endOfFrame;
      if (mounted) await _progress.forward(from: 0).orCancel;
    } on TickerCanceled {
      // The app closed halfway.
    } finally {
      _switching = false;
      if (mounted) {
        final before = _before;
        setState(() => _before = null);
        _progress.value = 0;
        before?.dispose();
      }
    }
  }

  Future<void> _takePicture(Offset? origin) async {
    final ratio = MediaQuery.devicePixelRatioOf(context);
    WidgetsBinding.instance.scheduleFrame();
    await WidgetsBinding.instance.endOfFrame;
    final page = _pageKey.currentContext?.findRenderObject();
    if (!mounted || page is! RenderRepaintBoundary || !page.hasSize) return;
    try {
      final picture = page.toImageSync(pixelRatio: ratio);
      setState(() {
        _before = picture;
        _origin = origin == null ? Offset.zero : page.globalToLocal(origin);
      });
    } catch (error, stackTrace) {
      // The language still changes, only without the motion.
      appLogger.w('No picture for the language switch', error: error, stackTrace: stackTrace);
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
                painter: LanguageRevealPainter(
                  before: before,
                  origin: _origin,
                  progress: _progress,
                  closing: _closing,
                  glow: tokens(context).auroraLine.colors.last,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// The old page with a growing hole in it, or drawn together to a point when
/// [closing], with a line of light along the edge.
@visibleForTesting
class LanguageRevealPainter extends CustomPainter {
  LanguageRevealPainter({
    required this.before,
    required this.origin,
    required this.progress,
    required this.closing,
    required this.glow,
  }) : super(repaint: progress);

  final ui.Image before;
  final Offset origin;
  final Animation<double> progress;
  final bool closing;
  final Color glow;

  static const _motion = Cubic(0.55, 0.05, 0.2, 1);

  /// From [origin] to the corner furthest away, with room for the light.
  double _reach(Size size) {
    final dx = math.max(origin.dx, size.width - origin.dx);
    final dy = math.max(origin.dy, size.height - origin.dy);
    return math.sqrt(dx * dx + dy * dy);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final page = Offset.zero & size;
    final at = _motion.transform(progress.value);
    final radius = _reach(size) * (closing ? 1 - at : at);
    final circle = Path()..addOval(Rect.fromCircle(center: origin, radius: radius));

    canvas.save();
    canvas.clipPath(
      closing
          ? circle
          : (Path()
              ..addRect(page)
              ..addPath(circle, Offset.zero)
              ..fillType = PathFillType.evenOdd),
    );
    canvas.drawImageRect(
      before,
      Offset.zero & Size(before.width.toDouble(), before.height.toDouble()),
      page,
      Paint()..filterQuality = FilterQuality.none,
    );
    canvas.restore();

    if (radius <= 0) return;
    // Lit on the way, gone at both ends.
    final light = math.sin(math.pi * progress.value).clamp(0.0, 1.0);
    if (light == 0) return;
    // A bright line with light around it, longer on the side of the new page.
    // One gradient: a blurred line this large is slow, and comes out wrong on
    // some graphics drivers.
    const ahead = 46.0;
    const behind = 170.0;
    const line = 1.6;
    final (inside, outside) = closing ? (ahead, behind) : (behind, ahead);
    double stop(double at) => (at / (radius + outside)).clamp(0.0, 1.0);
    canvas.drawRect(
      page,
      Paint()
        ..shader = ui.Gradient.radial(
          origin,
          radius + outside,
          [
            glow.withValues(alpha: 0),
            glow.withValues(alpha: 0.30 * light),
            glow.withValues(alpha: 0.95 * light),
            glow.withValues(alpha: 0.30 * light),
            glow.withValues(alpha: 0),
          ],
          [stop(radius - inside), stop(radius - line), stop(radius), stop(radius + line), 1],
        ),
    );
  }

  @override
  bool shouldRepaint(LanguageRevealPainter old) =>
      old.before != before || old.origin != origin || old.closing != closing || old.glow != glow;
}
