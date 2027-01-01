import 'package:flutter/material.dart';

import '../swipe/film_light.dart';
import '../theme/mono_theme.dart';
import '../theme/mono_tokens.dart';
import 'picture_tones.dart';
import 'title_mood.dart';

/// How the page of one title looks: its colours and its mood.
@immutable
class TitleLook {
  TitleLook({required this.tones, required this.mood, TitleMood? lettering, this.light})
    : lettering = lettering ?? mood;

  final PictureTones tones;
  final TitleMood mood;

  /// The mood whose letters the headings have.
  final TitleMood lettering;

  /// The light its picture throws on the page.
  final LightField? light;

  /// The two colours that make the page, and the hue its dark is tinted with.
  ///
  /// A film with a cold and a warm colour gets the night from the cold one and
  /// its marks from the warm one, the way films are graded themselves: on an
  /// almost black page, blue still looks like night where orange looks like
  /// mud.
  late final ({double ground, Tone accent, Tone second}) _scheme = () {
    final PictureTones(:ground, :accent, :second) = tones;
    if (_isCold(accent.hue) && _isWarm(second.hue) && second.chroma > 0.06) {
      return (ground: accent.hue, accent: second, second: accent);
    }
    if (_isWarm(accent.hue) && _isCold(second.hue)) return (ground: second.hue, accent: accent, second: second);
    return (ground: ground.hue, accent: accent, second: second);
  }();

  static bool _isCold(double hue) => hue > 160 && hue < 315;
  static bool _isWarm(double hue) => hue > 320 || hue < 115;

  /// How much further than usual from black the page of this mood is.
  double get _lift => switch (mood) {
    TitleMood.playful => 0.022,
    TitleMood.tender || TitleMood.anime => 0.010,
    TitleMood.dread || TitleMood.night => -0.012,
    _ => 0,
  };

  /// [base] in the colours of the title. It stays what it is at heart: a dark
  /// theme stays dark, a light one light, and pure black stays black.
  MonoPalette paletteOver(MonoPalette base) => base.brightness == Brightness.dark ? _dark(base) : _light(base);

  static Color _color(Tone tone, [double alpha = 1]) => Color(0xFF000000 | tone.toRgb24()).withValues(alpha: alpha);

  static double _lightOf(Color color) => Tone.fromRgb(color.r, color.g, color.b).light;

  /// How light a mark has to be at least. A dark red is still red, a dark
  /// yellow is olive.
  static double _least(double hue) => 0.68 + 0.11 * _yellowness(hue);

  static double _yellowness(double hue) => (1 - Tone.between(hue, 98) / 40).clamp(0.0, 1.0);

  MonoPalette _dark(MonoPalette base) {
    final (:ground, :accent, second: _) = _scheme;
    final strength = tones.isGrey ? 0.0 : tones.ground.chroma;
    // None at all under a black and white film, a red coat or not.
    final tint = 0.012 * (strength / 0.015).clamp(0, 1);
    final isBlack = base.bg.toARGB32() == 0xFF000000;
    final page = Tone(
      (_lightOf(base.bg) + 0.022 + _lift).clamp(0.085, 0.28),
      (tint + strength * 0.26).clamp(0, 0.032),
      ground,
    );
    final surface = Tone(
      (_lightOf(base.surface) + 0.030 + _lift).clamp(0.16, 0.34),
      (tint + strength * 0.3).clamp(0, 0.044),
      ground,
    );
    final grey = tones.isGrey;
    final mark = grey
        ? const Tone(0.88, 0, 0)
        : Tone(
            (accent.light + 0.06).clamp(_least(accent.hue), 0.87),
            (accent.chroma * 1.2).clamp(0.035, 0.19),
            accent.hue,
          );
    final text = Tone(_lightOf(base.text).clamp(0.9, 1), grey ? 0 : 0.008, ground);
    final color = _color(mark);
    return MonoPalette(
      bg: isBlack ? base.bg : _color(grey ? page.copyWith(chroma: 0) : page),
      surface: _color(grey ? surface.copyWith(chroma: 0) : surface),
      outline: _color(text, base.outline.a),
      text: _color(text),
      textMuted: _color(text, base.textMuted.a),
      accent: color,
      accentFills: false,
      fill: color,
      onFill: _color(Tone(0.17, grey ? 0 : 0.03, accent.hue)),
    );
  }

  MonoPalette _light(MonoPalette base) {
    final (:ground, :accent, second: _) = _scheme;
    final grey = tones.isGrey;
    final strength = grey ? 0.0 : tones.ground.chroma;
    final mark = grey
        ? const Tone(0.30, 0, 0)
        : Tone(
            (accent.light - 0.14).clamp(0.44 + 0.11 * _yellowness(accent.hue), 0.55),
            (accent.chroma * 1.1).clamp(0.05, 0.19),
            accent.hue,
          );
    final text = Tone(0.22, grey ? 0 : 0.03, ground);
    final color = _color(mark);
    return MonoPalette(
      bg: _color(Tone(0.962, (strength * 0.16).clamp(0, 0.018), ground)),
      surface: _color(Tone(0.99, (strength * 0.06).clamp(0, 0.006), ground)),
      outline: _color(text, base.outline.a),
      text: _color(text),
      textMuted: _color(text, 0.68),
      accent: color,
      accentFills: false,
      fill: color,
      onFill: Colors.white,
    );
  }

  /// The colours that drift through the picture: the accent, the second colour,
  /// and something close to white, all bright enough to be light themselves.
  List<Color> get sparks {
    final (ground: _, :accent, :second) = _scheme;
    final grey = tones.isGrey;
    Tone bright(Tone tone) => Tone(tone.light.clamp(0.74, 0.86), grey ? 0 : tone.chroma.clamp(0.05, 0.17), tone.hue);
    return [_color(bright(accent)), _color(bright(second)), _color(Tone(0.95, grey ? 0 : 0.025, accent.hue))];
  }

  /// The theme of the page over [base], the one the app has.
  ThemeData themeOver(ThemeData base) {
    final tokens = base.extension<MonoTokens>();
    if (tokens == null) return base;
    final theme = monoThemeUncached(paletteOver(MonoPalette.of(tokens)));
    final texts = theme.textTheme;
    return theme.copyWith(
      textTheme: texts.copyWith(
        titleLarge: _lettered(texts.titleLarge),
        headlineMedium: _lettered(texts.headlineMedium),
        displaySmall: _lettered(texts.displaySmall),
      ),
    );
  }

  /// In [lettering], in the same room on the page.
  TextStyle? _lettered(TextStyle? style) {
    final size = style?.fontSize;
    if (style == null || size == null) return style?.copyWith(fontFamily: lettering.font);
    return style.copyWith(
      fontFamily: lettering.font,
      fontWeight: FontWeight.w700,
      fontSize: size * lettering.size,
      height: (style.height ?? 1.27) / lettering.size,
      letterSpacing: lettering.spacing,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is TitleLook &&
      other.mood == mood &&
      other.lettering == lettering &&
      identical(other.tones, tones) &&
      identical(other.light, light);

  @override
  int get hashCode => Object.hash(mood, lettering, tones, light);
}
