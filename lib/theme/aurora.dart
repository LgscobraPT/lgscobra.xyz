import 'package:flutter/material.dart';

import 'mono_tokens.dart';

/// Marks what is switched on, over video and other surfaces that stay dark
/// whatever the theme.
const Color activeBlue = Color(0xFF6AA2F5);

/// The app's signature gradient: the theme accent from its darkest shade up.
///
/// One hue throughout, derived from the accent so every theme keeps it, and
/// flat for the monochrome themes, whose accent has no hue to shade.
extension Aurora on MonoTokens {
  bool get _isMonochrome => HSLColor.fromColor(accent).saturation < 0.12;

  Color _shade(double lightness) {
    final base = HSLColor.fromColor(accent);
    return base.withSaturation(base.saturation.clamp(0.55, 0.82)).withLightness(lightness).toColor();
  }

  /// Fills that carry text: deep enough for white at every stop.
  List<Color> get auroraColors => _isMonochrome ? [accent, accent, accent] : [_shade(0.22), _shade(0.32), _shade(0.44)];

  LinearGradient get aurora => LinearGradient(colors: auroraColors);

  /// Thin lines and small marks on a dark page, where [aurora] would sink.
  LinearGradient get auroraLine =>
      LinearGradient(colors: _isMonochrome ? [accent, accent] : [_shade(0.44), _shade(0.62)]);

  /// Text and icons drawn on [aurora].
  Color get onAurora => _isMonochrome ? bg : Colors.white;
}

/// The theme colour falling from the top of the page into the background.
class AuroraGlow extends StatelessWidget {
  const AuroraGlow({super.key, this.strength = 1});

  final double strength;

  @override
  Widget build(BuildContext context) {
    final color = tokens(context).auroraColors[1];
    // A single gradient over the part it reaches; nothing is painted below.
    return IgnorePointer(
      child: Align(
        alignment: Alignment.topCenter,
        child: FractionallySizedBox(
          widthFactor: 1,
          heightFactor: 0.62,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  color.withValues(alpha: 0.30 * strength),
                  color.withValues(alpha: 0),
                ],
              ),
            ),
          ),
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
    final ink = enabled ? t.onAurora : t.onAurora.withValues(alpha: 0.5);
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
            scale: _pressed && enabled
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
              padding: EdgeInsets.symmetric(horizontal: widget.expand ? 8 : 26),
              decoration: BoxDecoration(
                gradient: enabled
                    ? t.aurora
                    : LinearGradient(colors: [for (final color in t.auroraColors) color.withValues(alpha: 0.4)]),
                borderRadius: radius,
                boxShadow: [
                  BoxShadow(
                    color: t.auroraColors[1].withValues(
                      alpha: !enabled
                          ? 0
                          : _hovered
                          ? 0.55
                          : 0.28,
                    ),
                    blurRadius: _hovered ? 30 : 18,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Center(
                widthFactor: 1,
                child: IconTheme.merge(
                  data: IconThemeData(color: ink, size: 22),
                  child: DefaultTextStyle.merge(
                    style: TextStyle(color: ink, fontSize: 15, fontWeight: FontWeight.w700),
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
    this.expand = false,
  });

  final VoidCallback? onPressed;
  final Widget child;
  final double size;
  final String? tooltip;
  final bool round;

  /// Fills the width it is given.
  final bool expand;

  @override
  State<GlassButton> createState() => _GlassButtonState();
}

class _GlassButtonState extends State<GlassButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final t = tokens(context);
    final enabled = widget.onPressed != null;
    final lit = _hovered && enabled;
    final ink = enabled ? t.text : t.text.withValues(alpha: 0.4);
    final button = Semantics(
      button: true,
      enabled: enabled,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onPressed,
          child: AnimatedContainer(
            duration: t.fast,
            height: widget.size,
            width: widget.round
                ? widget.size
                : widget.expand
                ? double.infinity
                : null,
            padding: widget.round ? EdgeInsets.zero : EdgeInsets.symmetric(horizontal: widget.expand ? 8 : 22),
            decoration: BoxDecoration(
              color: t.text.withValues(alpha: lit ? 0.24 : 0.13),
              borderRadius: BorderRadius.circular(widget.size / 2),
              border: Border.all(color: t.text.withValues(alpha: lit ? 0.45 : 0.18)),
            ),
            child: Center(
              widthFactor: 1,
              child: IconTheme.merge(
                data: IconThemeData(color: ink, size: widget.size * 0.46),
                child: DefaultTextStyle.merge(
                  style: TextStyle(color: ink, fontSize: 15, fontWeight: FontWeight.w600),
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
