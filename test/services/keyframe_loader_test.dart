import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plezy/services/keyframe_loader.dart';

void main() {
  test('asks for small ranges with the headers of the stream', () async {
    final requests = <http.BaseRequest>[];
    final client = MockClient.streaming((request, _) async {
      requests.add(request);
      return http.StreamedResponse(Stream.value(List.filled(12, 0)), 206);
    });
    expect(await loadKeyframes('https://server/film', headers: {'X-Key': 'k'}, client: client), isNull);
    expect(requests.single.headers, containsPair('X-Key', 'k'));
    expect(requests.single.headers['Range'], 'bytes=0-65535');
  });

  test('never downloads the film from a server that ignores ranges', () async {
    var cancelled = false;
    final film = StreamController<List<int>>(onCancel: () => cancelled = true);
    addTearDown(film.close);
    final client = MockClient.streaming((_, _) async => http.StreamedResponse(film.stream, 200));
    expect(await loadKeyframes('https://server/film', client: client), isNull);
    expect(cancelled, isTrue);
  });

  test('a server that fails leaves skips as they are', () async {
    final client = MockClient.streaming((_, _) async => throw http.ClientException('gone'));
    expect(await loadKeyframes('https://server/film', client: client), isNull);
    expect(await loadKeyframes('/does/not/exist.mkv'), isNull);
  });
}
