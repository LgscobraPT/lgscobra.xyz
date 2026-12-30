import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../theme/mono_tokens.dart';
import 'badge_kind.dart';

const _steel = [Color(0xFFF4F7FA), Color(0xFFAAB5C2), Color(0xFF66717F), Color(0xFFD5DDE6), Color(0xFF7C8795)];
const _gold = [Color(0xFFFFF0C4), Color(0xFFDDB050), Color(0xFF97671F), Color(0xFFFADF98), Color(0xFFAC7B2F)];

/// The picture of a badge: an enamel pin, or the place it will take while it
/// is not [earned].
class BadgePin extends StatelessWidget {
  const BadgePin(this.kind, {super.key, required this.size, this.earned = true, this.light});

  final BadgeKind kind;
  final double size;
  final bool earned;

  /// Where a streak of light crosses it: at -1 it has not reached the pin, at
  /// 1 it has passed. Null for none.
  final double? light;

  @override
  Widget build(BuildContext context) {
    if (!earned) return _EmptyPlace(kind, size: size);
    final pin = SvgPicture.asset(kind.picture, width: size, height: size);
    final light = this.light;
    if (light == null || light.abs() >= 1) return pin;
    return ShaderMask(
      blendMode: BlendMode.srcATop,
      shaderCallback: (bounds) => LinearGradient(
        begin: Alignment(light * 2 - 0.9, -0.5),
        end: Alignment(light * 2 + 0.9, 0.5),
        colors: const [Color(0x00FFFFFF), Color(0x8CFFFFFF), Color(0x00FFFFFF)],
      ).createShader(bounds),
      child: pin,
    );
  }
}

/// The back of a pin: bare metal, and what holds it.
class BadgePinBack extends StatelessWidget {
  const BadgePinBack(this.kind, {super.key, required this.size});

  final BadgeKind kind;
  final double size;

  @override
  Widget build(BuildContext context) {
    final metal = kind.rare ? _gold : _steel;
    return SizedBox.square(
      dimension: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          ShaderMask(
            blendMode: BlendMode.srcIn,
            shaderCallback: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: metal,
            ).createShader,
            child: SvgPicture.asset(kind.picture, width: size, height: size),
          ),
          Container(
            width: size * 0.2,
            height: size * 0.2,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.bottomRight,
                end: Alignment.topLeft,
                colors: [metal[0], metal[2]],
              ),
              border: Border.all(color: metal[2], width: size * 0.01),
            ),
            child: Container(
              width: size * 0.07,
              height: size * 0.07,
              decoration: BoxDecoration(shape: BoxShape.circle, color: metal[2]),
            ),
          ),
        ],
      ),
    );
  }
}

/// Cut into the page in the shape of the pin, its lower edge catching a little
/// light.
class _EmptyPlace extends StatelessWidget {
  const _EmptyPlace(this.kind, {required this.size});

  final BadgeKind kind;
  final double size;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    Widget cut(double strength) => SvgPicture.asset(
      kind.picture,
      width: size,
      height: size,
      colorFilter: ColorFilter.mode(Color.lerp(tk.bg, tk.text, strength)!, BlendMode.srcIn),
    );
    return Stack(
      children: [
        Transform.translate(offset: Offset(0, size * 0.014 + 0.4), child: cut(0.24)),
        cut(0.085),
      ],
    );
  }
}

/// A pin that rises and lets the light run over it while it is [lit].
class LivelyBadgePin extends StatefulWidget {
  const LivelyBadgePin(this.kind, {super.key, required this.size, required this.lit, this.earned = true});

  final BadgeKind kind;
  final double size;
  final bool lit;
  final bool earned;

  @override
  State<LivelyBadgePin> createState() => _LivelyBadgePinState();
}

class _LivelyBadgePinState extends State<LivelyBadgePin> with SingleTickerProviderStateMixin {
  late final _light = AnimationController(vsync: this, duration: const Duration(milliseconds: 700), value: 1);

  @override
  void didUpdateWidget(LivelyBadgePin old) {
    super.didUpdateWidget(old);
    if (widget.lit && !old.lit && widget.earned && !MediaQuery.disableAnimationsOf(context)) {
      unawaited(_light.forward(from: 0));
    }
  }

  @override
  void dispose() {
    _light.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final duration = tokens(context).expressive;
    return AnimatedRotation(
      turns: widget.lit && widget.earned ? -0.012 : 0,
      duration: duration,
      curve: Curves.easeOutBack,
      child: AnimatedScale(
        scale: widget.lit ? 1.09 : 1,
        duration: duration,
        curve: Curves.easeOutBack,
        child: AnimatedBuilder(
          animation: _light,
          builder: (context, _) =>
              BadgePin(widget.kind, size: widget.size, earned: widget.earned, light: _light.value * 2 - 1),
        ),
      ),
    );
  }
}
