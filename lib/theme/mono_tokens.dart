import 'dart:ui';
import 'package:flutter/material.dart';

MonoTokens tokens(BuildContext context) {
  final theme = Theme.of(context);
  return theme.extension<MonoTokens>() ?? MonoTokens.fromColorScheme(theme.colorScheme);
}

/// M3E connected-group geometry for item [index] of a [count]-item group:
/// large radii on the group's outer corners, small radii between adjacent
/// items. Pair with `MonoTokens.groupGap` spacing for the hairline gaps.
BorderRadius groupItemRadii(BuildContext context, int index, int count) {
  final t = tokens(context);
  return BorderRadius.vertical(
    top: Radius.circular(index == 0 ? t.radiusLg : t.radiusXs),
    bottom: Radius.circular(index == count - 1 ? t.radiusLg : t.radiusXs),
  );
}

@immutable
class MonoTokens extends ThemeExtension<MonoTokens> {
  /// Effectively-stadium radius for pill shapes; the renderer proportionally
  /// clamps oversized RRect radii (same trick as FocusableButton).
  static const double radiusFull = 100;

  final double radiusSm;
  final double radiusMd;

  /// Outer corners of M3E grouped-list cards and connected button groups.
  final double radiusLg;

  /// Inner corners between adjacent items of an M3E group.
  final double radiusXs;

  /// Gap between adjacent items of an M3E group.
  final double groupGap;

  final double space;
  final Duration fast;
  final Duration normal;
  final Duration slow;

  /// M3E shape-morph duration (segment square→pill and friends).
  final Duration expressive;
  final Color bg;
  final Color surface;
  final Color outline;
  final Color text;
  final Color textMuted;

  /// Interactive and selected-state colour; equal to [text] on the built-in
  /// themes. Mirrors `colorScheme.primary`.
  final Color accent;

  /// Mirrors `MonoPalette.accentFills`: false keeps large fills black and
  /// leaves [accent] for lines and small marks.
  final bool accentFills;

  /// Mirror `MonoPalette.fill` and `MonoPalette.onFill`: main buttons in a
  /// colour of their own, on the page of a title.
  final Color? fill;
  final Color? onFill;

  const MonoTokens({
    required this.radiusSm,
    required this.radiusMd,
    required this.radiusLg,
    required this.radiusXs,
    required this.groupGap,
    required this.space,
    required this.fast,
    required this.normal,
    required this.slow,
    required this.expressive,
    required this.bg,
    required this.surface,
    required this.outline,
    required this.text,
    required this.textMuted,
    required this.accent,
    this.accentFills = true,
    this.fill,
    this.onFill,
  });

  /// For screens shown under a plain Material theme, such as the start-up
  /// failure screen when the saved theme cannot be read.
  factory MonoTokens.fromColorScheme(ColorScheme scheme) => MonoTokens(
    radiusSm: 8,
    radiusMd: 12,
    radiusLg: 20,
    radiusXs: 5,
    groupGap: 2,
    space: 12,
    fast: const Duration(milliseconds: 120),
    normal: const Duration(milliseconds: 200),
    slow: const Duration(milliseconds: 300),
    expressive: const Duration(milliseconds: 350),
    bg: scheme.surface,
    surface: scheme.surfaceContainer,
    outline: scheme.outlineVariant,
    text: scheme.onSurface,
    textMuted: scheme.onSurfaceVariant,
    accent: scheme.primary,
  );

  @override
  MonoTokens copyWith({
    double? radiusSm,
    double? radiusMd,
    double? radiusLg,
    double? radiusXs,
    double? groupGap,
    double? space,
    Duration? fast,
    Duration? normal,
    Duration? slow,
    Duration? expressive,
    Color? bg,
    Color? surface,
    Color? outline,
    Color? text,
    Color? textMuted,
    Color? accent,
    bool? accentFills,
    Color? fill,
    Color? onFill,
  }) => MonoTokens(
    radiusSm: radiusSm ?? this.radiusSm,
    radiusMd: radiusMd ?? this.radiusMd,
    radiusLg: radiusLg ?? this.radiusLg,
    radiusXs: radiusXs ?? this.radiusXs,
    groupGap: groupGap ?? this.groupGap,
    space: space ?? this.space,
    fast: fast ?? this.fast,
    normal: normal ?? this.normal,
    slow: slow ?? this.slow,
    expressive: expressive ?? this.expressive,
    bg: bg ?? this.bg,
    surface: surface ?? this.surface,
    outline: outline ?? this.outline,
    text: text ?? this.text,
    textMuted: textMuted ?? this.textMuted,
    accent: accent ?? this.accent,
    accentFills: accentFills ?? this.accentFills,
    fill: fill ?? this.fill,
    onFill: onFill ?? this.onFill,
  );

  @override
  ThemeExtension<MonoTokens> lerp(covariant MonoTokens? other, double t) {
    if (other == null) return this;
    Color lerpC(Color a, Color b) => Color.lerp(a, b, t)!;
    // Without a fill of its own the button has the colour the theme gives it.
    Color own(MonoTokens tokens) => tokens.fill ?? (tokens.accentFills ? tokens.accent : tokens.text);
    Color onOwn(MonoTokens tokens) => tokens.onFill ?? tokens.bg;
    final filled = fill != null || other.fill != null;
    final there = t == 1 && other.fill == null;
    Duration lerpD(Duration a, Duration b) =>
        Duration(milliseconds: lerpDouble(a.inMilliseconds.toDouble(), b.inMilliseconds.toDouble(), t)!.round());
    return MonoTokens(
      radiusSm: lerpDouble(radiusSm, other.radiusSm, t)!,
      radiusMd: lerpDouble(radiusMd, other.radiusMd, t)!,
      radiusLg: lerpDouble(radiusLg, other.radiusLg, t)!,
      radiusXs: lerpDouble(radiusXs, other.radiusXs, t)!,
      groupGap: lerpDouble(groupGap, other.groupGap, t)!,
      space: lerpDouble(space, other.space, t)!,
      fast: lerpD(fast, other.fast),
      normal: lerpD(normal, other.normal),
      slow: lerpD(slow, other.slow),
      expressive: lerpD(expressive, other.expressive),
      bg: lerpC(bg, other.bg),
      surface: lerpC(surface, other.surface),
      outline: lerpC(outline, other.outline),
      text: lerpC(text, other.text),
      textMuted: lerpC(textMuted, other.textMuted),
      accent: lerpC(accent, other.accent),
      accentFills: t < 0.5 ? accentFills : other.accentFills,
      fill: filled && !there ? lerpC(own(this), own(other)) : null,
      onFill: filled && !there ? lerpC(onOwn(this), onOwn(other)) : null,
    );
  }
}
