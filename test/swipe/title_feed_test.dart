import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/time_pick.dart';
import 'package:plezy/swipe/title_feed.dart';

import '../test_helpers/media_items.dart';

TimedTitle _title(String name, {bool watched = false, bool started = false, double? rating, int? year}) => TimedTitle(
  id: name,
  name: name,
  kind: MediaKind.movie,
  length: const Duration(hours: 2),
  position: started ? const Duration(minutes: 20) : Duration.zero,
  watched: watched,
  rating: rating,
  year: year,
);

class _Server implements TimedTitlesSource {
  _Server(this.count, {this.withoutPicture = const {}});

  final int count;
  final Set<int> withoutPicture;
  final List<List<String>> asked = [];
  bool down = false;

  @override
  Future<List<TimedTitle>> fetchTimedTitles(List<String> libraryIds) async =>
      down ? throw StateError('down') : [for (var i = 0; i < count; i++) _title('$i')];

  @override
  Future<List<MediaItem>> fetchTitlesById(List<String> ids) async {
    asked.add(ids);
    return [
      for (final id in ids)
        testMediaItem(id: id, title: id, artPath: withoutPicture.contains(int.parse(id)) ? null : '/art/$id'),
    ];
  }

  @override
  Future<MediaItem?> fetchEpisodeToPlay(String seriesId) async => null;
}

void main() {
  group('the order', () {
    test('has new titles first, then those shown before, then watched ones', () {
      final order = swipeOrder(
        [
          [
            for (var i = 0; i < 10; i++) _title('watched $i', watched: true),
            for (var i = 0; i < 10; i++) _title('shown $i'),
            for (var i = 0; i < 10; i++) _title('new $i'),
          ],
        ],
        shown: {for (var i = 0; i < 10; i++) 'shown $i'},
        random: Random(1),
      );
      expect(
        [for (final title in order) title.name.split(' ').first],
        [...List.filled(10, 'new'), ...List.filled(10, 'shown'), ...List.filled(10, 'watched')],
      );
    });

    test('leaves out what one is in the middle of, and the second copy of a film', () {
      final order = swipeOrder([
        [_title('Started', started: true), _title('Film', year: 2020)],
        [_title('film', year: 2020), _title('Film', year: 1990)],
      ]);
      expect([for (final title in order) title.year]..sort(), [1990, 2020]);
    });

    test('does not let a large library drown a small one', () {
      final films = [for (var i = 0; i < 2000; i++) _title('film $i')];
      final series = [for (var i = 0; i < 40; i++) _title('series $i')];
      final start = swipeOrder([films, series], random: Random(3)).take(40);
      expect(start.where((title) => title.name.startsWith('series')).length, inInclusiveRange(2, 15));
    });

    test('is another one the next time', () {
      final films = [for (var i = 0; i < 50; i++) _title('film $i')];
      expect(swipeOrder([films], random: Random(1)), isNot(swipeOrder([films], random: Random(2))));
    });

    test('brings better films sooner on average', () {
      final films = [for (var i = 0; i < 200; i++) _title('$i', rating: i.isEven ? 9 : 3)];
      final first = swipeOrder([films], random: Random(5)).take(60);
      expect(first.where((title) => title.rating == 9).length, greaterThan(32));
    });
  });

  group('the feed', () {
    test('fetches a few titles, and more as one gets to them', () async {
      final server = _Server(60);
      final feed = TitleFeed(source: server, libraries: ['films'], random: Random(1));
      await feed.load();
      expect(feed.titles, hasLength(5));
      feed.reach(0);
      await pumpEventQueue();
      expect(feed.titles, hasLength(15));
      feed.reach(3);
      await pumpEventQueue();
      expect(server.asked, hasLength(2), reason: 'there are enough for now');
      feed.reach(9);
      await pumpEventQueue();
      expect(feed.titles, hasLength(25));
      expect({for (final title in feed.titles) title.id}, hasLength(25));
    });

    test('goes on looking when none of a batch has a picture', () async {
      final feed = TitleFeed(
        source: _Server(30, withoutPicture: {for (var i = 0; i < 29; i++) i}),
        libraries: ['films'],
      );
      await feed.load();
      expect([for (final title in feed.titles) title.id], ['29']);
      expect(feed.isEmpty, isFalse);
    });

    test('says when there is nothing, and when it could not find out', () async {
      final empty = TitleFeed(source: _Server(0), libraries: ['films']);
      expect(empty.isEmpty, isFalse, reason: 'nobody has looked yet');
      await empty.load();
      expect(empty.isEmpty, isTrue);

      final server = _Server(3)..down = true;
      final feed = TitleFeed(source: server, libraries: ['films']);
      await feed.load();
      expect(feed.failed, isTrue);
      server.down = false;
      await feed.load();
      expect(feed.failed, isFalse);
      expect(feed.titles, hasLength(3));
    });

    test('puts a heavy title off once, but never one that may be in sight', () async {
      final feed = TitleFeed(source: _Server(60), libraries: ['films']);
      await feed.load();
      feed.reach(0);
      await pumpEventQueue();
      final before = feed.titles;
      feed.putOff(before[1]);
      expect(feed.titles, before);
      feed.putOff(before[2]);
      expect(feed.titles.indexOf(before[2]), 14);
      expect(feed.titles[2], before[3]);
      final after = feed.titles;
      feed.putOff(before[2]);
      expect(feed.titles, after);
    });
  });
}
