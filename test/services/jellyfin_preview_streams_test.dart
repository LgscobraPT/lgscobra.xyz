import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/services/jellyfin_client.dart';

import '../test_helpers/backend_client_fixtures.dart';
import '../test_helpers/http_fixtures.dart';
import '../test_helpers/media_items.dart';

void main() {
  test('offers the trailer file, the film and a small version of it, in that order', () async {
    final client = testJellyfinClient(
      httpClient: MockClient(
        (request) async => jsonResponse(
          request.url.path.endsWith('/LocalTrailers')
              ? [
                  {'Id': 'trailer'},
                ]
              : {
                  'Items': [
                    {
                      'Id': 'film',
                      'RunTimeTicks': 6000 * 10000000,
                      'MediaSources': [
                        {'Bitrate': 73625355},
                      ],
                    },
                  ],
                },
        ),
      ),
    );
    final streams = await client.resolvePreviewStreams(testMediaItem(id: 'film', title: 'Film'));
    expect([for (final stream in streams) stream.kind], PreviewKind.values);
    expect(streams[1].start, const Duration(minutes: 10));
    expect(streams[1].kbps, 73625);
    final small = Uri.parse(streams[2].url);
    expect(small.path, endsWith('/Videos/film/stream.ts'));
    expect(small.queryParameters, containsPair('StartTimeTicks', '6000000000'));
    expect(streams[2].start, Duration.zero, reason: 'the server starts there already');
  });

  test('still plays the film when the server says nothing about it', () async {
    final client = testJellyfinClient(httpClient: MockClient((_) async => jsonResponse({}, status: 500)));
    final streams = await client.resolvePreviewStreams(testMediaItem(id: 'film', title: 'Film', durationMs: 600000));
    expect([for (final stream in streams) stream.kind], [PreviewKind.original, PreviewKind.encoded]);
    expect(streams.first.start, const Duration(minutes: 1));
  });

  test('finds the first episode of a series whose files have no numbers', () async {
    final client = testJellyfinClient(
      httpClient: MockClient(
        (request) async => jsonResponse(
          request.url.path.endsWith('/LocalTrailers')
              ? []
              : {
                  'Items': [
                    if (!request.url.queryParameters.containsKey('MinIndexNumber')) {'Id': 'episode'},
                  ],
                },
        ),
      ),
    );
    final streams = await client.resolvePreviewStreams(
      testMediaItem(id: 'series', title: 'Series', kind: MediaKind.show),
    );
    expect(streams.first.url, contains('/Videos/episode/stream'));
  });

  test('makes the small version as small, and starts as far in, as it is asked to', () async {
    final client = testJellyfinClient(httpClient: MockClient((_) async => jsonResponse({}, status: 500)));
    final streams = await client.resolvePreviewStreams(
      testMediaItem(id: 'film', title: 'Film', durationMs: 600000),
      smallWidth: 854,
      smallKbps: 1500,
      into: 0.2,
    );
    expect(streams.first.start, const Duration(minutes: 2));
    final small = Uri.parse(streams.last.url).queryParameters;
    expect(small, containsPair('MaxWidth', '854'));
    expect(small, containsPair('VideoBitRate', '1500000'));
  });
}
