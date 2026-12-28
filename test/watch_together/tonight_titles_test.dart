import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/watch_together/services/tonight_titles.dart';

import '../test_helpers/watch_room_harness.dart';

void main() {
  final alien = watchMovie(id: 'alien');
  final heat = watchMovie(id: 'heat', title: 'Heat');
  final seen = watchMovie(id: 'seen', title: 'Seen').copyWith(viewCount: 1);
  final show = watchMovie(id: 'show', title: 'Severance', kind: MediaKind.show);

  Set<String> picks(List<TonightShelf> shelves, {MediaItem? current}) => {
    for (var seed = 0; seed < 40; seed++) ?surpriseFrom(shelves, current: current, random: Random(seed))?.id,
  };

  test('a surprise is a film nobody here has seen, and another one each time', () {
    final shelves = <TonightShelf>[
      (name: 'New', items: [alien, seen, show]),
      (name: 'Crime', items: [heat, alien]),
    ];
    expect(picks(shelves), {'alien', 'heat'});
    expect(picks(shelves, current: alien), {'heat'});
  });

  test('with every film seen, a surprise is one of them; without films there is none', () {
    expect(
      picks([
        (name: 'New', items: [seen, show]),
      ]),
      {'seen'},
    );
    expect(
      surpriseFrom([
        (name: 'Shows', items: [show]),
      ]),
      isNull,
    );
    expect(surpriseFrom(const []), isNull);
    expect(tonightShelves(null), isEmpty);
  });
}
