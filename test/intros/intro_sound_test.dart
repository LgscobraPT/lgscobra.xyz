import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plezy/exceptions/media_server_exceptions.dart';

import '../test_helpers/backend_client_fixtures.dart';

void main() {
  const from = Duration(seconds: 25), length = Duration(seconds: 10);

  test('takes ten seconds of sound, hangs up and has the server stop', () async {
    final asked = <http.BaseRequest>[];
    var hungUp = false;
    final client = testJellyfinClient(
      httpClient: MockClient.streaming((request, _) async {
        asked.add(request);
        if (request.method == 'DELETE') return http.StreamedResponse(const Stream.empty(), 204);
        // The rest of the episode, for as long as anyone listens.
        final body = StreamController<List<int>>();
        addTearDown(body.close);
        Timer? more;
        body
          ..onListen = () {
            more = Timer.periodic(Duration.zero, (_) => body.add(Uint8List(30000)));
          }
          ..onCancel = () {
            more?.cancel();
            hungUp = true;
          };
        return http.StreamedResponse(body.stream, 200);
      }),
    );
    addTearDown(client.close);

    final sound = await client.soundOf('episode 1', from: from, length: length);
    await pumpEventQueue();
    expect(sound, hasLength(80000));
    expect(hungUp, isTrue);

    final [ask, stop] = asked;
    expect(ask.url.path, endsWith('/Audio/episode%201/stream'));
    expect(ask.url.queryParameters, containsPair('startTimeTicks', '250000000'));
    expect(ask.url.queryParameters, containsPair('audioBitRate', '64000'));
    expect(stop.url.path, endsWith('/Videos/ActiveEncodings'));
    expect(stop.url.queryParameters['playSessionId'], ask.url.queryParameters['playSessionId']);
    expect(stop.url.queryParameters['playSessionId'], isNotEmpty);
  });

  test('a server that refuses says so', () async {
    final client = testJellyfinClient(
      httpClient: MockClient.streaming((_, _) async => http.StreamedResponse(Stream.value([1, 2]), 403)),
    );
    addTearDown(client.close);
    await expectLater(
      client.soundOf('e', from: from, length: length),
      throwsA(isA<MediaServerHttpException>().having((error) => error.statusCode, 'status', 403)),
    );
  });

  test('an episode that ends first gives what there is', () async {
    final client = testJellyfinClient(
      httpClient: MockClient.streaming(
        (request, _) async => http.StreamedResponse(Stream.value(Uint8List(5000)), request.method == 'GET' ? 200 : 204),
      ),
    );
    addTearDown(client.close);
    expect(await client.soundOf('e', from: from, length: length), hasLength(5000));
  });
}
