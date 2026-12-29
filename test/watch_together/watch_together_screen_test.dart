import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openwatchparty/openwatchparty.dart' as owp;
import 'package:plezy/focus/focusable_button.dart';
import 'package:plezy/focus/key_event_utils.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/watch_together/models/watch_copy.dart';
import 'package:plezy/watch_together/models/watch_notice.dart';
import 'package:plezy/watch_together/providers/watch_together_provider.dart';
import 'package:plezy/watch_together/screens/watch_together_screen.dart';
import 'package:plezy/watch_together/services/recent_rooms_service.dart';
import 'package:plezy/watch_together/services/watch_party_relays.dart';
import 'package:plezy/watch_together/widgets/cinema_seats.dart';
import 'package:plezy/watch_together/widgets/room_code_field.dart';
import 'package:plezy/watch_together/widgets/room_remote.dart';
import 'package:plezy/watch_together/widgets/watch_labels.dart';
import 'package:plezy/watch_together/widgets/watch_panel.dart';
import 'package:plezy/watch_together/widgets/watch_room_sections.dart';

import '../test_helpers/fake_owp_relay.dart';
import '../test_helpers/fake_vote_board.dart';
import '../test_helpers/library_lookup.dart';
import '../test_helpers/prefs.dart';
import '../test_helpers/watch_room_harness.dart';

void _screenTest(String description, Future<void> Function(WidgetTester tester, WatchRoomHarness world) body) {
  testWidgets(description, (tester) async {
    final world = WatchRoomHarness(tester);
    try {
      await body(tester, world);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await world.close();
    }
  });
}

/// Pushes the Watch Together screen for [provider] over a home page, with a
/// tap.
Future<void> _openScreen(WidgetTester tester, WatchTogetherProvider provider, {String? joinCode}) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(
    watchTestApp(
      provider,
      home: WatchTestLauncher(screen: WatchTogetherScreen(joinCode: joinCode)),
    ),
  );
  await tester.tap(find.text(WatchTestLauncher.label));
  await settleWatchFrames(tester);
}

/// Opens the screen as a keyboard or remote user does: an arrow starts the
/// focus session on the home page, Enter opens the screen.
Future<void> _openScreenWithKeys(WidgetTester tester, WatchTogetherProvider provider) async {
  await tester.pumpWidget(watchTestApp(provider, home: const WatchTestLauncher(screen: WatchTogetherScreen())));
  await pressWatchKey(tester, LogicalKeyboardKey.arrowDown);
  await pressWatchKey(tester, LogicalKeyboardKey.enter);
  expect(find.byType(WatchTogetherScreen), findsOneWidget);
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await settleWatchFrames(tester);
}

bool _enabled(WidgetTester tester, String label) =>
    tester
        .widget<FocusableButton>(find.ancestor(of: find.text(label), matching: find.byType(FocusableButton)).first)
        .onPressed !=
    null;

/// The room code as the page shows it, one symbol to a box.
Finder _code(String symbols) => find.byWidgetPredicate((w) => w is RoomCodeBoxes && w.symbols == symbols);

final _hostMark = find.byKey(const ValueKey('host'));

bool _switchOn(WidgetTester tester, String title) =>
    tester.widget<SwitchListTile>(find.widgetWithText(SwitchListTile, title)).value;

Finder _row(String name) => find.widgetWithText(CinemaSeat, name);

owp.Participant _seenBy(WatchTogetherProvider viewer, WatchTogetherProvider who) =>
    viewer.participants.firstWhere((p) => p.peerId == who.myPeerId);

List<RecentRoom> _recentRooms(String profileId, [String? relay]) =>
    RecentRoomsService.getRecentRooms(profileId: profileId, relayScope: relayScopeOf(relay));

