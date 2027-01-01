import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_source_info.dart';
import 'package:plezy/mpv/mpv.dart';
import 'package:plezy/tracks/track_taste.dart';

import '../test_helpers/media_items.dart';

void main() {
  group('the kind of a title', () {
    TitleTraits of({
      MediaKind kind = MediaKind.show,
      List<String>? genres,
      String? library,
      String? original,
      List<String>? countries,
    }) => TitleTraits.of(
      testMediaItem(
        kind: kind,
        title: 'Title',
        genres: genres,
        libraryTitle: library,
        originalTitle: original,
        countries: countries,
      ),
    );

    test('anime is told by its genre, its library, or being drawn in Japan', () {
      expect(of(genres: ['Anime']).kind, TitleKind.anime);
      expect(of(library: 'Anime movies', kind: MediaKind.movie).kind, TitleKind.anime);
      expect(of(genres: ['Animation'], original: '葬送のフリーレン').kind, TitleKind.anime);
      expect(of(genres: ['Animation'], countries: ['Japan']).kind, TitleKind.anime);
    });

    test('the rest is animation, a film or a series', () {
      expect(of(genres: ['Animation'], kind: MediaKind.movie).kind, TitleKind.animation);
      expect(of(genres: ['Drama'], kind: MediaKind.movie).kind, TitleKind.movie);
      expect(of(genres: ['Drama']).kind, TitleKind.series);
      expect(of().kind, TitleKind.series);
    });

    test('the language it was made in is known only where it is certain', () {
      expect(of(genres: ['Anime']).original, 'ja');
      expect(of(original: '오징어 게임').original, 'ko');
      expect(of(countries: ['United States of America', 'GB']).original, 'en');
      expect(of(countries: ['United States of America', 'Japan']).original, isNull);
      expect(of(countries: ['Belgium']).original, isNull);
      expect(of().original, isNull);
    });
  });

  group('a track', () {
    TrackTaste? sound(String? code, [String? title]) =>
        TrackTaste.ofAudio(AudioTrack(id: '1', language: code, title: title));
    TrackTaste? words(String? code, [String? title, bool forced = false]) =>
        TrackTaste.ofSubtitle(SubtitleTrack(id: '1', language: code, title: title, isForced: forced));

    test('is known by its language, however that is written', () {
      for (final code in ['jpn', 'ja', 'JA-JP']) {
        expect(sound(code), const TrackTaste('ja'), reason: code);
      }
      expect(sound(null, 'Japanese 2.0'), const TrackTaste('ja'));
      expect(sound(null, '日本語'), const TrackTaste('ja'));
      expect(sound('und'), isNull);
      expect(sound(null), isNull);
    });

    test('keeps the region where a language is dubbed twice', () {
      expect(sound('por', 'Português (Brasil)'), const TrackTaste('pt', region: 'BR'));
      expect(sound('pt-BR'), const TrackTaste('pt', region: 'BR'));
      expect(sound('pob'), const TrackTaste('pt', region: 'BR'));
      expect(words('por', 'European'), const TrackTaste('pt', region: 'PT'));
      expect(words('spa', 'Latin American'), const TrackTaste('es', region: '419'));
      expect(sound('por'), const TrackTaste('pt'));
    });

    test('with people talking over the film is never a choice of language', () {
      expect(sound('eng', 'Director commentary'), isNull);
    });

    test('says what it is for', () {
      expect(words('eng', 'Signs & Songs')?.use, TrackUse.signs);
      expect(words('eng', null, true)?.use, TrackUse.signs);
      expect(words('eng', 'SDH')?.use, TrackUse.deaf);
      expect(sound('eng', 'Audio Description')?.use, TrackUse.described);
    });
  });

  test('a taste survives being written down', () {
    for (final taste in const [
      TrackTaste('ja'),
      TrackTaste('pt', region: 'BR'),
      TrackTaste('es', region: '419', use: TrackUse.deaf),
      TrackTaste.off,
      TrackTaste.original,
      TrackTaste.onlySigns,
    ]) {
      expect(TrackTaste.decode(taste.encode()), taste);
    }
    expect(TrackTaste.decode(''), isNull);
    expect(TrackTaste.decode(5), isNull);
  });

  test('the best row is the right region first, and the server\'s where it does not matter', () {
    MediaSubtitleTrack row(int id, String code, {String? title}) =>
        MediaSubtitleTrack(id: id, languageCode: code, title: title, selected: false, forced: false);
    final rows = [
      row(1, 'eng'),
      row(2, 'por', title: 'Brazilian'),
      row(3, 'por', title: 'European'),
      row(4, 'por', title: 'European SDH'),
    ];
    int? best(TrackTaste taste, {int? chosen}) =>
        taste.bestOf(rows, TrackTaste.ofSubtitleRow, chosen: rows.where((row) => row.id == chosen).firstOrNull)?.id;
    expect(best(const TrackTaste('pt', region: 'PT')), 3);
    expect(best(const TrackTaste('pt', region: 'PT', use: TrackUse.deaf)), 4);
    expect(best(const TrackTaste('pt', region: 'BR')), 2);
    expect(best(const TrackTaste('pt'), chosen: 3), 3);
    expect(best(const TrackTaste('fr')), isNull);
    expect(best(TrackTaste.onlySigns), isNull);
  });
}
