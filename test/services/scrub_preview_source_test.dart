import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_part.dart';
import 'package:plezy/media/media_part_timeline.dart';
import 'package:plezy/media/media_source_info.dart';
import 'package:plezy/services/jellyfin_media_info_mapper.dart';
import 'package:plezy/services/scrub_preview_source.dart';

MediaSourceInfo _jellyfinSource(String id) => jellyfinMediaSourceToMediaSourceInfo(
  {'Id': id, 'MediaStreams': const []},
  trickplay: const {
    '320': {'Width': 320, 'Height': 180, 'TileWidth': 10, 'TileHeight': 10, 'ThumbnailCount': 100, 'Interval': 10000},
  },
);

MediaSourceInfo _plexSource({required int partId, String version = 'v1', MediaPartTimeline? timeline}) =>
    MediaSourceInfo(
      videoUrl: '',
      audioTracks: const [],
      subtitleTracks: const [],
      chapters: const [],
      partId: partId,
      mediaSourceId: version,
      partTimeline: timeline,
    );

void main() {
  group('scrubPreviewServes', () {
    test('a Jellyfin/Emby preview serves the source it was built for', () {
      // Regression (#2682): MediaBrowser sources carry no part id, and the
      // guard discarded every trickplay/BIF preview as stale.
      expect(scrubPreviewServes(_jellyfinSource('a'), _jellyfinSource('a')), isTrue);
      expect(scrubPreviewServes(_jellyfinSource('a'), _jellyfinSource('b')), isFalse);
    });

    test('a Plex preview serves its own part only', () {
      expect(scrubPreviewServes(_plexSource(partId: 1), _plexSource(partId: 1)), isTrue);
      expect(scrubPreviewServes(_plexSource(partId: 1), _plexSource(partId: 2)), isFalse);
    });

    test('a stacked Plex preview serves every file of its version', () {
      const parts = [MediaPart(id: '1', durationMs: 3000000), MediaPart(id: '2', durationMs: 2400000)];
      MediaSourceInfo file(int index, {String version = 'v1'}) => _plexSource(
        partId: index + 1,
        version: version,
        timeline: MediaPartTimeline.fromParts(parts, currentIndex: index),
      );

      expect(scrubPreviewServes(file(0), file(1)), isTrue);
      expect(scrubPreviewServes(file(0), file(1, version: 'v2')), isFalse);
    });
  });

  test('a stacked film brings the pictures of the file that plays first', () async {
    const parts = [MediaPart(id: '1', durationMs: 60000), MediaPart(id: '2', durationMs: 60000)];
    final asked = <String>[];
    final film = StackedScrubPreviewSource(
      timeline: MediaPartTimeline.fromParts(parts)!,
      sources: [_Pictures('one', 1, asked), _Pictures('two', 2, asked)],
    );
    while (await film.loadAhead(const Duration(seconds: 70))) {}
    expect(asked.take(2), ['two 0:00:10.000000', 'two 0:00:10.000000']);
    expect(asked.where((ask) => ask.startsWith('one')), ['one 0:00:00.000000', 'one 0:00:00.000000']);
  });

  group('the pictures of a stacked film side by side', () {
    const parts = [MediaPart(id: '1', durationMs: 60000), MediaPart(id: '2', durationMs: 60000)];
    const ten = Duration(seconds: 10);
    StackedScrubPreviewSource film(List<String> asked, {Duration? first = ten, Duration? second = ten}) =>
        StackedScrubPreviewSource(
          timeline: MediaPartTimeline.fromParts(parts)!,
          sources: [
            _Pictures('one', 0, asked, step: first),
            _Pictures('two', 0, asked, step: second),
          ],
        );

    test('need every file to have them, and as close together', () {
      expect(film([]).step, ten);
      expect(film([], second: null).step, isNull);
      expect(film([], second: const Duration(seconds: 5)).step, isNull);
    });

    test('come from the file they are in, at the time in that file', () {
      final asked = <String>[];
      final source = film(asked);
      source.frameAt(ten * 7);
      source.frameAt(ten * 5);
      expect(asked, ['two shows 0:00:10.000000', 'one shows 0:00:50.000000']);
      asked.clear();
      source.bring([ten * 7, ten * 5, ten * 8]);
      expect(asked, ['one brings (0:00:50.000000)', 'two brings (0:00:10.000000, 0:00:20.000000)']);
      asked.clear();
      source.bring(const []);
      expect(asked, ['one brings ()', 'two brings ()']);
    });
  });
}

class _Pictures implements ScrubPreviewSource {
  _Pictures(this.name, this.left, this.asked, {this.step});

  final String name;
  int left;
  final List<String> asked;

  @override
  final Duration? step;

  @override
  bool get isAvailable => true;

  @override
  ScrubFrame? frameAt(Duration time) {
    asked.add('$name shows $time');
    return null;
  }

  @override
  void bring(List<Duration> times) => asked.add('$name brings (${times.join(', ')})');

  @override
  ScrubFrame? getFrame(Duration time, {bool lineIsFree = true}) => null;

  @override
  Future<bool> loadAhead(Duration near, {bool lineIsFree = true}) async {
    asked.add('$name $near');
    return left-- > 0;
  }

  @override
  void dispose() {}
}