void main() {
  setUp(() async {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    await SettingsService.getInstance();
    LocaleSettings.setLocaleSync(AppLocale.en);
    PlatformDetector.debugSetIsDesktopOSOverride(false);
    TvDetectionService.debugSetAppleTVOverride(false);
  });

  tearDown(() {
    PlatformDetector.debugSetIsDesktopOSOverride(null);
    TvDetectionService.debugSetAppleTVOverride(null);
    BackKeyCoordinator.clear();
  });

  group('movie night', () {
    const alien = 'a0000000000000000000000000000001';
    const brazil = 'a0000000000000000000000000000002';
    final titles = [watchMovie(id: alien), watchMovie(id: brazil, title: 'Brazil', year: 1985)];

    _screenTest('the host opens a vote, counts it and has the winner ready to start', (tester, world) async {
      final server = FakeVoteServer(titles: titles);
      final host = world.host(voteServer: server.device('anna'));
      final guest = world.member('Ben', voteServer: server.device('ben'));
      await world.together(host, [guest]);
      await _openScreen(tester, host);

      await _tap(tester, find.text(t.watchTogether.vote.start));
      expect(find.text(t.watchTogether.vote.title), findsOneWidget);
      expect(_enabled(tester, t.watchTogether.vote.decide), isFalse, reason: 'there is nothing to count');

      host.movieNight.suggest(titles.first);
      await world.until(() => guest.movieNight.ballot.isNotEmpty, 'the guest sees the title');
      guest.movieNight.suggest(titles.last);
      await world.until(() => host.movieNight.ballot.length == 2, 'the host sees both titles');
      await settleWatchFrames(tester);

      // The host agrees with the guest.
      await _tap(tester, find.text('Brazil'));
      expect(find.text(t.watchTogether.vote.progress(count: 2, total: 2)), findsOneWidget);
      await _tap(tester, find.text(t.watchTogether.vote.decide));
      expect(find.text(t.watchTogether.vote.winner), findsOneWidget);
      expect(find.text(t.watchTogether.startForEveryone), findsOneWidget);
      expect(host.plannedTitle?.id, brazil);

      await world.hostPlays(host, watchMovie(id: 'film', title: 'Brazil'));
      await world.until(() => server.notes.isEmpty, 'the vote is over');
      await settleWatchFrames(tester);
      expect(find.text(t.watchTogether.vote.winner), findsNothing);
    });

    _screenTest('someone whose app closed is not waited for', (tester, world) async {
      final server = FakeVoteServer(titles: titles);
      final host = world.host(voteServer: server.device('anna'));
      final guest = world.guest();
      await world.together(host, [guest]);
      await _openScreen(tester, host);
      await world.settle(host.movieNight.start());
      host.movieNight.suggest(titles.first);
      await settleWatchFrames(tester);
      expect(find.text(t.watchTogether.vote.progress(count: 1, total: 2)), findsOneWidget);

      world.relay.drop(guest.myPeerId!);
      await world.until(() => !_seenBy(host, guest).connected, 'the host sees the drop');
      await tester.pump();
      expect(find.text(t.watchTogether.vote.progress(count: 1, total: 1)), findsOneWidget);
    });

    _screenTest('a guest is told of the vote, votes by key, and sees who won', (tester, world) async {
      final server = FakeVoteServer(titles: titles);
      final host = world.member('Anna', voteServer: server.device('anna'));
      final guest = world.member('Ben', voteServer: server.device('ben'));
      await world.together(host, [guest]);
      await _openScreen(tester, guest);
      expect(find.text(t.watchTogether.vote.start), findsNothing, reason: 'only the host opens a vote');

      final notices = recordWatchNotices(guest);
      await world.settle(host.movieNight.start());
      host.movieNight.suggest(titles.first);
      await world.until(() => guest.movieNight.ballot.firstOrNull?.item != null, 'the guest sees the title');
      await settleWatchFrames(tester);
      expect(notices, contains(isA<VoteOpenedNotice>()));
      expect(find.text(t.watchTogether.vote.decide), findsNothing);
      expect(find.text(t.watchTogether.vote.suggestedBy(name: 'Anna')), findsOneWidget);

      // Left from the options beside the vote, then down to the ballot.
      await pressWatchKey(tester, LogicalKeyboardKey.arrowLeft);
      for (var i = 0; i < 3 && !watchFocusIsOn('Alien'); i++) {
        await pressWatchKey(tester, LogicalKeyboardKey.arrowDown);
      }
      expectWatchFocus('Alien');
      await pressWatchKey(tester, LogicalKeyboardKey.enter);
      expect(guest.movieNight.voted, hasLength(2));

      await world.until(() => host.movieNight.voted.length == 2, 'the host has the vote');
      host.decideVote();
      await world.until(() => guest.movieNight.isDecided, 'the guest hears of it');
      await settleWatchFrames(tester);
      expect(find.text(t.watchTogether.vote.waitingForHost(name: 'Anna')), findsOneWidget);
      expect(find.text(t.watchTogether.startForEveryone), findsNothing);
    });

    _screenTest('without a server to vote on, nothing offers it', (tester, world) async {
      final host = world.host();
      await world.settle(host.createRoom());
      await _openScreen(tester, host);
      expect(find.text(t.watchTogether.vote.start), findsNothing);
    });
  });

  group('out of a room', () {
    _screenTest('Create Room makes the user host of a new room, shown by its K7M-Q2X code', (tester, world) async {
      final host = world.host(profileId: 'p1');
      await _openScreen(tester, host);
      expect(find.text(t.watchTogether.relayPublic), findsOneWidget);

      await _tap(tester, find.text(t.watchTogether.createRoom));
      await world.until(() => host.isConnected, 'the room exists');
      await tester.pump();

      expect(world.relay.sent('create'), hasLength(1));
      expect(_code('K7MQ2X'), findsOneWidget);
      expect(find.textContaining(t.watchTogether.youAreHost), findsOneWidget);
      final me = _row(t.watchTogether.nameYou(name: 'Anna'));
      expect(me, findsOneWidget);
      expect(find.descendant(of: me, matching: _hostMark), findsOneWidget);
      expect(find.text(t.watchTogether.roomSettings), findsOneWidget);
      expect(find.text(t.watchTogether.nothingPlayingHost), findsOneWidget);
      expect(find.text(t.watchTogether.endRoom), findsOneWidget);
      await world.until(() => _recentRooms('p1').isNotEmpty, 'the room is remembered');
      expect(_recentRooms('p1').map((r) => r.code), [FakeOwpRelay.code]);
    });

    _screenTest('a create the relay refuses says why in the lobby, and Create Room works again', (tester, world) async {
      final other = world.host(name: 'Cleo');
      await world.settle(other.createRoom());
      final host = world.host();
      await _openScreen(tester, host);

      await _tap(tester, find.text(t.watchTogether.createRoom));
      await world.until(
        () => find.text(t.watchTogether.errors.rateLimited).evaluate().isNotEmpty,
        'the lobby says why',
      );
      expect(host.isInSession, isFalse);
      expect(_enabled(tester, t.watchTogether.createRoom), isTrue);
      expect(_enabled(tester, t.watchTogether.joinRoom), isTrue);

      other.leave();
      await world.until(() => world.relay.peerIds.isEmpty, 'the other room is gone');
      await _tap(tester, find.text(t.watchTogether.createRoom));
      await world.until(() => host.isConnected, 'the room exists');
      await tester.pump();
      expect(find.text(t.watchTogether.errors.rateLimited), findsNothing);
      expect(_code('K7MQ2X'), findsOneWidget);
    });

    _screenTest('a room opens with the title and the control chosen for it', (tester, world) async {
      final host = world.host();
      final film = watchMovie(id: 'alien');
      host.planTitle(film);
      await _openScreen(tester, host);
      expect(find.text(t.watchTogether.upNext), findsOneWidget);
      expect(find.text('Alien'), findsOneWidget);

      await _tap(tester, find.text(t.watchTogether.everyone));
      await _tap(tester, find.text(t.watchTogether.createRoom));
      await world.until(() => host.control == owp.Control.everyone, 'everyone may control the room');
      await settleWatchFrames(tester);
      expect(find.text(t.watchTogether.startForEveryone), findsOneWidget);
      expect(world.relay.sent('setMedia'), isEmpty, reason: 'nothing starts before the host says so');

      final copied = mockWatchClipboard();
      await _tap(tester, find.text(t.watchTogether.shareInvite));
      expect(copied.single, contains('Alien'));

      await world.hostPlays(host, film);
      await tester.pump();
      expect(host.plannedTitle, isNull, reason: 'it is on now');
    });

    _screenTest('a series is started from its own page, where the episode is chosen', (tester, world) async {
      final host = world.host();
      await world.settle(host.createRoom());
      host.planTitle(watchMovie(id: 'show', title: 'Severance', kind: MediaKind.show));
      await _openScreen(tester, host);
      expect(find.text(t.watchTogether.chooseEpisode), findsOneWidget);
      expect(find.text(t.watchTogether.startForEveryone), findsNothing);
    });

    _screenTest('an invite link goes straight into its room, or says why it cannot', (tester, world) async {
      final host = world.host();
      await world.settle(host.createRoom());
      final guest = world.guest();
      await _openScreen(tester, guest, joinCode: FakeOwpRelay.code);
      await world.until(() => guest.isConnected, 'the guest is in');
      await tester.pump();
      expect(_code(FakeOwpRelay.code), findsOneWidget);
      expect(host.participantCount, 2);

      final late = world.guest(name: 'Cleo');
      await _openScreen(tester, late, joinCode: 'ABC234');
      await world.until(() => !late.isInSession, 'the room is refused');
      await settleWatchFrames(tester);
      expect(find.text(watchErrorText(owp.ErrorCode.roomNotFound)), findsOneWidget);
    });

    _screenTest('recent rooms of this relay are listed; a tile joins its room, makes it again, or says why it cannot', (
      tester,
      world,
    ) async {
      await RecentRoomsService.addOrUpdateRoom('ABC234', profileId: 'p1', relayScope: relayScopeOf(null));
      await RecentRoomsService.renameRoom('ABC234', 'Movie night', profileId: 'p1', relayScope: relayScopeOf(null));
      await RecentRoomsService.addOrUpdateRoom(FakeOwpRelay.code, profileId: 'p1', relayScope: relayScopeOf(null));
      await RecentRoomsService.addOrUpdateRoom('XYZ789', profileId: 'p1', relayScope: relayScopeOf('https://r.test'));
      final host = world.host();
      await world.settle(host.createRoom());
      final guest = world.guest(profileId: 'p1');
      await _openScreen(tester, guest);

      expect(find.text(t.watchTogether.recentRooms), findsOneWidget);
      expect(find.text('K7M-Q2X'), findsOneWidget);
      expect(find.text('Movie night'), findsOneWidget);
      expect(find.text('ABC-234'), findsOneWidget, reason: 'a named room shows its code under the name');
      expect(find.text('XYZ-789'), findsNothing, reason: 'that room is on another relay');

      await _tap(tester, find.text('K7M-Q2X'));
      await world.until(() => guest.isConnected, 'the guest is in');
      await tester.pump();
      expect(find.textContaining(t.watchTogether.hostedBy(name: 'Anna')), findsOneWidget);
      expect(guest.isHost, isFalse, reason: 'the room exists, so the tile joins it');

      host.endRoom();
      await world.until(() => !guest.isInSession, 'the room is over');
      await settleWatchFrames(tester);
      await _tap(tester, find.text('Movie night'));
      await world.until(() => guest.isConnected, 'the room is made again');
      await tester.pump();
      expect((guest.roomCode, guest.isHost), ('ABC234', true));
      expect(world.relay.sent('join').last['create'], isTrue);

      guest.leave();
      await world.until(() => !guest.isInSession, 'the guest left');
      await settleWatchFrames(tester);
      world.relay.refuseJoins = owp.ErrorCode.relayFull;
      await _tap(tester, find.text('K7M-Q2X'));
      await world.until(() => find.text(t.watchTogether.errors.relayFull).evaluate().isNotEmpty, 'the lobby says why');
      expect(guest.isInSession, isFalse);
    });

    _screenTest('a recent room is renamed, unnamed and removed from its actions', (tester, world) async {
      await RecentRoomsService.addOrUpdateRoom(FakeOwpRelay.code, profileId: 'p1', relayScope: relayScopeOf(null));
      final guest = world.guest(profileId: 'p1');
      await _openScreen(tester, guest);

      Future<void> rename(String name) async {
        await _tap(tester, find.byTooltip(t.watchTogether.roomActions));
        await tester.tap(find.text(t.watchTogether.renameRoom));
        await settleWatchFrames(tester);
        await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), name);
        await tester.tap(find.text(t.common.save));
        await settleWatchFrames(tester);
      }

      await rename('  Friday  ');
      expect(find.text('Friday'), findsOneWidget);
      expect(find.text('K7M-Q2X'), findsOneWidget, reason: 'the code under the name');
      expect(_recentRooms('p1').single.name, 'Friday');

      await rename(' ');
      expect(find.text('Friday'), findsNothing);
      expect(find.text('K7M-Q2X'), findsOneWidget);
      expect(_recentRooms('p1').single.name, isNull);

      await _tap(tester, find.byTooltip(t.watchTogether.roomActions));
      await tester.tap(find.text(t.watchTogether.removeRoom));
      await settleWatchFrames(tester);
      expect(find.text('K7M-Q2X'), findsNothing);
      expect(find.text(t.watchTogether.recentRooms), findsNothing);
      expect(_recentRooms('p1'), isEmpty);
    });

    _screenTest('the lobby names the relay rooms use, and lists only that relay rooms', (tester, world) async {
      await RecentRoomsService.addOrUpdateRoom(FakeOwpRelay.code, profileId: 'p1', relayScope: relayScopeOf(null));
      await _openScreen(tester, world.guest(profileId: 'p1'));
      expect(find.text(t.watchTogether.relayPublic), findsOneWidget);
      expect(find.text('K7M-Q2X'), findsOneWidget);

      await _openScreen(tester, world.member('Ben', profileId: 'p1', relayBaseUrl: 'https://relay.example.com'));
      expect(find.text(t.watchTogether.relayCustom(url: 'https://relay.example.com')), findsOneWidget);
      expect(find.text(t.watchTogether.relayPublic), findsNothing);
      expect(find.text('K7M-Q2X'), findsNothing, reason: 'that code belongs to the public relays');
    });
  });

  group('in a room', () {
    _screenTest('Copy Code and Share Invite put the formatted code on the clipboard', (tester, world) async {
      final copied = mockWatchClipboard();
      final host = world.host();
      await world.settle(host.createRoom());
      await _openScreen(tester, host);

      await _tap(tester, find.text(t.watchTogether.copyCode));
      expect(copied, ['K7M-Q2X']);
      expect(find.text(t.watchTogether.codeCopied), findsOneWidget);

      await tester.pump(const Duration(seconds: 10));
      await settleWatchFrames(tester);
      await _tap(tester, find.text(t.watchTogether.shareInvite));
      expect(copied.last, roomInvite('K7M-Q2X'));
      expect(roomCodeIn(copied.last), 'K7MQ2X', reason: 'pasted whole, the invite still lets someone in');
      expect(find.text(t.watchTogether.inviteCopied), findsOneWidget);
    });

    _screenTest('participants: who hosts, who is you, and each one app, connection, player and match', (
      tester,
      world,
    ) async {
      final alien = watchMovie(id: 'alien');
      final host = world.host();
      final guest = world.guest(
        copies: () => [watchMovie(id: 'g-alien', serverId: watchGuestServerId, durationMs: 7020800, version: 'g-hd')],
      );
      final screen = WatchTestScreen(guest);
      await world.together(host, [guest]);
      await _openScreen(tester, host);

      final anna = _row(t.watchTogether.nameYou(name: 'Anna'));
      expect(find.descendant(of: anna, matching: _hostMark), findsOneWidget);
      expect(find.descendant(of: _row('Ben'), matching: _hostMark), findsNothing);
      expect(find.descendant(of: _row('Ben'), matching: find.text(t.watchTogether.inRoom)), findsOneWidget);

      await world.hostPlays(host, alien);
      await world.until(() => guest.isFollowing, 'the guest follows');
      await world.until(() => _seenBy(host, guest).match?.state == owp.MatchState.matched, 'the host sees the match');
      await world.until(() => host.room?.phase == owp.Phase.playing, 'the room plays');
      await tester.pump();
      expect(find.descendant(of: _row('Ben'), matching: find.text(t.watchTogether.watching)), findsOne);

      final guestPlayer = screen.players.single;
      guestPlayer.player.emitBuffering(true);
      guest.playerChanged(guestPlayer.adapter);
      await world.until(() => _seenBy(host, guest).player == owp.PlayerState.buffering, 'the host sees the buffering');
      await tester.pump();
      expect(
        find.descendant(of: _row('Ben'), matching: find.textContaining(t.watchTogether.playerBuffering)),
        findsOneWidget,
      );
    });

    _screenTest('host settings: who controls playback and the lock reach the room', (tester, world) async {
      final host = world.host();
      final guest = world.guest();
      await world.together(host, [guest]);
      await _openScreen(tester, host);
      bool everyone() => tester.widget<ControlChoice>(find.byType(ControlChoice)).everyone;
      expect(everyone(), isFalse);
      expect(find.textContaining(t.watchTogether.hostControlsPlayback), findsOneWidget);

      await _tap(tester, find.text(t.watchTogether.everyone));
      await world.until(() => guest.canControl, 'the guest controls playback');
      await tester.pump();
      expect(everyone(), isTrue);
      expect(find.textContaining(t.watchTogether.anyoneCanControl), findsOneWidget);

      await _tap(tester, find.text(t.watchTogether.lockRoom));
      await world.until(() => guest.isLocked, 'the guest sees the lock');
      await tester.pump();
      expect(_switchOn(tester, t.watchTogether.lockRoom), isTrue);
      expect(find.textContaining(t.watchTogether.roomLocked), findsOneWidget);

      await _tap(tester, find.text(t.watchTogether.lockRoom));
      await world.until(() => !guest.isLocked, 'the guest sees the unlock');
      await tester.pump();
      expect(find.textContaining(t.watchTogether.roomLocked), findsNothing);
    });

    _screenTest('Make host asks first, then hands the room over', (tester, world) async {
      final host = world.host();
      final guest = world.guest();
      await world.together(host, [guest]);
      await _openScreen(tester, host);

      await _tap(tester, _row('Ben'));
      expect(find.text(t.watchTogether.removeParticipant), findsOneWidget);
      await tester.tap(find.text(t.watchTogether.makeHost));
      await settleWatchFrames(tester);
      expect(find.text(t.watchTogether.makeHostQuestion), findsOneWidget);
      expect(find.text(t.watchTogether.makeHostConfirm(name: 'Ben')), findsOneWidget);

      await tester.tap(find.text(t.common.cancel));
      await settleWatchFrames(tester);
      expect(world.relay.sent('transferHost'), isEmpty);
      expect(find.text(t.watchTogether.makeHost), findsOneWidget, reason: 'the actions stay open');

      await tester.tap(find.text(t.watchTogether.makeHost));
      await settleWatchFrames(tester);
      await tester.tap(find.text(t.watchTogether.transfer));
      await world.until(() => guest.isHost && !host.isHost, 'Ben hosts');
      await settleWatchFrames(tester);

      expect(find.text(t.watchTogether.makeHost), findsNothing, reason: 'the actions closed');
      expect(find.textContaining(t.watchTogether.hostedBy(name: 'Ben')), findsOneWidget);
      expect(find.descendant(of: _row('Ben'), matching: _hostMark), findsOneWidget);
      expect(find.text(t.watchTogether.roomSettings), findsNothing);
      expect(find.text(t.watchTogether.endRoom), findsNothing);
      expect(tester.takeException(), isNull);
    });

    _screenTest('Remove asks first; the row goes once the relay drops the guest', (tester, world) async {
      final host = world.host();
      final guest = world.guest();
      await world.together(host, [guest]);
      await _openScreen(tester, host);

      await _tap(tester, _row('Ben'));
      await tester.tap(find.text(t.watchTogether.removeParticipant));
      await settleWatchFrames(tester);
      expect(find.text(t.watchTogether.removeParticipantQuestion(name: 'Ben')), findsOneWidget);
      await tester.tap(find.text(t.common.cancel));
      await settleWatchFrames(tester);
      expect(world.relay.sent('kick'), isEmpty);
      expect(_row('Ben'), findsOneWidget);

      await tester.tap(find.text(t.watchTogether.removeParticipant));
      await settleWatchFrames(tester);
      await tester.tap(find.text(t.watchTogether.remove));
      await world.until(() => host.participantCount == 1, 'the relay dropped the guest');
      await settleWatchFrames(tester);

      expect(_row('Ben'), findsNothing);
      expect(find.text(t.watchTogether.removeParticipant), findsNothing, reason: 'the actions closed');
      expect(guest.state.endReason, owp.EndReason.kicked);
      expect(host.isConnected, isTrue);
      expect(tester.takeException(), isNull);
    });

    _screenTest('Leave asks first; leaving shows the lobby and the others see the user go', (tester, world) async {
      final host = world.host();
      final guest = world.guest();
      await world.together(host, [guest]);
      await _openScreen(tester, guest);

      await _tap(tester, find.text(t.watchTogether.leaveRoom));
      expect(find.text(t.watchTogether.leaveRoomQuestion), findsOneWidget);
      await tester.tap(find.text(t.common.cancel));
      await settleWatchFrames(tester);
      expect(guest.isConnected, isTrue);
      expect(_code('K7MQ2X'), findsOneWidget);

      await _tap(tester, find.text(t.watchTogether.leaveRoom));
      await tester.tap(find.text(t.watchTogether.leave));
      await world.until(() => !guest.isInSession, 'the guest is out');
      await world.until(() => host.participantCount == 1, 'the host sees the guest go');
      await settleWatchFrames(tester);
      expect(guest.state.endReason, owp.EndReason.left);
      expect(find.text(t.watchTogether.createRoom), findsOneWidget);
      expect(_code('K7MQ2X'), findsNothing);
    });

    _screenTest('End asks first and ends the room for everyone', (tester, world) async {
      final host = world.host();
      final guest = world.guest();
      await world.together(host, [guest]);
      await _openScreen(tester, host);

      await _tap(tester, find.text(t.watchTogether.endRoom));
      expect(find.text(t.watchTogether.endRoomQuestion), findsOneWidget);
      await tester.tap(find.text(t.common.cancel));
      await settleWatchFrames(tester);
      expect(world.relay.sent('end'), isEmpty);

      await _tap(tester, find.text(t.watchTogether.endRoom));
      await tester.tap(find.text(t.watchTogether.end));
      await world.until(() => !host.isInSession && !guest.isInSession, 'the room is over');
      await settleWatchFrames(tester);
      expect(guest.state.endReason, owp.EndReason.ended);
      expect(find.text(t.watchTogether.createRoom), findsOneWidget);
    });

    _screenTest('the side safe area insets the screen once; its panels add none of it again', (tester, world) async {
      // An iPhone in landscape: 62 logical pixels on each side.
      final ratio = tester.view.devicePixelRatio;
      tester.view.padding = FakeViewPadding(left: 62 * ratio, right: 62 * ratio);
      addTearDown(tester.view.resetPadding);
      final host = world.host();
      final guest = world.guest();
      await world.together(host, [guest]);
      await _openScreen(tester, guest);

      final panel = find.byType(WatchPanel).first;
      final padding = MediaQuery.paddingOf(tester.element(panel));
      expect((padding.left, padding.right), (0.0, 0.0));
      expect(tester.getTopLeft(panel).dx, greaterThanOrEqualTo(62));
      expect(tester.getTopRight(panel).dx, lessThanOrEqualTo(tester.view.physicalSize.width / ratio - 62));
    });

    _screenTest('a guest sees who hosts, but no host settings, End Room or participant actions', (tester, world) async {
      final host = world.host();
      final guest = world.guest();
      await world.together(host, [guest]);
      await _openScreen(tester, guest);

      expect(find.textContaining(t.watchTogether.hostedBy(name: 'Anna')), findsOneWidget);
      expect(find.text(t.watchTogether.nothingPlayingGuest), findsOneWidget);
      expect(find.descendant(of: _row('Anna'), matching: _hostMark), findsOneWidget);
      expect(find.text(t.watchTogether.roomSettings), findsNothing);
      expect(find.text(t.watchTogether.endRoom), findsNothing);
      expect(find.text(t.watchTogether.leaveRoom), findsOneWidget);

      await _tap(tester, _row('Anna'));
      expect(find.text(t.watchTogether.makeHost), findsNothing);
      expect(find.text(t.watchTogether.removeParticipant), findsNothing);
    });

    _screenTest('the reconnecting banner shows while the connection is down', (tester, world) async {
      final host = world.host();
      final guest = world.guest();
      await world.together(host, [guest]);
      await _openScreen(tester, guest);
      expect(find.text(t.watchTogether.reconnecting), findsNothing);

      world.relay.drop(guest.myPeerId!);
      await world.until(() => guest.isReconnecting, 'the guest reconnects');
      await tester.pump();

      expect(find.text(t.watchTogether.reconnecting), findsOneWidget);
      expect(find.text(t.watchTogether.reconnectingDescription), findsOneWidget);
      expect(_code('K7MQ2X'), findsOneWidget, reason: 'the room stays on screen');
      await world.until(() => !_seenBy(host, guest).connected, 'the host sees the drop');
    });

    _screenTest('a host sees a dropped guest as disconnected', (tester, world) async {
      final host = world.host();
      final guest = world.guest();
      await world.together(host, [guest]);
      await _openScreen(tester, host);

      world.relay.drop(guest.myPeerId!);
      await world.until(() => !_seenBy(host, guest).connected, 'the host sees the drop');
      await tester.pump();
      expect(find.descendant(of: _row('Ben'), matching: find.text(t.watchTogether.disconnected)), findsOneWidget);
    });

    _screenTest('a video without catalogue identity is marked as not shareable; a movie is not', (tester, world) async {
      final host = world.host();
      await world.settle(host.createRoom());
      await _openScreen(tester, host);

      await world.hostPlays(host, watchMovie(id: 'alien'));
      await tester.pump();
      expect(find.text('Alien (1979)'), findsWidgets);
      expect(find.text(t.watchTogether.notShareable), findsNothing);

      await world.hostPlays(host, watchMovie(id: 'home', title: 'Birthday', kind: MediaKind.clip));
      await tester.pump();
      expect(host.media?.kind, owp.MediaKind.video);
      expect(find.text('Birthday'), findsWidgets);
      expect(find.text(t.watchTogether.notShareable), findsOneWidget);
    });

    _screenTest('the remote moves the room for whoever may control it, with no player open here', (
      tester,
      world,
    ) async {
      final host = world.host();
      final guest = world.guest(
        copies: () => [watchMovie(id: 'g-alien', serverId: watchGuestServerId, version: 'g-hd')],
      );
      // The film never opens on this device: it is only a remote.
      guest.navigatorOpener = (_) async => false;
      await world.together(host, [guest]);
      await world.hostPlays(host, watchMovie(id: 'alien'));
      await world.until(() => guest.hasMedia, 'the guest sees the film');
      await _openScreen(tester, guest);
      expect(find.byType(RoomRemote), findsOneWidget);
      expect(find.byTooltip(t.common.pause), findsNothing, reason: 'only the host controls the room');

      host.setControl(owp.Control.everyone);
      await world.until(() => guest.canUseRemote, 'the guest may control the room');
      await tester.pump();

      await _tap(tester, find.byTooltip(t.common.pause));
      await world.until(() => host.room?.phase == owp.Phase.paused, 'the room is paused');
      await tester.pump();
      expect(find.text(t.watchTogether.phasePaused), findsOneWidget);

      final before = guest.roomPosition!;
      await _tap(tester, find.byTooltip(t.videoControls.seekForwardButton(seconds: 10)));
      await world.until(() => host.roomPosition! > before, 'the room moved on');
      expect(host.roomPosition! - before, const Duration(seconds: 10));

      await _tap(tester, find.byTooltip(t.common.play));
      await world.until(() => host.room?.phase != owp.Phase.paused, 'the room goes on');
    });

    _screenTest('Join Current Playback opens the room file for a guest who is not watching it', (tester, world) async {
      final guestAlien = watchMovie(id: 'g-alien', serverId: watchGuestServerId, version: 'g-hd');
      final host = world.host();
      final guest = world.guest(copies: () => [guestAlien]);
      final screen = WatchTestScreen(guest);
      final opened = <WatchCopy>[];
      // The room's own open fails (the player could not start); the card
      // then opens it on request.
      guest.navigatorOpener = (copy) async {
        opened.add(copy);
        return opened.length > 1 && await screen.open(copy);
      };
      await world.together(host, [guest]);
      await _openScreen(tester, guest);

      await world.hostPlays(host, watchMovie(id: 'alien'));
      await world.until(() => guest.canJoinPlayback, 'the guest may join');
      await tester.pump();
      expect(opened, [watchCopyOf(guestAlien)]);
      expect(find.text(t.watchTogether.joinCurrentPlayback), findsOneWidget);

      await _tap(tester, find.text(t.watchTogether.joinCurrentPlayback));
      await world.until(() => guest.isFollowing, 'the guest follows');
      await tester.pump();
      expect(opened, [watchCopyOf(guestAlien), watchCopyOf(guestAlien)]);
      expect(find.text(t.watchTogether.joinCurrentPlayback), findsNothing);
    });

    _screenTest('a search that failed on a server says so, on the room and on the copies page, until searched again', (
      tester,
      world,
    ) async {
      final guestAlien = watchMovie(id: 'g-alien', serverId: watchGuestServerId, version: 'g-hd');
      var failing = true;
      final host = world.host();
      final guest = world.member(
        'Ben',
        findCopies: (query, {abort}) async => failing
            ? libraryLookupResult(const [], failed: {watchGuestServerId})
            : libraryLookupResult([guestAlien], succeeded: {watchGuestServerId}),
      );
      guest.navigatorOpener = (_) async => false;
      await world.together(host, [guest]);
      await _openScreen(tester, guest);

      await world.hostPlays(host, watchMovie(id: 'alien'));
      await world.until(() => guest.searchFailed, 'the search failed');
      await tester.pump();
      expect(find.text(t.watchTogether.notices.searchFailed), findsOneWidget);
      expect(find.text(t.watchTogether.unavailableTitle), findsNothing, reason: 'not found is not the same as absent');

      await _tap(tester, find.text(t.watchTogether.chooseCopy));
      expect(find.byType(WatchCandidatesPage), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(WatchCandidatesPage),
          matching: find.text(t.watchTogether.notices.searchFailed),
        ),
        findsOneWidget,
      );
      expect(find.text(t.watchTogether.noCandidates), findsNothing);

      failing = false;
      await _tap(tester, find.text(t.watchTogether.searchAgain).last);
      await world.until(() => guest.state.candidates.isNotEmpty, 'the copy is found');
      await tester.pump();
      expect(guest.searchFailed, isFalse);
      expect(find.text(t.watchTogether.notices.searchFailed), findsNothing);
    });
  });

  group('every size', () {
    const sizes = {
      'a small phone': Size(320, 568),
      'a phone': Size(360, 740),
      'a phone on its side': Size(740, 360),
      'an upright tablet': Size(820, 1180),
      'the smallest window': Size(480, 400),
      'a small window': Size(760, 560),
      'a full screen': Size(1920, 1080),
    };

    for (final MapEntry(key: name, value: size) in sizes.entries) {
      _screenTest('$name shows the lobby, the vote and the film with nothing cut off', (tester, world) async {
        tester.view
          ..devicePixelRatio = 1
          ..physicalSize = size;
        addTearDown(tester.view.reset);
        final films = [
          for (var i = 1; i <= 3; i++)
            watchMovie(id: 'a000000000000000000000000000000$i', title: 'A rather long title $i'),
        ];
        final host = world.host(voteServer: FakeVoteServer(titles: films).device('anna'));
        await _openScreen(tester, host);
        expect(tester.takeException(), isNull, reason: 'the lobby fits');

        await world.together(host, [for (var i = 0; i < 6; i++) world.guest(name: 'Bernadette $i')]);
        await _openScreen(tester, host);
        // Beside the screen where the page is wide, and under it otherwise.
        final beside = tester.getTopLeft(_code('K7MQ2X')).dy < tester.getTopLeft(find.byType(CinemaSeats)).dy;
        expect(beside, size.width > size.height && size.width >= 660);

        await world.settle(host.movieNight.start());
        films.forEach(host.movieNight.suggest);
        await settleWatchFrames(tester);
        expect(find.text(films.last.title!), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'the vote fits');

        await world.hostPlays(host, films.first);
        host.setControl(owp.Control.everyone);
        await settleWatchFrames(tester);
        expect(find.byTooltip(t.watchTogether.stopMedia), findsOneWidget);
        await _tap(tester, find.text(t.watchTogether.syncOffset));
        expect(find.text(t.watchTogether.offsetPlusSecond), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'the film fits');
      });
    }
  });

  group('keyboard and D-pad', () {
    _screenTest('the lobby focuses Create Room, arrows move between its buttons, Back leaves the screen', (
      tester,
      world,
    ) async {
      await _openScreenWithKeys(tester, world.guest());
      expectWatchFocus(t.watchTogether.createRoom);

      // The buttons of the code boxes beside it, then the boxes.
      await pressWatchKey(tester, LogicalKeyboardKey.arrowRight);
      expectWatchFocus(t.watchTogether.joinRoom);
      await pressWatchKey(tester, LogicalKeyboardKey.arrowRight);
      expectWatchFocus(t.watchTogether.paste);
      await pressWatchKey(tester, LogicalKeyboardKey.arrowUp);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'RoomCode');
      await pressWatchKey(tester, LogicalKeyboardKey.arrowDown);
      expectWatchFocus(t.watchTogether.joinRoom);
      await pressWatchKey(tester, LogicalKeyboardKey.arrowLeft);
      expectWatchFocus(t.watchTogether.createRoom);

      await pressWatchKey(tester, LogicalKeyboardKey.escape);
      expect(find.byType(WatchTogetherScreen), findsNothing);
      expect(find.text(WatchTestLauncher.label), findsOneWidget);
    });

    _screenTest('a room created with the keyboard focuses Share Invite; arrows reach every room control', (
      tester,
      world,
    ) async {
      final host = world.host();
      final guest = world.guest();
      await _openScreenWithKeys(tester, host);
      await pressWatchKey(tester, LogicalKeyboardKey.enter);
      await world.until(() => host.isConnected, 'the room exists');
      await world.together(host, [guest]);
      await settleWatchFrames(tester);
      expectWatchFocus(t.watchTogether.shareInvite);

      Future<void> press(LogicalKeyboardKey key, String expected) async {
        await pressWatchKey(tester, key);
        expectWatchFocus(expected);
      }

      await press(LogicalKeyboardKey.arrowRight, t.watchTogether.copyCode);
      await press(LogicalKeyboardKey.arrowLeft, t.watchTogether.shareInvite);
      // The screen beside the options, and the seats under it.
      await press(LogicalKeyboardKey.arrowLeft, t.watchTogether.chooseTitle);
      await press(LogicalKeyboardKey.arrowDown, 'Ben');
      await press(LogicalKeyboardKey.arrowUp, t.watchTogether.chooseTitle);
      await press(LogicalKeyboardKey.arrowRight, t.watchTogether.shareInvite);
      await press(LogicalKeyboardKey.arrowDown, t.watchTogether.onlyMe);
      await press(LogicalKeyboardKey.arrowRight, t.watchTogether.everyone);
      await press(LogicalKeyboardKey.arrowDown, t.watchTogether.lockRoom);
      await press(LogicalKeyboardKey.arrowDown, t.watchTogether.leaveRoom);
      await press(LogicalKeyboardKey.arrowRight, t.watchTogether.endRoom);
      await press(LogicalKeyboardKey.arrowLeft, t.watchTogether.leaveRoom);
      await press(LogicalKeyboardKey.arrowUp, t.watchTogether.lockRoom);

      // Select toggles a setting.
      await press(LogicalKeyboardKey.enter, t.watchTogether.lockRoom);
      await world.until(() => guest.isLocked, 'the room is locked');
    });

    _screenTest('Back closes a confirmation, then the participant actions, and only then the screen', (
      tester,
      world,
    ) async {
      final host = world.host();
      final guest = world.guest();
      await world.together(host, [guest]);
      await _openScreenWithKeys(tester, host);
      expectWatchFocus(t.watchTogether.shareInvite);

      await pressWatchKey(tester, LogicalKeyboardKey.arrowLeft);
      await pressWatchKey(tester, LogicalKeyboardKey.arrowDown);
      expectWatchFocus('Ben');
      await pressWatchKey(tester, LogicalKeyboardKey.enter);
      expectWatchFocus(t.watchTogether.makeHost);
      await pressWatchKey(tester, LogicalKeyboardKey.arrowDown);
      expectWatchFocus(t.watchTogether.removeParticipant);
      await pressWatchKey(tester, LogicalKeyboardKey.enter);
      expect(find.text(t.watchTogether.removeParticipantQuestion(name: 'Ben')), findsOneWidget);
      expectWatchFocus(t.common.cancel);

      // A remote's Back.
      await pressWatchKey(tester, LogicalKeyboardKey.gameButtonB);
      expect(find.text(t.watchTogether.removeParticipantQuestion(name: 'Ben')), findsNothing);
      expect(find.text(t.watchTogether.removeParticipant), findsOneWidget, reason: 'the actions stay open');
      expectWatchFocus(t.watchTogether.removeParticipant);

      await pressWatchKey(tester, LogicalKeyboardKey.gameButtonB);
      expect(find.text(t.watchTogether.removeParticipant), findsNothing);
      expect(find.byType(WatchTogetherScreen), findsOneWidget);
      expectWatchFocus('Ben');

      await pressWatchKey(tester, LogicalKeyboardKey.gameButtonB);
      expect(find.byType(WatchTogetherScreen), findsNothing);
      expect(world.relay.sent('kick'), isEmpty);
      expect(host.isConnected, isTrue, reason: 'leaving the screen keeps the room');
    });

    _screenTest('system Back closes a dialog, then a sheet, and only then the screen', (tester, world) async {
      final host = world.host();
      final guest = world.guest();
      await world.together(host, [guest]);
      await _openScreen(tester, host);

      await _tap(tester, find.text(t.watchTogether.leaveRoom));
      expect(find.text(t.watchTogether.leaveRoomQuestion), findsOneWidget);
      await tester.binding.handlePopRoute();
      await settleWatchFrames(tester);
      expect(find.text(t.watchTogether.leaveRoomQuestion), findsNothing);
      expect(find.byType(WatchTogetherScreen), findsOneWidget);

      await _tap(tester, _row('Ben'));
      expect(find.text(t.watchTogether.makeHost), findsOneWidget);
      await tester.binding.handlePopRoute();
      await settleWatchFrames(tester);
      expect(find.text(t.watchTogether.makeHost), findsNothing);
      expect(find.byType(WatchTogetherScreen), findsOneWidget);

      await tester.binding.handlePopRoute();
      await settleWatchFrames(tester);
      expect(find.byType(WatchTogetherScreen), findsNothing);
      expect(host.isConnected, isTrue);
      expect(world.relay.sent('leave'), isEmpty);
    });
  });
}
