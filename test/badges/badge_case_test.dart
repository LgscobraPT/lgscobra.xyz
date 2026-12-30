import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/badges/badge_case.dart';
import 'package:plezy/badges/badge_kind.dart';
import 'package:plezy/badges/earned_badges.dart';
import 'package:plezy/services/storage_service.dart';

import '../test_helpers/prefs.dart';
import '../test_helpers/viewer_store.dart';

void main() {
  setUp(resetSharedPreferencesForTest);

  Future<BadgeCase> open(MemoryViewerStore? store, {String profileId = 'viewer-1'}) async =>
      BadgeCase(profileId: profileId, prefs: (await StorageService.getInstance()).prefs, store: () => store);

  test('every badge has a picture and an id of its own', () {
    for (final kind in BadgeKind.values) {
      expect(File(kind.picture).existsSync(), isTrue, reason: kind.picture);
      expect(BadgeKind.of(kind.id), kind);
    }
  });

  test('a badge is kept on the device, and told about once', () async {
    final first = await open(null);
    first.award(BadgeKind.nightOwl, at: DateTime(2026, 3, 7, 3), title: 'Film');
    first.award(BadgeKind.nightOwl, title: 'Another');
    expect(first.untold, [BadgeKind.nightOwl]);
    first.dispose();

    final again = await open(null);
    expect(again.earned[BadgeKind.nightOwl]!.title, 'Film');
    expect(again.earned[BadgeKind.nightOwl]!.at, DateTime(2026, 3, 7, 3));
    expect(again.untold, [BadgeKind.nightOwl]);
    again.told();
    again.dispose();
    expect((await open(null)).untold, isEmpty);
    expect((await open(null, profileId: 'viewer-2')).earned.isEmpty, isTrue);
  });

  test('a badge follows the profile, and is no news on the other device', () async {
    final store = MemoryViewerStore();
    final phone = await open(store);
    phone
      ..award(BadgeKind.nightOwl, at: DateTime(2026, 3, 7), title: 'Film')
      ..count(BadgeKind.yesOrNo, by: 40);
    expect(await phone.sync(), isTrue);

    resetSharedPreferencesForTest();
    final computer = await open(store);
    computer
      ..award(BadgeKind.earlyBird)
      ..award(BadgeKind.nightOwl, at: DateTime(2026, 5, 1), title: 'Later')
      ..told();
    await computer.sync();
    expect(computer.has(BadgeKind.earlyBird), isTrue);
    expect(computer.earned[BadgeKind.nightOwl]!.title, 'Film');
    expect(computer.countOf(BadgeKind.yesOrNo), 40);
    expect(computer.untold, isEmpty);

    await phone.sync();
    expect(phone.has(BadgeKind.earlyBird), isTrue);
    expect(phone.untold, [BadgeKind.nightOwl]);
    final writes = store.writes;
    await phone.sync();
    await computer.sync();
    expect(store.writes, writes);
  });

  test('a badge of a newer version is not lost', () async {
    final store = MemoryViewerStore()
      ..rows[BadgeCase.rowIdFor('viewer-1')] = {'badges': '{"from-the-future":[5,"Film"],"night-owl":[7]}'};
    final badges = await open(store);
    badges.award(BadgeKind.earlyBird);
    await badges.sync();
    expect([for (final badge in badges.earned.all) badge.kind], [BadgeKind.earlyBird, BadgeKind.nightOwl]);
    expect(store.rows[BadgeCase.rowIdFor('viewer-1')]!['badges'], contains('"from-the-future":[5,"Film"]'));
  });

  test('without the server it waits', () async {
    final badges = await open(MemoryViewerStore(broken: true));
    badges.award(BadgeKind.nightOwl);
    expect(await badges.sync(), isFalse);
    expect(badges.has(BadgeKind.nightOwl), isTrue);
    badges.dispose();
  });

  test('counting ends in a badge', () async {
    final badges = await open(null);
    badges.count(BadgeKind.makeAWish, by: 9);
    badges.count(BadgeKind.makeAWish, by: -1);
    expect(badges.countOf(BadgeKind.makeAWish), 8);
    expect(badges.has(BadgeKind.makeAWish), isFalse);
    badges.count(BadgeKind.makeAWish, by: 2);
    expect(badges.has(BadgeKind.makeAWish), isTrue);
  });

  test('answers from before go to the first profile on the device', () async {
    final first = await open(null);
    first.countEarlierAnswers(180);
    expect(first.has(BadgeKind.yesOrNo), isTrue);
    final second = await open(null, profileId: 'viewer-2');
    second.countEarlierAnswers(180);
    expect(second.has(BadgeKind.yesOrNo), isFalse);
    expect(second.countOf(BadgeKind.yesOrNo), 0);
  });

  test('forgetting takes everything', () async {
    final prefs = (await StorageService.getInstance()).prefs;
    (await open(null)).award(BadgeKind.nightOwl);
    await BadgeCase.forgetAll(prefs);
    expect((await open(null)).earned.isEmpty, isTrue);
  });

  test('what cannot be read is no badge', () {
    expect(EarnedBadges.decode(null).isEmpty, isTrue);
    expect(EarnedBadges.decode('nonsense').isEmpty, isTrue);
    expect(EarnedBadges.decode('[1]').isEmpty, isTrue);
    expect(EarnedBadges.decode('{"night-owl":"x","early-bird":[1,2],"nobody":[3]}').length, 1);
  });
}
