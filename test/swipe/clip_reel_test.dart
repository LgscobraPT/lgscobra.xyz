import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/services/jellyfin_client.dart';
import 'package:plezy/swipe/clip_player.dart';
import 'package:plezy/swipe/clip_reel.dart';

import '../test_helpers/media_items.dart';
import 'fake_clip_player.dart';

final List<MediaItem> _titles = [for (var i = 0; i < 8; i++) testMediaItem(id: '$i', title: 'Title $i')];

PreviewStream _original(MediaItem title, {int? kbps = 1500}) =>
    (url: 'original ${title.id}', start: const Duration(minutes: 20), kind: PreviewKind.original, kbps: kbps);

PreviewStream _encoded(MediaItem title, {int kbps = 1500}) => (
  url: 'encoded ${title.id}${kbps == 1500 ? '' : ' at $kbps'}',
  start: Duration.zero,
  kind: PreviewKind.encoded,
  kbps: null,
);

void main() {
  late List<FakeClipPlayer> players;
  late List<MediaItem> heavy;
  late Map<String, int?> weights;

  ClipReel reelOf({Future<List<PreviewStream>> Function(MediaItem title, {required int smallKbps})? streamsOf}) {
    players = [];
    heavy = [];
    weights = {};
    return ClipReel(
      createPlayer: () async {
        final player = FakeClipPlayer();
        players.add(player);
        return player;
      },
      streamsOf:
          streamsOf ??
          (title, {required smallKbps}) async => [
            _original(title, kbps: weights.containsKey(title.id) ? weights[title.id] : 1500),
            _encoded(title, kbps: smallKbps),
          ],
      onTooHeavy: heavy.add,
    );
  }

  FakeClipPlayer? playing(String url) => players.where((player) => player.url == url && !player.disposed).firstOrNull;

  void settle(FakeAsync time) => time.elapse(const Duration(milliseconds: 200));

  /// [player] gets its first picture and has [ahead] ready.
  void picture(FakeClipPlayer player, {Duration ahead = const Duration(seconds: 6), int kbps = 4000}) {
    player
      ..tell(const ClipPicture(Duration(minutes: 20)))
      ..tell(ClipAt(position: const Duration(minutes: 20), ahead: ahead, kbps: kbps));
  }

  test('loads nothing for pages that fly by', () {
    fakeAsync((time) {
      final reel = reelOf()..show(_titles, 0);
      for (var i = 1; i < 5; i++) {
        time.elapse(const Duration(milliseconds: 100));
        reel.show(_titles, i);
      }
      expect(players, isEmpty);
      settle(time);
      expect(players.single.url, 'original 4');
      expect(players.single.playing, isTrue);
      expect(players.single.sound, isFalse, reason: 'it starts silent');
      expect(reel.clipOf(_titles[4]).state, ClipState.loading);
      reel.dispose();
      expect(players.single.disposed, isTrue);
    });
  });

  test('gets the next one ready only once this one can spare the line', () {
    fakeAsync((time) {
      final reel = reelOf()..show(_titles, 0);
      settle(time);
      picture(players.single, ahead: const Duration(seconds: 2));
      time.flushMicrotasks();
      expect(reel.clipOf(_titles[0]).state, ClipState.playing);
      expect(players, hasLength(1));

      players.single.tell(const ClipAt(position: Duration(minutes: 20), ahead: Duration(seconds: 6), kbps: 4000));
      time.flushMicrotasks();
      final next = playing('original 1')!;
      expect(next.playing, isFalse);
      expect(next.ahead, const Duration(seconds: 3));

      players.first.tell(const ClipAt(position: Duration(minutes: 20), ahead: Duration(seconds: 1), kbps: 4000));
      expect(next.ahead, Duration.zero, reason: 'the page in front needs the line');

      picture(next);
      reel.show(_titles, 1);
      expect(next.playing, isTrue);
      expect(reel.clipOf(_titles[1]).state, ClipState.playing, reason: 'it was ready');
      expect(players.first.playing, isFalse);
      reel.dispose();
    });
  });

  test('uses three players for any number of pages', () {
    fakeAsync((time) {
      final reel = reelOf();
      for (var i = 0; i < _titles.length; i++) {
        reel.show(_titles, i);
        settle(time);
        picture(playing('original $i')!);
        time.flushMicrotasks();
      }
      expect(players.length, lessThanOrEqualTo(3));
      reel.dispose();
      expect(players.every((player) => player.disposed), isTrue);
    });
  });

  test('goes back to a piece where it was left', () {
    fakeAsync((time) {
      final reel = reelOf()..show(_titles, 0);
      settle(time);
      final first = players.single;
      picture(first);
      time.flushMicrotasks();
      reel.show(_titles, 1);
      settle(time);
      reel.show(_titles, 0);
      expect(first.url, 'original 0');
      expect(first.opened, 1);
      expect(first.playing, isTrue);
      reel.dispose();
    });
  });

  test('asks the server to encode what the line cannot carry, for the page in front only', () {
    fakeAsync((time) {
      final reel = reelOf();
      weights = {'0': 1500, '1': 60000, '2': 60000};
      reel.show(_titles, 0);
      settle(time);
      picture(players.single);
      time.flushMicrotasks();
      expect(players.where((player) => player.url != null), hasLength(1), reason: 'the next is too large to prepare');
      expect(heavy, [_titles[2]], reason: 'there is time to put it off');

      reel.show(_titles, 1);
      settle(time);
      expect(playing('encoded 1')?.playing, isTrue);
      reel.dispose();
    });
  });

  test('asks for less still on a slow line', () {
    fakeAsync((time) {
      final reel = reelOf()..show(_titles, 0);
      settle(time);
      picture(players.single, ahead: const Duration(seconds: 1), kbps: 900);
      reel.show(_titles, 1);
      settle(time);
      expect(playing('encoded 1 at 400')?.playing, isTrue);
      reel.dispose();
    });
  });

  test('tries the small version when the film breaks, and keeps the still when that does too', () {
    fakeAsync((time) {
      final reel = reelOf()..show(_titles, 0);
      settle(time);
      final clip = reel.clipOf(_titles[0]);
      players.single.tell(const ClipBroken('no decoder'));
      time.flushMicrotasks();
      expect(players.single.url, 'encoded 0');
      expect(clip.state, ClipState.loading);
      players.single.tell(const ClipBroken('no decoder'));
      time.flushMicrotasks();
      expect(clip.state, ClipState.failed);
      expect(clip.player, isNull);
      reel.dispose();
    });
  });

  test('gives up on a picture that never comes, and on a line that stops again and again', () {
    fakeAsync((time) {
      final reel = reelOf()..show(_titles, 0);
      settle(time);
      time.elapse(const Duration(seconds: 13));
      expect(players.single.url, 'encoded 0');

      reel.show(_titles, 4);
      settle(time);
      final player = playing('original 4')!;
      picture(player);
      player.tell(const ClipWaiting(waits: true));
      time.elapse(const Duration(seconds: 2));
      player.tell(const ClipWaiting(waits: false));
      time.elapse(const Duration(seconds: 10));
      expect(player.url, 'original 4', reason: 'once can happen');
      player.tell(const ClipWaiting(waits: true));
      time.elapse(const Duration(milliseconds: 1100));
      expect(playing('encoded 4'), isNotNull);
      reel.dispose();
    });
  });

  test('ends after its piece, and a tap plays it again', () {
    fakeAsync((time) {
      final reel = reelOf()..show(_titles, 0);
      settle(time);
      final (player, clip) = (players.single, reel.clipOf(_titles[0]));
      picture(player);
      reel.toggle();
      expect((clip.state, player.playing), (ClipState.paused, false));
      reel.toggle();
      expect((clip.state, player.playing), (ClipState.playing, true));
      player.tell(const ClipAt(position: Duration(minutes: 20, seconds: 30), ahead: Duration(seconds: 6)));
      expect(clip.progress.value, closeTo(2 / 3, 0.01));
      player.tell(const ClipAt(position: Duration(minutes: 20, seconds: 45), ahead: Duration.zero));
      expect((clip.state, player.playing, clip.progress.value), (ClipState.over, false, 1.0));
      reel.toggle();
      expect((clip.state, player.restarted), (ClipState.playing, 1));
      reel.dispose();
    });
  });

  test('keeps the sound one chose from page to page', () {
    fakeAsync((time) {
      final reel = reelOf()..show(_titles, 0);
      settle(time);
      picture(players.single);
      time.flushMicrotasks();
      reel.sound = true;
      expect(players.first.sound, isTrue);
      expect(playing('original 1')!.sound, isFalse);
      reel.show(_titles, 1);
      expect(playing('original 1')!.sound, isTrue);
      reel.dispose();
    });
  });

  test('lets go of everything under another page, and comes back', () {
    fakeAsync((time) {
      final reel = reelOf()..show(_titles, 0);
      settle(time);
      picture(players.single);
      time.flushMicrotasks();
      reel.close();
      expect(players.every((player) => player.disposed), isTrue);
      expect(reel.clipOf(_titles[0]).state, ClipState.still);
      reel.reopen();
      settle(time);
      expect(playing('original 0')?.playing, isTrue);
      reel.dispose();
    });
  });

  test('plays nothing while it may not use the line', () {
    fakeAsync((time) {
      final reel = reelOf()
        ..enabled = false
        ..show(_titles, 0);
      settle(time);
      expect(players, isEmpty);
      reel.enabled = true;
      settle(time);
      expect(players, hasLength(1));
      reel.dispose();
    });
  });

  test('stays with the still when the server has nothing to play', () {
    fakeAsync((time) {
      final reel = reelOf(streamsOf: (_, {required smallKbps}) async => throw StateError('down'))..show(_titles, 0);
      settle(time);
      expect(players, isEmpty);
      expect(reel.clipOf(_titles[0]).state, ClipState.failed);
      reel.dispose();
    });
  });
}
