import 'package:flutter/material.dart';

import '../../../i18n/strings.g.dart';
import '../../../theme/aurora.dart';
import '../../../theme/mono_tokens.dart';

/// The colours a person can give their page. The names are what the server
/// keeps: do not change them.
enum PersonLight {
  teal(Color(0xFF2FC0AC)),
  green(Color(0xFF63C16B)),
  amber(Color(0xFFF0AE3C)),
  orange(Color(0xFFF07E43)),
  red(Color(0xFFE9525A)),
  pink(Color(0xFFF07FA6)),
  silver(Color(0xFFC6CFDA));

  const PersonLight(this.color);

  final Color color;

  static PersonLight? of(String? name) => values.where((light) => light.name == name).firstOrNull;

  String get label => switch (this) {
    teal => t.people.look.teal,
    green => t.people.look.green,
    amber => t.people.look.amber,
    orange => t.people.look.orange,
    red => t.people.look.red,
    pink => t.people.look.pink,
    silver => t.people.look.silver,
  };
}

/// A [PersonLight] as the page uses it; that of the app without one.
@immutable
class LightTone {
  const LightTone({required this.mark, required this.dim, required this.glow});

  factory LightTone.of(BuildContext context, String? name) {
    final tk = tokens(context);
    final light = PersonLight.of(name);
    if (light == null) {
      final line = tk.auroraLine.colors;
      return LightTone(mark: line.last, dim: line.first, glow: tk.auroraLight.withValues(alpha: 1));
    }
    final hue = HSLColor.fromColor(light.color);
    final dark = tk.bg.computeLuminance() < 0.4;
    return LightTone(
      mark: dark ? light.color : hue.withLightness(hue.lightness * 0.72).toColor(),
      dim: hue.withLightness(hue.lightness * (dark ? 0.66 : 0.6)).toColor(),
      glow: hue.withLightness(hue.lightness * 0.5).toColor(),
    );
  }

  /// Lines, marks and whatever has to be seen.
  final Color mark;

  /// The far end of a line that ends in [mark].
  final Color dim;

  /// What it throws on the page.
  final Color glow;

  LinearGradient get line => LinearGradient(colors: [dim, mark]);
}
