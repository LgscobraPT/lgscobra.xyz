import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/badges/badge_case.dart';
import 'package:plezy/badges/badge_kind.dart';
import 'package:plezy/badges/badge_watcher.dart';
import 'package:plezy/providers/multi_server_provider.dart';
import 'package:plezy/services/multi_server_manager.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/services/storage_service.dart';
import 'package:plezy/watch_together/providers/watch_together_provider.dart';
import 'package:plezy/watch_together/services/movie_night.dart';
import 'package:plezy/watchlist/request_desk.dart';
import 'package:provider/provider.dart';

import '../test_helpers/prefs.dart';

class _Vote implements MovieNight {
  VoteTitle? chosen;
  bool mine = false;

  @override
  Set<String> voted = {};

  @override
  bool get isDecided => chosen != null;

  @override
  VoteTitle? get winner => chosen;

  @override
  bool suggested(VoteTitle title) => mine;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Room extends ChangeNotifier implements WatchTogetherProvider {
  @override
  final _Vote movieNight = _Vote();

  @override
  int participantCount = 0;

  @override
  bool hasMedia = false;

  @override
  Null get media => null;

  void change(void Function() how) {
    how();
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Desk extends ChangeNotifier implements RequestDesk {
  @override
  int asked = 3;

  void more(int times) {
    asked += times;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoServers extends ChangeNotifier implements MultiServerProvider {
  @override
  final MultiServerManager serverManager = _NoManager();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoManager implements MultiServerManager {
  @override
  Map<String, Never> get visibleOnlineClients => const {};

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late BadgeCase badges;
  late _Room room;
  late _Desk desk;

  setUp(() async {
    resetSharedPreferencesForTest();
    await SettingsService.getInstance();
    badges = BadgeCase(profileId: 'viewer-1', prefs: (await StorageService.getInstance()).prefs, store: () => null);
    room = _Room();
    desk = _Desk();
  });

  Future<void> pump(WidgetTester tester) => tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<BadgeCase>(create: (_) => badges),
        ChangeNotifierProvider<WatchTogetherProvider>(create: (_) => room),
        ChangeNotifierProvider<RequestDesk>(create: (_) => desk),
        ChangeNotifierProvider<MultiServerProvider>(create: (_) => _NoServers()),
      ],
      child: const BadgeWatcher(child: SizedBox()),
    ),
  );

  Future<void> leave(WidgetTester tester) => tester.pumpWidget(const SizedBox());

  testWidgets('watching together counts once it has lasted', (tester) async {
    await pump(tester);
    room.change(() => room.participantCount = 4);
    await tester.pump(const Duration(minutes: 20));
    expect(badges.has(BadgeKind.inGoodCompany), isFalse, reason: 'nothing is on');

    room.change(() => room.hasMedia = true);
    await tester.pump(const Duration(minutes: 6));
    room.change(() => room.participantCount = 1);
    await tester.pump(const Duration(minutes: 6));
    room.change(() => room.participantCount = 2);
    await tester.pump(const Duration(minutes: 6));
    expect(badges.has(BadgeKind.inGoodCompany), isFalse, reason: 'they were alone in between');

    await tester.pump(const Duration(minutes: 5));
    expect(badges.has(BadgeKind.inGoodCompany), isTrue);
    expect(badges.has(BadgeKind.likeSardines), isFalse);

    room.change(() => room.participantCount = 5);
    await tester.pump(const Duration(minutes: 11));
    expect(badges.has(BadgeKind.likeSardines), isTrue);
    await leave(tester);
  });

  testWidgets('a vote is won with an own suggestion others had a say in', (tester) async {
    await pump(tester);
    const title = VoteTitle(itemId: 'a', item: null, suggestedBy: ['me'], voters: ['me']);
    room.change(
      () => room.movieNight
        ..chosen = title
        ..mine = true
        ..voted = {'me'},
    );
    expect(badges.has(BadgeKind.toldYouSo), isFalse, reason: 'nobody else voted');
    room.change(
      () => room.movieNight
        ..mine = false
        ..voted = {'me', 'you'},
    );
    expect(badges.has(BadgeKind.toldYouSo), isFalse, reason: 'it was the idea of someone else');
    room.change(() => room.movieNight.mine = true);
    expect(badges.has(BadgeKind.toldYouSo), isTrue);
    await leave(tester);
  });

  testWidgets('counts what is requested from now on', (tester) async {
    await pump(tester);
    desk.more(1);
    expect(badges.countOf(BadgeKind.makeAWish), 1);
    desk.more(8);
    expect(badges.has(BadgeKind.makeAWish), isFalse);
    desk.more(1);
    expect(badges.has(BadgeKind.makeAWish), isTrue);
    await leave(tester);
    await tester.pump(const Duration(seconds: 6));
  });
}
