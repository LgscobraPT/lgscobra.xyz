import 'package:flutter/material.dart';

/// The rows the drawn pictures are offered in.
enum BuiltinAvatarGroup { heroes, animals, faces, things }

/// What a drawn picture stands in front of.
enum AvatarBackdrop {
  night(Color(0xFF2F4468), Color(0xFF0A101C)),
  sky(Color(0xFF8FD0F8), Color(0xFF1F74C8)),
  sea(Color(0xFF6FD6CB), Color(0xFF0D6870)),
  mint(Color(0xFFA9E8B9), Color(0xFF2B8A58)),
  sun(Color(0xFFFFDF85), Color(0xFFE38E1F)),
  coral(Color(0xFFFFA98A), Color(0xFFCF4437)),
  rose(Color(0xFFFFC0CC), Color(0xFFD9567A)),
  sand(Color(0xFFF5E3C8), Color(0xFFB88958)),
  ice(Color(0xFFEAF4FC), Color(0xFF8DB3D6)),
  slate(Color(0xFF93A3B8), Color(0xFF384457));

  const AvatarBackdrop(this.light, this.deep);

  final Color light;
  final Color deep;
}

/// Pictures that come with the app, for a profile without a photo. They are
/// brought in by scripts/codegen/import_avatars.py.
///
/// A profile keeps the name of its picture, so a name is never taken away.
enum BuiltinAvatar {
  ninja(.heroes, .coral, bust: true),
  astronaut(.heroes, .night, bust: true),
  detective(.heroes, .sand, bust: true),
  hero(.heroes, .sun, bust: true),
  villain(.heroes, .mint, bust: true),
  wizard(.heroes, .rose, bust: true),
  elf(.heroes, .sea, bust: true),
  genie(.heroes, .sun, bust: true),
  vampire(.heroes, .slate, bust: true),
  zombie(.heroes, .coral, bust: true),
  troll(.heroes, .sky, bust: true),
  king(.heroes, .sky, bust: true),
  robot(.heroes, .sky),
  alien(.heroes, .night),
  invader(.heroes, .mint),
  ghost(.heroes, .night),
  skull(.heroes, .coral),
  pumpkin(.heroes, .night),
  ogre(.heroes, .sun),
  goblin(.heroes, .ice),
  clown(.heroes, .sun),
  devil(.heroes, .rose),
  snowman(.heroes, .sky),
  poop(.heroes, .sky),

  cat(.animals, .sky),
  dog(.animals, .sea),
  fox(.animals, .night),
  wolf(.animals, .sky),
  lion(.animals, .mint),
  tiger(.animals, .sea),
  panda(.animals, .mint),
  bear(.animals, .sun),
  polarBear(.animals, .sky),
  koala(.animals, .rose),
  rabbit(.animals, .coral),
  mouse(.animals, .sun),
  hamster(.animals, .sea),
  frog(.animals, .rose),
  monkey(.animals, .mint),
  pig(.animals, .sky),
  cow(.animals, .mint),
  unicorn(.animals, .night),
  dragon(.animals, .sun),
  raccoon(.animals, .coral),
  owl(.animals, .night),
  penguin(.animals, .ice),
  chick(.animals, .sky),
  octopus(.animals, .sea),
  shark(.animals, .sky),
  tRex(.animals, .sand),
  snake(.animals, .night),
  sloth(.animals, .sea),
  hedgehog(.animals, .mint),
  blackCat(.animals, .sun),
  parrot(.animals, .mint),
  flamingo(.animals, .sea),
  whale(.animals, .ice),
  turtle(.animals, .sand),
  bat(.animals, .night),
  pet(.animals, .sand),

  nerd(.faces, .sea),
  cool(.faces, .sky),
  cowboy(.faces, .sea),
  party(.faces, .night),
  starry(.faces, .sky),
  disguise(.faces, .mint),
  mindBlown(.faces, .night),
  sleepy(.faces, .night),
  frozen(.faces, .ice),
  woozy(.faces, .mint),

  movie(.things, .sun),
  popcorn(.things, .sky),
  projector(.things, .coral),
  tv(.things, .sand),
  masks(.things, .night),
  music(.things, .coral),
  game(.things, .mint),
  pizza(.things, .sea),
  burger(.things, .sky),
  ramen(.things, .sand),
  donut(.things, .mint),
  iceCream(.things, .rose),
  rocket(.things, .night),
  ufo(.things, .night),
  planet(.things, .night),
  moon(.things, .night),
  sun(.things, .sky),
  star(.things, .night),
  fire(.things, .night),
  bolt(.things, .night),
  heart(.things, .ice),
  crystalBall(.things, .rose),
  crown(.things, .coral),
  moai(.things, .sky),
  guitar(.things, .sun),
  football(.things, .mint),
  swords(.things, .coral),
  trophy(.things, .sea),
  diamond(.things, .night),
  clover(.things, .ice),
  mushroom(.things, .mint),
  cactus(.things, .sand),
  avocado(.things, .rose),
  dice(.things, .sea),
  child(.things, .sky);

  const BuiltinAvatar(this.group, this.backdrop, {this.bust = false});

  final BuiltinAvatarGroup group;
  final AvatarBackdrop backdrop;

  /// Someone seen down to the chest, who stands on the edge of the circle.
  final bool bust;

  static const _scheme = 'builtin:';

  /// How a profile stores this choice in its picture field.
  String get value => '$_scheme$name';

  AssetImage get picture =>
      AssetImage('assets/avatars/${name.replaceAllMapped(_capital, (letter) => '_${letter[0]!.toLowerCase()}')}.webp');
  static final _capital = RegExp('[A-Z]');

  static BuiltinAvatar? parse(String? value) {
    if (value == null || !value.startsWith(_scheme)) return null;
    final name = value.substring(_scheme.length);
    return values.where((avatar) => avatar.name == name).firstOrNull ?? movie;
  }

  static List<BuiltinAvatar> of(BuiltinAvatarGroup group) => [
    for (final avatar in values)
      if (avatar.group == group) avatar,
  ];

  /// Same name, same picture. An animal, as nobody chose it.
  static BuiltinAvatar forName(String name) {
    final animals = of(.animals);
    return animals[name.runes.fold(0, (sum, rune) => sum + rune) % animals.length];
  }
}

class BuiltinAvatarImage extends StatelessWidget {
  const BuiltinAvatarImage({super.key, required this.avatar, required this.size});

  final BuiltinAvatar avatar;
  final double size;

  @override
  Widget build(BuildContext context) {
    final side = size * (avatar.bust ? 0.86 : 0.64);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [avatar.backdrop.light, avatar.backdrop.deep],
        ),
      ),
      child: Align(
        alignment: avatar.bust ? Alignment.bottomCenter : Alignment.center,
        child: Image(
          image: avatar.picture,
          width: side,
          height: side,
          fit: BoxFit.contain,
          alignment: avatar.bust ? Alignment.bottomCenter : Alignment.center,
          filterQuality: FilterQuality.medium,
          excludeFromSemantics: true,
        ),
      ),
    );
  }
}
