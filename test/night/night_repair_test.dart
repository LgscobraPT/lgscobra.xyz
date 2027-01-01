import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/night/night_repair.dart';
import 'package:plezy/night/night_watch.dart';

import '../test_helpers/backend_client_fixtures.dart';
import '../test_helpers/media_items.dart';
import '../test_helpers/prefs.dart';

/// Four episodes, ten marks each. The third one was seen some other time.
final Night _night = Night(
  titles: [
    for (var number = 1; number <= 4; number++)
      NightTitle(
        testMediaItem(
          id: 'e$number',
          backend: MediaBackend.jellyfin,
          kind: MediaKind.episode,
          serverId: 'srv-1',
          parentIndex: 1,
          index: number,
          durationMs: 1200000,
          viewCount: number == 3 ? 1 : 0,
        ),
      ),
  ],
  marks: [
    for (var mark = 0; mark < 40; mark++)
      NightMark(
        title: mark ~/ 10,
        position: Duration(minutes: 2 * (mark % 10)),
        at: DateTime(2027, 1, 1, 1).add(Duration(minutes: 2 * mark)),
      ),
  ],
  lastSign: DateTime(2027, 1, 1, 1),
  stoppedAt: DateTime(2027, 1, 1, 2, 20),
);

void main() {
  setUp(resetSharedPreferencesForTest);

  /// What the server was told, in short.
  (NightRepair, List<String>) repair({Future<void>? after}) {
    final told = <String>[];
    final client = testJellyfinClient(
      handler: (request) async {
        final item = RegExp(r'e\d').stringMatch(request.url.path);
        told.add(switch ((request.method, request.url.path.contains('PlayedItems'))) {
          ('DELETE', true) => '$item unwatched',
          ('POST', true) => '$item watched',
          _ => () {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            expect(DateTime.parse(body['LastPlayedDate'] as String).isUtc, isTrue);
            return '$item at ${(body['PlaybackPositionTicks'] as int) ~/ 600000000} min, played ${body['Played']}';
          }(),
        });
        return http.Response('{}', 200);
      },
    );
    return (NightRepair(_night, client: client, after: after), told);
  }

  test('what came after the scene goes back to not watched', () async {
    final (night, told) = repair();
    await night.goBackTo(_night.marks[13]);
    // The first one ran out, which the server knows already.
    expect(told, ['e2 at 6 min, played false', 'e4 unwatched']);
  });

  test('another scene only changes what is different', () async {
    final (night, told) = repair();
    await night.goBackTo(_night.marks[13]);
    told.clear();
    await night.goBackTo(_night.marks[32]);
    expect(told, ['e2 watched', 'e4 at 4 min, played false']);
    told.clear();
    await night.goBackTo(_night.marks[0]);
    expect(told, ['e1 at 0 min, played false', 'e2 unwatched', 'e4 unwatched']);
  });

  test('whoever was awake has seen them all', () async {
    final (night, told) = repair();
    await night.goBackTo(_night.marks[13]);
    told.clear();
    await night.undo();
    expect(told, ['e2 watched', 'e4 watched']);
  });

  test('whoever was awake goes on in the middle of the last one', () async {
    final (night, told) = repair();
    await night.goBackTo(_night.marks[13]);
    told.clear();
    await night.undo(last: const Duration(minutes: 7));
    expect(told, ['e2 watched', 'e4 at 7 min, played false']);
  });

  test('waits for the end of the last one to be told', () async {
    final ended = Completer<void>();
    final (night, told) = repair(after: ended.future);
    final done = night.goBackTo(_night.marks[13]);
    await Future<void>.delayed(Duration.zero);
    expect(told, isEmpty);
    ended.complete();
    await done;
    expect(told, hasLength(2));
  });
}
