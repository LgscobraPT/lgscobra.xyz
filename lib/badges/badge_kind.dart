/// Everything a badge can be earned for.
///
/// The ids are kept on people's accounts: one that has been released keeps its
/// name. The pictures are drawn by scripts/codegen/draw_badges.py.
enum BadgeKind {
  yesOrNo('yes-or-no', rare: true, goal: 100),
  seasonInADay('season-in-a-day', rare: true),
  tripleBill('triple-bill'),
  nightOwl('night-owl'),
  earlyBird('early-bird'),
  lightsOn('lights-on'),
  ironBladder('iron-bladder', rare: true),
  olderThanTv('older-than-tv'),
  eatsAnything('eats-anything', goal: 15),
  popcornForDinner('popcorn-for-dinner', rare: true, goal: 100),
  nowWhat('now-what', rare: true),
  makeAWish('make-a-wish', rare: true, goal: 10),
  inGoodCompany('in-good-company'),
  likeSardines('like-sardines', rare: true),
  toldYouSo('told-you-so'),
  finishItTomorrow('finish-it-tomorrow', secret: true, goal: 10),
  theUsual('the-usual', secret: true, goal: 10),
  hidingFromTheFamily('hiding-from-the-family', secret: true);

  const BadgeKind(this.id, {this.rare = false, this.secret = false, this.goal});

  final String id;

  /// Made of gold.
  final bool rare;

  /// Says nothing about itself until it is earned.
  final bool secret;

  /// How many times it takes, for those that are counted.
  final int? goal;

  String get picture => 'assets/badges/$id.svg';

  static final Map<String, BadgeKind> _byId = {for (final kind in values) kind.id: kind};

  /// Null for one this version does not know.
  static BadgeKind? of(String id) => _byId[id];
}
