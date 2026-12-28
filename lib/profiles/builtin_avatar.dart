import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../widgets/app_icon.dart';

/// Pictures the app draws itself, for a profile without a photo.
enum BuiltinAvatar {
  movie(Symbols.theaters_rounded, Color(0xFF0A1B3D), Color(0xFF2C66C9)),
  popcorn(Symbols.fastfood_rounded, Color(0xFF12304A), Color(0xFF3E8FB8)),
  rocket(Symbols.rocket_launch_rounded, Color(0xFF05080F), Color(0xFF274B8F)),
  crown(Symbols.crown_rounded, Color(0xFF0F2A6B), Color(0xFF6AA2F5)),
  bolt(Symbols.bolt_rounded, Color(0xFF111827), Color(0xFF3B5B8C)),
  heart(Symbols.favorite_rounded, Color(0xFF0B2545), Color(0xFF4C86D9)),
  star(Symbols.star_rounded, Color(0xFF0A1220), Color(0xFF45608A)),
  music(Symbols.headphones_rounded, Color(0xFF06283D), Color(0xFF1F7FA8)),
  game(Symbols.sports_esports_rounded, Color(0xFF14213D), Color(0xFF4A74C4)),
  pet(Symbols.pets_rounded, Color(0xFF1B2635), Color(0xFF5E7FA8)),
  child(Symbols.child_care_rounded, Color(0xFF123A73), Color(0xFF7FB6FA)),
  moon(Symbols.dark_mode_rounded, Color(0xFF020409), Color(0xFF1C3A78));

  const BuiltinAvatar(this.icon, this.deep, this.light);

  final IconData icon;
  final Color deep;
  final Color light;

  static const _scheme = 'builtin:';

  /// How a profile stores this choice in its picture field.
  String get value => '$_scheme$name';

  static BuiltinAvatar? parse(String? value) {
    if (value == null || !value.startsWith(_scheme)) return null;
    final name = value.substring(_scheme.length);
    return values.where((avatar) => avatar.name == name).firstOrNull ?? movie;
  }

  /// Same name, same picture.
  static BuiltinAvatar forName(String name) => values[name.runes.fold(0, (sum, rune) => sum + rune) % values.length];
}

class BuiltinAvatarImage extends StatelessWidget {
  const BuiltinAvatarImage({super.key, required this.avatar, required this.size});

  final BuiltinAvatar avatar;
  final double size;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [avatar.light, avatar.deep],
        ),
      ),
      child: Center(
        child: AppIcon(avatar.icon, fill: 1, size: size * 0.5, color: Colors.white),
      ),
    );
  }
}
