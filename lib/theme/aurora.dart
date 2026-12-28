import 'package:flutter/material.dart';

import 'mono_tokens.dart';

/// The app's signature gradient: the theme accent swept towards violet.
///
/// Derived from the accent so every theme keeps it, and flat for the
/// monochrome themes, whose accent has no hue to sweep.
extension Aurora on MonoTokens {
  bool get _isMonochrome => HSLColor.fromColor(accent).saturation < 0.12;

  List<Color> get auroraColors {
    if (_isMonochrome) return [accent, accent, accent];
    final base = HSLColor.fromColor(accent);
    Color stop(double turn, double lightness) => base
        .withHue((base.hue + turn) % 360)
        .withSaturation(base.saturation.clamp(0.6, 0.9))
        .withLightness(lightness)
        .toColor();
    return [stop(4, 0.50), stop(32, 0.58), stop(66, 0.60)];
  }

  LinearGradient get aurora => LinearGradient(colors: auroraColors);

  /// Text and icons drawn on [aurora].
  Color get onAurora => _isMonochrome ? bg : Colors.white;

  /// Raised translucent panel: brighter at the lit top-left edge.
  LinearGradient get glass => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [text.withValues(alpha: 0.13), text.withValues(alpha: 0.05)],
  );
}

/// The theme colour lit from three corners, drawn over whatever is behind it.
class AuroraGlow extends StatelessWidget {
  const AuroraGlow({super.key, this.strength = 1});

  final double strength;

  @override
  Widget build(BuildContext context) {
    final colors = tokens(context).auroraColors;
    Widget glow(Alignment center, double radius, Color color, double alpha) => Positioned.fill(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: center,
            radius: radius,
            colors: [
              color.withValues(alpha: alpha * strength),
              color.withValues(alpha: 0),
            ],
          ),
        ),
      ),
    );
    return IgnorePointer(
      child: RepaintBoundary(
        child: Stack(
          children: [
            glow(const Alignment(-0.9, -1.1), 1.1, colors[0], 0.16),
            glow(const Alignment(1.1, -0.2), 0.9, colors[2], 0.13),
            glow(const Alignment(-0.3, 1.4), 1.0, colors[1], 0.14),
          ],
        ),
      ),
    );
  }
}

/// Page background: the theme background under an [AuroraGlow].
class AuroraBackground extends StatelessWidget {
  const AuroraBackground({super.key, this.child, this.strength = 1});

  final Widget? child;
  final double strength;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: tokens(context).bg,
      child: Stack(
        fit: StackFit.expand,
        children: [
          AuroraGlow(strength: strength),
          ?child,
        ],
      ),
    );
  }
}

/// Pill button filled with [Aurora.aurora]; lifts and glows under the mouse.
class AuroraButton extends StatefulWidget {
  const AuroraButton({super.key, required this.onPressed, required this.child, this.height = 48, this.expand = false});

  final VoidCallback? onPressed;
  final Widget child;
  final double height;
  final bool expand;

  @override
  State<AuroraButton> createState() => _AuroraButtonState();
}

class _AuroraButtonState extends State<AuroraButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final t = tokens(context);
    final enabled = widget.onPressed != null;
    final radius = BorderRadius.circular(widget.height / 2);
    return Semantics(
      button: true,
      enabled: enabled,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onPressed,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          child: AnimatedScale(
            scale: _pressed
                ? 0.97
                : _hovered && enabled
                ? 1.03
                : 1,
            duration: t.fast,
            curve: Curves.easeOut,
            child: AnimatedContainer(
              duration: t.normal,
              height: widget.height,
              width: widget.expand ? double.infinity : null,
              padding: const EdgeInsets.symmetric(horizontal: 26),
              decoration: BoxDecoration(
                gradient: t.aurora,
                borderRadius: radius,
                boxShadow: [
                  BoxShadow(
                    color: t.auroraColors[1].withValues(alpha: _hovered && enabled ? 0.55 : 0.28),
                    blurRadius: _hovered ? 30 : 18,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Center(
                widthFactor: 1,
                child: IconTheme.merge(
                  data: IconThemeData(color: t.onAurora, size: 22),
                  child: DefaultTextStyle.merge(
                    style: TextStyle(color: t.onAurora, fontSize: 15, fontWeight: FontWeight.w700),
                    child: widget.child,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Translucent pill or circle for the actions beside an [AuroraButton].
class GlassButton extends StatefulWidget {
  const GlassButton({
    super.key,
    required this.onPressed,
    required this.child,
    this.size = 48,
    this.tooltip,
    this.round = false,
  });

  final VoidCallback? onPressed;
  final Widget child;
  final double size;
  final String? tooltip;
  final bool round;

  @override
  State<GlassButton> createState() => _GlassButtonState();
}

class _GlassButtonState extends State<GlassButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final t = tokens(context);
    final button = Semantics(
      button: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onPressed,
          child: AnimatedContainer(
            duration: t.fast,
            height: widget.size,
            width: widget.round ? widget.size : null,
            padding: widget.round ? EdgeInsets.zero : const EdgeInsets.symmetric(horizontal: 22),
            decoration: BoxDecoration(
              color: t.text.withValues(alpha: _hovered ? 0.24 : 0.13),
              borderRadius: BorderRadius.circular(widget.size / 2),
              border: Border.all(color: t.text.withValues(alpha: _hovered ? 0.45 : 0.18)),
            ),
            child: Center(
              widthFactor: 1,
              child: IconTheme.merge(
                data: IconThemeData(color: t.text, size: widget.size * 0.46),
                child: DefaultTextStyle.merge(
                  style: TextStyle(color: t.text, fontSize: 15, fontWeight: FontWeight.w600),
                  child: widget.child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final tooltip = widget.tooltip;
    return tooltip == null ? button : Tooltip(message: tooltip, child: button);
  }
}
