import 'dart:async';

import 'package:clock/clock.dart';
import 'package:dart_discord_presence/dart_discord_presence.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:plezy/app_config.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/services/discord_rpc_service.dart';

import '../test_helpers/discord_rpc_fakes.dart';
import '../test_helpers/media_items.dart';

void main() {
  setUpAll(() => initializeDateFormatting('en'));

  group('discordPictureUrl', () {
    test('asks the public address and never carries the token', () {
      expect(
        discordPictureUrl('http://192.168.1.5:8096/Items/abc123/Images/Primary?tag=t1&api_key=secret'),
        'https://lgscobra.xyz/streaming/Items/abc123/Images/Primary?maxHeight=768&quality=85&format=Jpg',
      );
    });

    test('leaves out pictures that are not the server\'s', () {
      expect(discordPictureUrl(null), isNull);
      expect(discordPictureUrl('https://example.com/poster.jpg?token=secret'), isNull);
    });
  });

  group('DiscordRPCService reconnect lifecycle', () {
    List<FakeDiscordRPC> clients = [];
    // When set, the next client the factory builds awaits this before its
    // initialize completes, letting tests hold an initialize in flight.
    Completer<void>? nextInitializeGate;
    DiscordRPCService service() {
      clients = [];
      nextInitializeGate = null;
      return DiscordRPCService.forTesting(
        rpcFactory: () {
          final client = FakeDiscordRPC()..initializeGate = nextInitializeGate;
          nextInitializeGate = null;
          clients.add(client);
          return client;
        },
      );
    }

    test('a disconnect tears down the client so the reconnect timer builds a fresh one', () {
      fakeAsync((async) {
        final rpcService = service();

        unawaited(rpcService.setEnabled(true));
        async.flushMicrotasks();
        expect(clients, hasLength(1));
        expect(clients.first.initializeCalls, 1);

        clients.first.emitReady();
        async.elapse(const Duration(milliseconds: 200)); // onReady stabilization delay

        clients.first.emitDisconnected();
        async.flushMicrotasks();

        // The dead client must be disposed immediately: a disposed DiscordRPC
        // rejects re-initialization, so leaving it wired dead-ends recovery.
        expect(clients.first.disposeCalls, 1);

        // Regression: _rpc used to stay non-null after a disconnect, making
        // the timer's _connect a no-op and killing presence for the rest of
        // the app session.
        async.elapse(const Duration(seconds: 30));
        expect(clients, hasLength(2));
        expect(clients[1].initializeCalls, 1);

        unawaited(rpcService.dispose());
        async.flushMicrotasks();
        expect(clients[1].disposeCalls, 1);
      });
    });

    test('disabling after a disconnect prevents the reconnect', () {
      fakeAsync((async) {
        final rpcService = service();

        unawaited(rpcService.setEnabled(true));
        async.flushMicrotasks();
        clients.first.emitDisconnected();
        async.flushMicrotasks();

        unawaited(rpcService.setEnabled(false));
        async.flushMicrotasks();

        async.elapse(const Duration(seconds: 30));
        expect(clients, hasLength(1), reason: 'disable must cancel the armed reconnect timer');
      });
    });

    test('a stale initialize failure must not tear down the replacement client', () {
      fakeAsync((async) {
        final rpcService = service();
        final gateA = Completer<void>();
        nextInitializeGate = gateA;

        // Client A's initialize is held in flight.
        unawaited(rpcService.setEnabled(true));
        async.flushMicrotasks();
        expect(clients, hasLength(1));
        final a = clients.first;
        expect(a.initializeCalls, 1);

        // Disable tears A down mid-initialize; re-enable builds client B.
        unawaited(rpcService.setEnabled(false));
        async.flushMicrotasks();
        expect(a.disposeCalls, 1);
        unawaited(rpcService.setEnabled(true));
        async.flushMicrotasks();
        expect(clients, hasLength(2));
        final b = clients[1];
        expect(b.initializeCalls, 1);

        // A's initialize now fails. Regression: the catch used to run
        // _teardownRpc(), disposing whatever _rpc held — B — and killing the
        // fresh connection until the 30s retry.
        gateA.completeError(StateError('ipc gone'));
        async.flushMicrotasks();
        expect(b.disposeCalls, 0, reason: 'stale failure must not dispose the successor');

        // No reconnect timer may replace the live client either.
        async.elapse(const Duration(seconds: 30));
        expect(clients, hasLength(2));
        expect(b.disposeCalls, 0);

        // B's subscriptions survived: its onReady still connects the service,
        // observable through the open app's card on B.
        b.emitReady();
        async.elapse(const Duration(milliseconds: 200));
        async.flushMicrotasks();
        expect(b.presences, hasLength(1), reason: 'ready listener must mark the service connected');

        unawaited(rpcService.dispose());
        async.flushMicrotasks();
        expect(b.disposeCalls, 1);
      });
    });

    test('a current-client initialize failure still tears down and schedules a reconnect', () {
      fakeAsync((async) {
        final rpcService = service();
        final gate = Completer<void>();
        nextInitializeGate = gate;

        unawaited(rpcService.setEnabled(true));
        async.flushMicrotasks();
        expect(clients, hasLength(1));

        gate.completeError(StateError('discord not running'));
        async.flushMicrotasks();
        expect(clients.first.disposeCalls, 1);

        // The armed reconnect timer must build a fresh client.
        async.elapse(const Duration(seconds: 30));
        expect(clients, hasLength(2));
        expect(clients[1].initializeCalls, 1);

        unawaited(rpcService.dispose());
        async.flushMicrotasks();
        expect(clients[1].disposeCalls, 1);
      });
    });
  });

  group('DiscordRPCService presence', () {
    late List<FakeDiscordRPC> clients;

    /// A connected service whose next presence write lands on `clients.last`.
    DiscordRPCService connectedService(FakeAsync async) {
      clients = [];
      final rpcService = DiscordRPCService.forTesting(
        rpcFactory: () {
          final client = FakeDiscordRPC();
          clients.add(client);
          return client;
        },
      );
      unawaited(rpcService.setEnabled(true));
      async.flushMicrotasks();
      clients.single.emitReady();
      async.elapse(const Duration(milliseconds: 200));
      return rpcService;
    }

    test('a track publishes a Listening activity with the artist as state', () {
      fakeAsync((async) {
        final rpcService = connectedService(async);
        final track = testMediaItem(
          kind: MediaKind.track,
          title: 'Beautiful Again',
          parentTitle: 'The Surface',
          grandparentTitle: 'Beartooth',
          durationMs: 211000,
        );

        unawaited(rpcService.startPlayback(track));
        async.flushMicrotasks();

        final presence = clients.single.presences.last;
        expect(presence.type, DiscordActivityType.listening);
        expect(presence.details, 'Beautiful Again');
        expect(presence.state, 'Beartooth');
        expect(presence.timestamps, isNotNull, reason: 'a playing track runs the progress bar');

        unawaited(rpcService.dispose());
        async.flushMicrotasks();
      });
    });

    test('video keeps the Watching activity', () {
      fakeAsync((async) {
        final rpcService = connectedService(async);
        final movie = testMediaItem(kind: MediaKind.movie, title: 'Heat', year: 1995, studio: 'Warner Bros.');

        unawaited(rpcService.startPlayback(movie));
        async.flushMicrotasks();

        final presence = clients.single.presences.last;
        expect(presence.type, DiscordActivityType.watching);
        expect(presence.details, 'Heat (1995)');

        unawaited(rpcService.dispose());
        async.flushMicrotasks();
      });
    });

    test('a paused track withdraws the card and resume brings it back', () {
      // Discord runs an "elapsed" counter on a card sent without timestamps,
      // so a paused Listening card reads as still playing. The music engine
      // also binds-then-pauses for a restored or car-restricted session; that
      // pause must win over the start's own publish.
      fakeAsync((async) {
        final rpcService = connectedService(async);
        final client = clients.single;
        final track = testMediaItem(kind: MediaKind.track, title: 'Beautiful Again', durationMs: 211000);

        unawaited(rpcService.startPlayback(track));
        unawaited(rpcService.pausePlayback());
        async.flushMicrotasks();
        expect(client.presences.where((p) => p.type == DiscordActivityType.listening), isEmpty);
        expect(client.clearPresenceCalls, isPositive);

        unawaited(rpcService.resumePlayback());
        async.flushMicrotasks();
        expect(client.presences.last.details, 'Beautiful Again');
        expect(client.presences.last.timestamps, isNotNull);

        unawaited(rpcService.dispose());
        async.flushMicrotasks();
      });
    });

    final heat = testMediaItem(kind: MediaKind.movie, title: 'Heat', year: 1995, durationMs: 10200000);

    void presenceTest(String name, void Function(FakeAsync async, DiscordRPCService service, FakeDiscordRPC rpc) body) {
      test(name, () {
        fakeAsync((async) {
          final rpcService = connectedService(async);
          body(async, rpcService, clients.single);
          unawaited(rpcService.dispose());
          async.flushMicrotasks();
        }, initialTime: DateTime(2026, 12, 29, 21));
      });
    }

    presenceTest('the open app shows itself, before and after a film', (async, service, rpc) {
      expect(rpc.presences.single.details, 'Choosing what to watch');
      expect(rpc.presences.single.type, DiscordActivityType.watching);

      unawaited(service.startPlayback(heat));
      async.flushMicrotasks();
      expect(rpc.presences.last.details, 'Heat (1995)');

      unawaited(service.stopPlayback());
      async.flushMicrotasks();
      expect(rpc.presences.last.details, 'Choosing what to watch');
      expect(rpc.presences.last.timestamps, isNull);
    });

    presenceTest('a film says how far in it is and when it ends', (async, service, rpc) {
      unawaited(service.startPlayback(heat));
      async.flushMicrotasks();
      // Resumed an hour in: 2:50 long, so 1:50 to go.
      async.elapse(const Duration(seconds: 4));
      service.updatePosition(const Duration(hours: 1));
      async.flushMicrotasks();

      final end = DateTime(2026, 12, 29, 22, 50, 4);
      final presence = rpc.presences.last;
      expect(presence.timestamps!.end, end.millisecondsSinceEpoch ~/ 1000);
      expect(
        presence.timestamps!.start,
        end.subtract(const Duration(hours: 2, minutes: 50)).millisecondsSinceEpoch ~/ 1000,
      );
      expect(presence.state, matches(RegExp(r'^Ends at 10:50\sPM$')));

      service.updatePlaybackSpeed(2);
      async.flushMicrotasks();
      expect(rpc.presences.last.state, matches(RegExp(r'^Ends at 9:55\sPM$')));
    });

    presenceTest('playing on sends nothing; seeking around stays within what Discord takes', (async, service, rpc) {
      unawaited(service.startPlayback(heat));
      async.flushMicrotasks();
      final published = rpc.presences.length;
      for (var second = 1; second <= 60; second++) {
        async.elapse(const Duration(seconds: 1));
        service.updatePosition(Duration(seconds: second));
      }
      async.flushMicrotasks();
      expect(rpc.presences, hasLength(published));

      for (var second = 0; second < 20; second++) {
        async.elapse(const Duration(seconds: 1));
        service.updatePosition(Duration(minutes: 5 * second));
      }
      async.elapse(const Duration(seconds: 5));
      expect(rpc.presences.length - published, inInclusiveRange(2, 7));
      expect(
        rpc.presences.last.timestamps!.end! * 1000,
        closeTo(
          clock.now().add(const Duration(hours: 2, minutes: 50) - const Duration(minutes: 95)).millisecondsSinceEpoch,
          5000,
        ),
      );
    });

    presenceTest('a paused film says where it stands, also after a seek', (async, service, rpc) {
      unawaited(service.startPlayback(heat));
      service.updatePosition(const Duration(minutes: 42, seconds: 10));
      unawaited(service.pausePlayback());
      async.flushMicrotasks();
      expect(rpc.presences.last.details, 'Heat (1995)');
      expect(rpc.presences.last.state, 'Paused at 42:10');
      expect(rpc.presences.last.timestamps, isNull);

      service.updatePosition(const Duration(minutes: 50));
      async.elapse(const Duration(seconds: 5));
      expect(rpc.presences.last.state, 'Paused at 50:00');

      unawaited(service.resumePlayback());
      async.flushMicrotasks();
      expect(rpc.presences.last.timestamps, isNotNull);
    });

    presenceTest('an episode keeps its number and the time, however long its title', (async, service, rpc) {
      final episode = testMediaItem(
        kind: MediaKind.episode,
        title: 'Long ' * 60,
        grandparentTitle: 'Show',
        parentIndex: 2,
        index: 5,
        durationMs: 1500000,
        grandparentThumbPath: 'https://lgscobra.xyz/streaming/Items/s1/Images/Primary?tag=x&api_key=secret',
      );
      unawaited(service.startPlayback(episode));
      async.flushMicrotasks();
      final presence = rpc.presences.last;
      expect(presence.details, 'Show');
      expect(presence.state!.length, lessThanOrEqualTo(128));
      expect(presence.state, startsWith('S2 E5 - Long'));
      expect(presence.state, contains('Ends at'));
      expect(presence.largeAsset!.url, contains('/Items/s1/'));
      expect(presence.largeAsset!.url, isNot(contains('secret')));
    });

    presenceTest('an open room has a button to join; a locked one and none have not', (async, service, rpc) {
      service.setRoom((code: 'K7MQ2X'));
      async.flushMicrotasks();
      expect(rpc.presences.last.details, 'Watch Together');
      expect(rpc.presences.last.buttons!.single.url, '$roomInvitePageUrl#K7MQ2X');

      unawaited(service.startPlayback(heat));
      async.flushMicrotasks();
      expect(rpc.presences.last.details, 'Heat (1995)');
      expect(rpc.presences.last.buttons, hasLength(1));

      service.setRoom((code: null));
      async.flushMicrotasks();
      expect(rpc.presences.last.buttons, isNull);

      service.setRoom(null);
      async.flushMicrotasks();
      expect(rpc.presences.last.buttons, isNull);
    });

    test('the button label fits Discord in every language', () async {
      for (final locale in AppLocale.values) {
        final translations = await locale.build();
        expect(translations.discord.join.length, inInclusiveRange(1, 32), reason: locale.languageTag);
      }
    });
  });
}
