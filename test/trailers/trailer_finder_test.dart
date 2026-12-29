import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/trailers/trailer_finder.dart';
import 'package:plezy/trailers/trailer_source.dart';

import '../test_helpers/media_items.dart';

void main() {
  test('reads the trailer links of a library title, each once', () {
    final item = testMediaItem(
      id: 'm',
      backend: MediaBackend.jellyfin,
      kind: MediaKind.movie,
      raw: {
        'RemoteTrailers': [
          {'Url': 'https://www.youtube.com/watch?v=m8e-FF8MsqU', 'Name': 'Trailer'},
          {'Url': 'https://youtu.be/m8e-FF8MsqU'},
          {'Url': 'https://vimeo.com/1'},
          {'Name': 'No link'},
        ],
      },
    );
    expect(libraryTrailers(item, const [], null), const [YouTubeTrailer('m8e-FF8MsqU')]);
  });

  test('takes the AniList trailer from the right year', () {
    Map<String, Object?> anime(int? year, String? id, {String site = 'youtube'}) => {
      'startDate': {'year': year},
      'trailer': id == null ? null : {'id': id, 'site': site},
    };
    final answer = {
      'data': {
        'Page': {
          'media': [
            anime(1999, 'aaaaaaaaaaa'),
            anime(2023, null),
            anime(2023, 'x', site: 'dailymotion'),
            anime(2024, 'bbbbbbbbbbb'),
          ],
        },
      },
    };
    expect(readAniListTrailer(answer, year: 2023), const YouTubeTrailer('bbbbbbbbbbb'));
    expect(readAniListTrailer(answer), const YouTubeTrailer('aaaaaaaaaaa'));
    expect(readAniListTrailer({'errors': <Object>[]}), isNull);
  });
}
