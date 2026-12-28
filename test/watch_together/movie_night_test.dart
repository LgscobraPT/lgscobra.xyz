import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/watch_together/models/watch_notice.dart';
import 'package:plezy/watch_together/services/movie_night.dart';

import '../test_helpers/fake_vote_board.dart';
import '../test_helpers/watch_room_harness.dart';

const _alien = 'a0000000000000000000000000000001';
const _brazil = 'a0000000000000000000000000000002';
const _casino = 'a0000000000000000000000000000003';
const _dune = 'a0000000000000000000000000000004';

final _titles = [
  for (final (id, title) in [(_alien, 'Alien'), (_brazil, 'Brazil'), (_casino, 'Casino'), (_dune, 'Dune')])
    watchMovie(id: id, title: title),
];

class _Night {
  _Night(this.async, List<String> names, {FakeVoteServer? server})
    : server = server ?? FakeVoteServer(titles: _titles) {
    names.forEach(arrive);
  }

  final FakeAsync async;
  final FakeVoteServer server;
  final Map<String, MovieNight> votes = {};
  final Map<String, List<WatchNotice>> notices = {};
  late String host;

  MovieNight operator [](String name) => votes[name]!;

  void arrive(String name) {
    if (votes.isEmpty) host = name;
    notices[name] = [];
    final device = server.device(name);
    votes[name] = MovieNight(server: () => device, onChanged: () {}, onNotice: notices[name]!.add);
    tellRoom();
  }

  void tellRoom() {
    votes.forEach(
      (name, vote) => vote.roomChanged((code: 'K7MQ2X', me: name, host: host, people: votes.keys.toList())),
    );
  }

  /// Long enough for everyone to have written and read.
  void pass([int seconds = 6]) => async.elapse(Duration(seconds: seconds));

  void open() {
    votes[host]!.start();
    pass();
  }

  void suggest(String name, String id) => votes[name]!.suggest(_titles.firstWhere((title) => title.id == id));
  void toggle(String name, String id) => votes[name]!.toggleVote(on(name, id));
  VoteTitle on(String name, String id) => votes[name]!.ballot.firstWhere((title) => title.itemId == id);

  /// The votes as [name] sees them, by title.
  Map<String?, int> seenBy(String name) => {
    for (final title in votes[name]!.ballot) title.item?.title: title.voters.length,
  };

  void close() {
    for (final vote in votes.values) {
      vote.dispose();
    }
    async.elapse(const Duration(seconds: 1));
    expect(async.pendingTimers, isEmpty);
  }
}

void _test(String description, void Function(FakeAsync async) body) => test(description, () => fakeAsync(body));

