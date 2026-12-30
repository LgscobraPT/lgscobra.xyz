import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_source_info.dart';
import 'package:plezy/screens/video_player/film_ending.dart';
import 'package:plezy/what_next/what_next.dart';

import '../../test_helpers/media_items.dart';

void main() {
  const length = Duration(minutes: 100);
  Duration at(int minutes) => Duration(minutes: minutes);
  final film = testMediaItem(id: 'film');
  WhatNext nextOf(MediaItem film) => WhatNext(
    film: film,
    picks: [(film: testMediaItem(id: 'next'), reason: NextReason.alike, name: null)],
  );
  MediaMarker credits(int minute) => MediaMarker(
    id: 1,
    type: 'credits',
    startTimeOffset: at(minute).inMilliseconds,
    endTimeOffset: length.inMilliseconds,
  );

  FilmEnding ending({
    List<MediaMarker> markers = const [],
    Future<WhatNext?> Function(MediaItem)? find,
    void Function()? asked,
  }) => FilmEnding(
    findNext: (film) {
      asked?.call();
      return find == null ? Future.value(nextOf(film)) : find(film);
    },
    findMarkers: (_) async => markers,
  );

  test('looks once, and only near the end', () async {
    var asked = 0;
    final it = ending(asked: () => asked++)..onPosition(film, at(70), length);
    expect(asked, 0);
    it
      ..onPosition(film, at(80), length)
      ..onPosition(film, at(81), length);
    await it.ended(film);
    expect(asked, 1);
    it.onPosition(testMediaItem(id: 'other'), at(90), length);
    expect(asked, 2);
  });

  test('leaving counts as the end from the credits on', () async {
    final it = ending(markers: [credits(91)])..onPosition(film, at(85), length);
    await pumpEventQueue();
    expect(it.leftAt(film, at(90), length), isNull);
    expect(it.leftAt(film, at(91), length), isNotNull);
    expect(it.leftAt(testMediaItem(id: 'other'), at(99), length), isNull);
  });

  test('without credits, or with some in the middle, the last twentieth counts', () async {
    for (final markers in [
      const <MediaMarker>[],
      [credits(40)],
    ]) {
      final it = ending(markers: markers)..onPosition(film, at(85), length);
      await pumpEventQueue();
      expect(it.leftAt(film, at(94), length), isNull);
      expect(it.leftAt(film, at(95), length), isNotNull);
    }
  });

  testWidgets('a film that ended does not wait long for an answer', (tester) async {
    WhatNext? next;
    var done = false;
    unawaited(
      ending(find: (_) => Completer<WhatNext?>().future).ended(film).then((found) {
        next = found;
        done = true;
      }),
    );
    await tester.pump(FilmEnding.patience);
    await tester.pump();
    expect((done, next), (true, null));
  });

  test('a failed search offers nothing', () async {
    expect(await ending(find: (_) async => throw StateError('no answer')).ended(film), isNull);
  });
}
