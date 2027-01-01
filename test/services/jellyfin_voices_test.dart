import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:plezy/exceptions/media_server_exceptions.dart';
import 'package:plezy/media/media_source_info.dart';

import '../test_helpers/backend_client_fixtures.dart';

void main() {
  test('asks for a small piece of the sound, and has the server stop afterwards', () async {
    final asked = <http.Request>[];
    final client = testJellyfinClient(
      handler: (request) async {
        asked.add(request);
        return request.method == 'GET' ? http.Response.bytes(List.filled(900000, 7), 200) : http.Response('', 204);
      },
    );
    addTearDown(client.close);

    final sound = await client.voices('film', start: 61.5, seconds: 90, sourceId: 'file');
    await pumpEventQueue();

    // A minute and a half of it is a third of a megabyte.
    expect(sound.length, inInclusiveRange(360000, 400000));
    final query = asked.first.url.queryParameters;
    expect(asked.first.url.path, '/Audio/film/stream.wav');
    expect(query['StartTimeTicks'], '615000000');
    expect(query['AudioCodec'], 'adpcm_ima_wav');
    expect(query['AudioSampleRate'], '8000');
    expect(query['AudioChannels'], '1');
    expect(query['MediaSourceId'], 'file');
    expect(asked.last.method, 'DELETE');
    expect(asked.last.url.path, '/Videos/ActiveEncodings');
    expect(asked.last.url.queryParameters['playSessionId'], query['PlaySessionId']);
  });

  test('two pieces at once are two jobs for the server', () async {
    final sessions = <String?>{};
    final client = testJellyfinClient(
      handler: (request) async {
        if (request.method == 'GET') sessions.add(request.url.queryParameters['PlaySessionId']);
        return http.Response.bytes(const [1], 200);
      },
    );
    addTearDown(client.close);
    await Future.wait([
      for (final start in [0.0, 90.0]) client.voices('film', start: start, seconds: 90),
    ]);
    expect(sessions, hasLength(2));
  });

  test('reads the subtitles, and an error is no sound or text', () async {
    var status = 200;
    final client = testJellyfinClient(
      handler: (request) async =>
          http.Response.bytes('Olá'.codeUnits.expand((c) => c < 128 ? [c] : [0xC3, 0xA1]).toList(), status),
    );
    addTearDown(client.close);
    final track = MediaSubtitleTrack(id: 2, index: 2, codec: 'subrip', selected: true, forced: false);
    expect(await client.subtitleText('film', track, sourceId: 'file'), 'Olá');

    status = 500;
    await expectLater(client.subtitleText('film', track), throwsA(isA<MediaServerHttpException>()));
    await expectLater(client.voices('film', start: 0, seconds: 90), throwsA(isA<MediaServerHttpException>()));
  });
}