void main() {
  _test('everyone sees the vote, its titles and each vote', (async) {
    final night = _Night(async, ['ana', 'ben', 'eva']);
    night.open();
    expect(night['ben'].isOpen, isTrue);
    expect(night.notices['ben'], [isA<VoteOpenedNotice>()]);
    expect(night.notices['ana'], isEmpty);

    night.suggest('ana', _alien);
    night.suggest('ben', _brazil);
    night.pass();
    night.toggle('eva', _brazil);
    night.pass();
    for (final name in ['ana', 'ben', 'eva']) {
      expect(night.seenBy(name), {'Alien': 1, 'Brazil': 2}, reason: name);
      expect(night[name].voted, {'ana', 'ben', 'eva'});
    }

    final winner = night['ana'].decide()!;
    expect(winner.itemId, _brazil);
    night.pass();
    expect(night['eva'].winner?.itemId, _brazil);
    expect(night.notices['eva']!.last, isA<VoteDecidedNotice>().having((n) => n.title, 'title', 'Brazil'));
    night.close();
    expect(night.server.notes, isEmpty);
  });

  _test('the same title twice is one candidate', (async) {
    final night = _Night(async, ['ana', 'ben'])..open();
    night.suggest('ana', _alien);
    night.suggest('ben', _alien);
    night.pass();
    expect(night.seenBy('ana'), {'Alien': 2});
    expect(night.on('ben', _alien).suggestedBy, ['ana', 'ben']);
    night.close();
  });

  _test('suggestions are limited, and can be taken back', (async) {
    final night = _Night(async, ['ana', 'ben'])..open();
    for (final id in [_alien, _brazil, _casino]) {
      night.suggest('ana', id);
    }
    expect(night['ana'].suggestionsLeft, 0);
    expect(night['ana'].suggest(_titles.last), isFalse);
    night['ana'].withdraw(night.on('ana', _alien));
    night.suggest('ana', _dune);
    night.pass();
    expect(night.seenBy('ben'), {'Brazil': 1, 'Casino': 1, 'Dune': 1});
    night.close();
  });

  _test('a vote taken back is gone for everyone', (async) {
    final night = _Night(async, ['ana', 'ben'])..open();
    night.suggest('ana', _alien);
    night.pass();
    night.toggle('ben', _alien);
    night.pass();
    night.toggle('ben', _alien);
    night.toggle('ana', _alien);
    night.pass();
    expect(night.seenBy('ana'), {'Alien': 0});
    expect(night['ana'].decide(), isNull);
    night.close();
  });

  _test('a tie is drawn among the first only', (async) {
    final drawn = <String>{};
    for (var i = 0; i < 40; i++) {
      final night = _Night(async, ['ana', 'ben'])..open();
      night.suggest('ana', _alien);
      night.suggest('ana', _casino);
      night.suggest('ben', _brazil);
      night.pass();
      night.toggle('ben', _alien);
      night.toggle('ana', _brazil);
      night.pass();
      drawn.add(night['ana'].decide()!.itemId);
      night.close();
    }
    expect(drawn, {_alien, _brazil});
  });

  _test('someone who comes late joins the vote', (async) {
    final night = _Night(async, ['ana', 'ben'])..open();
    night.suggest('ana', _alien);
    night.pass();
    night.arrive('eva');
    night.pass();
    expect(night.seenBy('eva'), {'Alien': 1});
    night.close();
  });

  _test('a cancelled vote ends for everyone, and a new one starts empty', (async) {
    final night = _Night(async, ['ana', 'ben'])..open();
    night.suggest('ben', _alien);
    night.pass();
    night['ana'].cancel();
    night.pass();
    expect(night['ben'].isOpen, isFalse);
    night.open();
    expect(night['ben'].isOpen, isTrue);
    expect(night['ben'].ballot, isEmpty);
    night.close();
  });

  _test('a phone in the background keeps its votes, and nobody loses the vote', (async) {
    final night = _Night(async, ['ana', 'ben', 'eva'])..open();
    night.suggest('ben', _brazil);
    night.pass();
    for (final name in ['ana', 'ben']) {
      night[name].setPaused(true);
      night.server.notes.remove(name);
    }
    night.pass(60);
    expect(night.seenBy('eva'), {'Brazil': 1});
    night['ana'].setPaused(false);
    night['ben'].setPaused(false);
    night.pass();
    expect(night.server.notes.keys, containsAll(['ana', 'ben']));
    expect(night.seenBy('ana'), {'Brazil': 1});
    night.close();
  });

  _test('a new host takes the vote over', (async) {
    final night = _Night(async, ['ana', 'ben', 'eva'])..open();
    night.suggest('eva', _casino);
    night.pass();
    night.votes.remove('ana')!.dispose();
    night.host = 'ben';
    night.tellRoom();
    night.pass();
    expect(night['eva'].isOpen, isTrue);
    expect(night['ben'].decide()?.itemId, _casino);
    night.pass();
    expect(night['eva'].winner?.itemId, _casino);
    night.close();
  });

  _test('a host who hands the room on no longer speaks for the vote', (async) {
    final night = _Night(async, ['ana', 'ben'])..open();
    night.suggest('ana', _alien);
    night.pass();
    night.host = 'ben';
    night.tellRoom();
    night.pass();
    night['ben'].decide();
    night.pass();
    expect(night['ana'].isDecided, isTrue);
    night.close();
  });

  _test('a film starting ends the vote and clears the server', (async) {
    final night = _Night(async, ['ana', 'ben'])..open();
    night.suggest('ben', _alien);
    night.pass();
    for (final vote in night.votes.values) {
      vote.roomChanged(null);
    }
    night.pass(1);
    expect(night.server.notes, isEmpty);
    expect(night['ben'].isOpen, isFalse);
    night.close();
  });

  _test('an account that may not vote is told, and asks no more', (async) {
    final night = _Night(async, ['ana', 'ben']);
    night.server.forbidden = true;
    night.open();
    expect(night['ana'].isOpen, isFalse);
    expect(night.notices['ana'], [isA<VoteFailedNotice>().having((n) => n.forbidden, 'forbidden', isTrue)]);
    expect(async.pendingTimers, isEmpty);
    night.server.forbidden = false;
    night['ana'].start();
    night.pass();
    expect(night['ana'].isOpen, isTrue);
    night.close();
  });

  _test('votes cast while the server is away arrive once it is back', (async) {
    final night = _Night(async, ['ana', 'ben'])..open();
    night.server.offline = true;
    night.suggest('ben', _alien);
    night.pass(20);
    expect(night['ana'].ballot, isEmpty);
    night.server.offline = false;
    night.pass();
    expect(night.seenBy('ana'), {'Alien': 1});
    night.close();
  });

  _test('a host alone with no vote leaves the server in peace', (async) {
    final night = _Night(async, ['ana']);
    night.pass(60);
    expect(async.pendingTimers, isEmpty);
    night.close();
  });
}
