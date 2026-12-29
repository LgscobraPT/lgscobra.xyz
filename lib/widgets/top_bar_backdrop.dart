import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../theme/mono_motion.dart';
import '../theme/mono_tokens.dart';

/// Whether a page has moved from its top, for the bar above it.
class PageMoved extends ValueNotifier<bool> {
  PageMoved() : super(false);

  /// Less than this leaves the bar as it is.
  static const double _slack = 24;

  /// A page whose heading floats is two scroll views, one in the other, and
  /// either may stand at its top while the other does not.
  final Map<int, double> _byDepth = {};
  bool _disposed = false;

  /// Takes in what the scroll views of the page report, for a
  /// [NotificationListener] around it. That includes their first layout: a page
  /// that is built anew is at its top without having scrolled there.
  bool follow(ViewportNotificationMixin notification) {
    final metrics = switch (notification) {
      ScrollNotification(:final metrics) || ScrollMetricsNotification(:final metrics) => metrics,
      _ => null,
    };
    if (metrics == null || metrics.axis != Axis.vertical) return false;
    _byDepth[notification.depth] = metrics.extentBefore;
    _settle();
    return false;
  }

  /// For a page about to be replaced.
  void reset() {
    _byDepth.clear();
    _settle();
  }

  void _settle() {
    final moved = _byDepth.values.any((offset) => offset > _slack);
    if (moved == value) return;
    // A list that gets shorter reports it while the page is being laid out,
    // when nothing may be rebuilt.
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (!_disposed) _settle();
      });
      return;
    }
    value = moved;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// What the desktop top bar stands on.
///
/// At the top of a page that is no more than a shade, so its picture runs up
/// behind the bar. Once the page moves, an island of dark glass closes in
/// around the bar's own content, and what passes behind it sinks into the dark
/// before it reaches the edge of the window. Nothing here is as wide as the
/// window, so there is no strip and no line across the page.
class TopBarBackdrop extends StatelessWidget {
  const TopBarBackdrop({
    super.key,
    required this.moved,
    required this.height,
    required this.start,
    required this.end,
    required this.child,
  });

  /// Whether the page below has moved from its top.
  final ValueListenable<bool> moved;
  final double height;

  /// Where the island ends at either side.
  final double start;
  final double end;
  final Widget child;

  /// Room above and below the island.
  static const double gap = 8;

  /// How far below the bar the dark reaches.
  static const double _reach = 44;

  /// How far outside its place the island starts.
  static const double _lift = 22;

  @override
  Widget build(BuildContext context) {
    final duration = MediaQuery.disableAnimationsOf(context) ? Duration.zero : MonoMotion.shape(context);
    return SizedBox(
      height: height,
      child: ValueListenableBuilder<bool>(
        valueListenable: moved,
        child: child,
        // In its own time and always all the way: a mouse wheel moves the page
        // in leaps, and tied to the page the island would stay half drawn.
        builder: (context, moved, child) => TweenAnimationBuilder<double>(
          tween: Tween<double>(end: moved ? 1 : 0),
          duration: duration,
          curve: Curves.easeOutCubic,
          child: child,
          builder: (context, progress, child) => Stack(
            clipBehavior: Clip.none,
            fit: StackFit.expand,
            children: [
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: height + _reach * progress,
                child: _Dark(progress: progress),
              ),
              if (progress > 0)
                Positioned(
                  top: gap - _lift * (1 - progress),
                  bottom: gap - _lift * (1 - progress),
                  left: start - _lift * (1 - progress),
                  right: end - _lift * (1 - progress),
                  child: _Island(progress: progress),
                ),
              child!,
            ],
          ),
        ),
      ),
    );
  }
}

/// The page sinking into its background towards the top.
class _Dark extends StatelessWidget {
  const _Dark({required this.progress});

  final double progress;

  @override
  Widget build(BuildContext context) {
    final bg = tokens(context).bg;
    Color shade(double rest, double moved) => bg.withValues(alpha: lerpDouble(rest, moved, progress));
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            // Leaves in steps that shrink, so that no edge shows.
            colors: [shade(0.72, 0.90), shade(0.54, 0.68), shade(0.36, 0.40), shade(0.18, 0.15), shade(0, 0)],
          ),
        ),
      ),
    );
  }
}

class _Island extends StatelessWidget {
  const _Island({required this.progress});

  final double progress;

  static const double _blur = 24;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final shadow = Theme.of(context).brightness == Brightness.dark ? 0.45 : 0.16;
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final radius = BorderRadius.circular(constraints.maxHeight / 2);
          return DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: radius,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: shadow * progress),
                  blurRadius: 28,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: radius,
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: _blur * progress, sigmaY: _blur * progress),
                child: DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    border: Border.all(color: tk.text.withValues(alpha: 0.12 * progress)),
                  ),
                  child: ColoredBox(color: tk.surface.withValues(alpha: 0.72 * progress)),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
