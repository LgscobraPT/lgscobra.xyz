import 'package:intl/intl.dart';

import '../i18n/app_locale_utils.dart';
import '../i18n/strings.g.dart';
import 'badge_kind.dart';
import 'earned_badges.dart';

/// What a badge is called and what it is for.
({String name, String how}) badgeWords(BadgeKind kind) => switch (kind) {
  BadgeKind.yesOrNo => (name: t.badges.yesOrNo.name, how: t.badges.yesOrNo.how),
  BadgeKind.seasonInADay => (name: t.badges.seasonInADay.name, how: t.badges.seasonInADay.how),
  BadgeKind.tripleBill => (name: t.badges.tripleBill.name, how: t.badges.tripleBill.how),
  BadgeKind.nightOwl => (name: t.badges.nightOwl.name, how: t.badges.nightOwl.how),
  BadgeKind.earlyBird => (name: t.badges.earlyBird.name, how: t.badges.earlyBird.how),
  BadgeKind.lightsOn => (name: t.badges.lightsOn.name, how: t.badges.lightsOn.how),
  BadgeKind.ironBladder => (name: t.badges.ironBladder.name, how: t.badges.ironBladder.how),
  BadgeKind.olderThanTv => (name: t.badges.olderThanTv.name, how: t.badges.olderThanTv.how),
  BadgeKind.eatsAnything => (name: t.badges.eatsAnything.name, how: t.badges.eatsAnything.how),
  BadgeKind.popcornForDinner => (name: t.badges.popcornForDinner.name, how: t.badges.popcornForDinner.how),
  BadgeKind.nowWhat => (name: t.badges.nowWhat.name, how: t.badges.nowWhat.how),
  BadgeKind.makeAWish => (name: t.badges.makeAWish.name, how: t.badges.makeAWish.how),
  BadgeKind.inGoodCompany => (name: t.badges.inGoodCompany.name, how: t.badges.inGoodCompany.how),
  BadgeKind.likeSardines => (name: t.badges.likeSardines.name, how: t.badges.likeSardines.how),
  BadgeKind.toldYouSo => (name: t.badges.toldYouSo.name, how: t.badges.toldYouSo.how),
  BadgeKind.finishItTomorrow => (name: t.badges.finishItTomorrow.name, how: t.badges.finishItTomorrow.how),
  BadgeKind.theUsual => (name: t.badges.theUsual.name, how: t.badges.theUsual.how),
  BadgeKind.hidingFromTheFamily => (name: t.badges.hidingFromTheFamily.name, how: t.badges.hidingFromTheFamily.how),
};

/// The same, for someone who may not have it: a secret one gives nothing away.
({String name, String how}) badgeWordsFor(BadgeKind kind, {required bool earned}) =>
    earned || !kind.secret ? badgeWords(kind) : (name: t.badges.secret, how: t.badges.secretHint);

/// When it was earned, and with what.
String badgeStory(EarnedBadge badge) {
  final date = DateFormat.yMMMMd(LocaleSettings.currentLocale.intlLocaleName).format(badge.at);
  final title = badge.title;
  return title == null ? t.badges.earned(date: date) : t.badges.earnedWith(date: date, title: title);
}
