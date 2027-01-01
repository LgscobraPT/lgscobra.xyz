import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/screensaver/scene_pool.dart';

import '../test_helpers/media_items.dart';

void main() {
  MediaItem title(String id, {String? name, int? year, MediaKind kind = MediaKind.movie, int pictures = 1}) =>
      testMediaItem(
        id: id,
        title: name ?? id,
        year: year,
        kind: kind,
        backdropPaths: [for (var i = 0; i < pictures; i++) '/$id/$i'],
      );

  ScenePool pool(Future<List<List<MediaItem>>> Function() fetch) => ScenePool(fetch: fetch, random: Random(1));

  test('the libraries take turns, whatever their size', () {
    final films = [for (var i = 0; i < 6; i++) title('f$i')];
    final series = [for (var i = 0; i < 2; i++) title('s$i', kind: MediaKind.show)];
    final order = ScenePool.takeTurns([films, series], Random(3)).map((item) => item.id).toList();
    expect(order.take(4).where((id) => id.startsWith('s')), hasLength(2));
    expect(order, hasLength(8));
  });

  test('a title without a picture is left out, and one in two libraries comes once', () {
    final order = ScenePool.takeTurns([
      [title('a', name: 'Dune', year: 2021), title('empty', pictures: 0)],
      [title('b', name: 'Dune', year: 2021), title('c', name: 'Dune', year: 1984)],
    ], Random(1));
    expect(order.map((item) => item.year).toSet(), {2021, 1984});
    expect(order, hasLength(2));
  });

  test('goes on for ever, never with the same title twice in a row', () async {
    var asked = 0;
    final scenes = pool(() async {
      asked++;
      // Whatever came last comes first again.
      return [
        asked.isOdd ? [title('a'), title('b')] : [title('b'), title('a')],
      ];
    });
    final shown = [for (var i = 0; i < 12; i++) (await scenes.next())!.item.id];
    for (var i = 1; i < shown.length; i++) {
      expect(shown[i], isNot(shown[i - 1]), reason: '$shown');
    }
    expect(asked, 6);
  });

  test('a title that comes back shows another of its pictures', () async {
    final scenes = pool(
      () async => [
        [title('a', pictures: 2)],
      ],
    );
    final shown = [for (var i = 0; i < 6; i++) (await scenes.next())!.picture];
    for (var i = 1; i < shown.length; i++) {
      expect(shown[i], isNot(shown[i - 1]));
    }
  });

  test('says so when there is nothing, and asks again the next time', () async {
    var fails = true;
    final scenes = pool(
      () async => fails
          ? throw StateError('offline')
          : [
              [title('a')],
            ],
    );
    expect(await scenes.next(), isNull);
    fails = false;
    expect((await scenes.next())!.item.id, 'a');
  });
}
