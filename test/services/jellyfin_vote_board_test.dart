import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plezy/exceptions/media_server_exceptions.dart';
import 'package:plezy/services/jellyfin_client.dart';
import 'package:plezy/watch_together/services/vote_board.dart';

import '../test_helpers/backend_client_fixtures.dart';

void main() {
  final requests = <http.Request>[];
  var status = 200;
  Object? answer;

  late JellyfinClient client;

  setUp(() {
    requests.clear();
    status = 200;
    answer = null;
    client = JellyfinClient.forTesting(
      connection: testJellyfinConnection(),
      httpClient: MockClient((request) async {
        requests.add(request);
        return http.Response(
          answer == null ? '' : jsonEncode(answer),
          status,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
  });

  tearDown(() => client.close());

  test('notes are the names of the SyncPlay groups', () async {
    answer = [
      {'GroupId': '1', 'GroupName': 'Movie night · 1', 'State': 'Idle', 'Participants': <String>[]},
      {'GroupId': '2'},
      {'GroupId': '3', 'GroupName': "Ana's group"},
    ];
    expect(await client.readNotes(), ['Movie night · 1', "Ana's group"]);
    expect(requests.single.url.path, '/SyncPlay/List');
  });

  test('a note is put up as a group, and taken down by leaving it', () async {
    await client.putNote('Movie night · 1');
    expect(requests.last.url.path, '/SyncPlay/New');
    expect(jsonDecode(requests.last.body), {'GroupName': 'Movie night · 1'});
    status = 204;
    await client.clearNote();
    expect(requests.last.url.path, '/SyncPlay/Leave');
  });

  test('an account without SyncPlay is told apart from a failure', () async {
    status = 403;
    await expectLater(client.putNote('x'), throwsA(isA<VoteBoardForbidden>()));
    await expectLater(client.readNotes(), throwsA(isA<VoteBoardForbidden>()));
    // In no group: there is nothing to take down.
    await client.clearNote();
    status = 500;
    await expectLater(client.putNote('x'), throwsA(isA<MediaServerHttpException>()));
  });
}
