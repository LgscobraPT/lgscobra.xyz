import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_server_client.dart';
import 'package:plezy/media/media_source_info.dart';
import 'package:plezy/mpv/mpv.dart';
import 'package:plezy/services/storage_service.dart';
import 'package:plezy/tracks/track_habits.dart';
import 'package:plezy/tracks/track_taste.dart';

import '../test_helpers/media_items.dart';
import '../test_helpers/prefs.dart';
import '../test_helpers/viewer_store.dart';

const _ja = AudioTrack(id: '2', language: 'jpn');
const _en = AudioTrack(id: '1', language: 'eng');
const _pt = SubtitleTrack(id: '2', language: 'por');

/// Knows the titles by id and counts how often it is asked.
class _Server extends Fake implements MediaServerClient {
  _Server(List<MediaItem> titles) : _titles = {for (final title in titles) title.id: title};

  final Map<String, MediaItem> _titles;
  int asked = 0;

  @override
  Future<MediaItem?> fetchItem(String id) async {
    asked++;
    return _titles[id];
  }

  @override
  Future<MediaItem> stampLibrary(MediaItem item) async => item;
}

MediaItem _episode(String show, {int? viewOffsetMs}) => testMediaItem(
  id: '$show-1',
  kind: MediaKind.episode,
  title: 'Chapter 1',
  grandparentId: show,
  grandparentTitle: show,
  viewOffsetMs: viewOffsetMs,
);

MediaSourceInfo _file() => MediaSourceInfo(
  videoUrl: 'x',
  chapters: const [],
  audioTracks: [
    MediaAudioTrack(id: 1, languageCode: 'eng', selected: true),
    MediaAudioTrack(id: 2, languageCode: 'jpn', selected: false),
  ],
  subtitleTracks: [
    MediaSubtitleTrack(id: 3, languageCode: 'eng', selected: false, forced: false),
    MediaSubtitleTrack(id: 4, languageCode: 'por', selected: false, forced: false),
  ],
);

void main() {
  late _Server server;

  setUp(() {
    LocaleSettings.setLocaleSync(AppLocale.en);
    resetSharedPreferencesForTest();
    server = _Server([
      for (final id in ['Anime A', 'Anime B', 'Anime C'])
        testMediaItem(id: id, kind: MediaKind.show, title: id, genres: ['Anime'], libraryTitle: 'Shows'),
      testMediaItem(id: 'Show', kind: MediaKind.show, title: 'Show', genres: ['Drama'], libraryTitle: 'Shows'),
      testMediaItem(id: 'Cartoon', kind: MediaKind.movie, genres: ['Animation'], libraryTitle: 'Movies'),
    ]);
  });

  Future<TrackHabits> open({MemoryViewerStore? store, String profileId = 'viewer-1', bool isOn = true}) async =>
      TrackHabits(
        profileId: profileId,
        prefs: (await StorageService.getInstance()).prefs,
        store: () => store,
        isOn: () => isOn,
      );

  Future<HabitChange?> choose(
    TrackHabits habits,
    String show, {
    AudioTrack? audio,
    SubtitleTrack? subtitle,
    List<AudioTrack> sounds = const [_en, _ja],
  }) => habits.chose(
    _episode(show),
    pressedAudio: audio != null,
    pressedSubtitle: subtitle != null,
    audio: audio ?? _en,
    subtitle: subtitle ?? SubtitleTrack.off,
    sounds: sounds,
    hasSubtitles: true,
    client: server,
  );

  /// The rows [item] starts with, or null where nothing is changed.
  Future<(int?, int?)?> start(TrackHabits habits, MediaItem item) async {
    final planner = await habits.plannerFor(item, client: server);
    if (planner == null) return null;
    final plan = planner(_file());
    return (plan.audio?.id, plan.subtitle?.id);
  }

  test('what is picked in one anime starts the next, and leaves other series alone', () async {
    final habits = await open();
    expect(await start(habits, _episode('Anime B')), isNull);
    final changed = await choose(habits, 'Anime A', audio: _ja);
    expect(changed?.kind, TitleKind.anime);
    expect(changed?.before, 'Anime');
    await habits.chose(
      _episode('Anime A'),
      pressedSubtitle: true,
      audio: _ja,
      subtitle: _pt,
      sounds: const [_en, _ja],
      hasSubtitles: true,
      client: server,
    );
    expect(await start(habits, _episode('Anime A')), (2, 4));
    expect(await start(habits, _episode('Anime B')), (2, 4));
    expect(await start(habits, _episode('Show')), isNull);
  });

  test('picking the same again is no news', () async {
    final habits = await open();
    expect(await choose(habits, 'Anime A', audio: _ja, subtitle: _pt), isNotNull);
    expect(await choose(habits, 'Anime B', audio: _ja, subtitle: _pt), isNull);
  });

  test('an episode left half-way goes on as the server has it, except in a title with its own choice', () async {
    final habits = await open();
    await choose(habits, 'Anime A', audio: _ja);
    expect(await start(habits, _episode('Anime B', viewOffsetMs: 60000)), isNull);
    expect(await start(habits, _episode('Anime A', viewOffsetMs: 60000)), (2, null));
  });

  test('a choice kept to one title holds there alone', () async {
    final habits = await open();
    await choose(habits, 'Anime A', audio: _ja);
    habits.setOnlyHere(_episode('Anime A'), true);
    expect(await start(habits, _episode('Anime A')), (2, null));
    expect(await start(habits, _episode('Anime B')), isNull);
    // Also after another choice there.
    await choose(habits, 'Anime A', audio: _ja, subtitle: _pt);
    expect(await start(habits, _episode('Anime B')), isNull);
  });

  test('one language to hear is no choice', () async {
    final habits = await open();
    expect(await choose(habits, 'Anime A', audio: _ja, sounds: const [_ja]), isNull);
    expect(habits.of(TitleKind.anime).audio, isNull);
  });

  test('animation follows films until something is chosen in it', () async {
    final habits = await open();
    final cartoon = testMediaItem(id: 'Cartoon', kind: MediaKind.movie);
    expect(await start(habits, cartoon), isNull);
    habits.settleAudio(TitleKind.movie, const TrackTaste('ja'));
    expect(await start(habits, cartoon), (2, null));
    habits.settleAudio(TitleKind.animation, const TrackTaste('en'));
    expect(await start(habits, cartoon), (1, null));
  });

  group('the switch for all of a kind', () {
    test('is on where they start like this title, and takes it back', () async {
      final habits = await open();
      final a = _episode('Anime A');
      expect(habits.startsAllLike(a), isFalse);
      await choose(habits, 'Anime A', audio: _ja);
      expect(habits.startsAllLike(a), isTrue);
      habits.startAllLike(a, false);
      expect(habits.startsAllLike(a), isFalse);
      expect(habits.of(TitleKind.anime).isEmpty, isTrue);
      habits.startAllLike(a, true);
      expect(habits.startsAllLike(a), isTrue);
      expect(habits.of(TitleKind.anime).isSettled, isFalse);
    });

    test('goes over a longer habit at once', () async {
      final habits = await open();
      await choose(habits, 'Anime A', audio: _ja);
      await choose(habits, 'Anime B', audio: _ja);
      await choose(habits, 'Anime C', audio: _en);
      final c = _episode('Anime C');
      expect(habits.of(TitleKind.anime).audio, const TrackTaste('ja'));
      expect(habits.startsAllLike(c), isFalse);
      habits.startAllLike(c, true);
      expect(habits.startsAllLike(c), isTrue);
      expect(habits.startsAllLike(_episode('Anime A')), isFalse);
      habits.startAllLike(c, false);
      expect(habits.of(TitleKind.anime).audio, const TrackTaste('ja'));
    });
  });

  test('forgetting a kind keeps what was chosen in a title for that title', () async {
    final habits = await open();
    await choose(habits, 'Anime A', audio: _ja);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    habits.forgetKind(TitleKind.anime);
    expect(habits.of(TitleKind.anime).isEmpty, isTrue);
    expect(await start(habits, _episode('Anime B')), isNull);
    expect(await start(habits, _episode('Anime A')), (2, null));
  });

  test('switched off it neither learns nor changes anything', () async {
    final on = await open();
    await choose(on, 'Anime A', audio: _ja);
    final off = await open(isOn: false);
    expect(await choose(off, 'Anime B', audio: _ja), isNull);
    expect(await start(off, _episode('Anime B')), isNull);
  });

  test('the server is asked once what a title is', () async {
    final habits = await open();
    await choose(habits, 'Anime A', audio: _ja);
    await start(habits, _episode('Anime B'));
    await start(habits, _episode('Anime B'));
    expect(server.asked, 2);
    final again = await open();
    await start(again, _episode('Anime B'));
    expect(server.asked, 2);
  });

  test('habits are kept on the device, apart for each profile', () async {
    await choose(await open(), 'Anime A', audio: _ja);
    expect((await open()).of(TitleKind.anime).audio, const TrackTaste('ja'));
    expect((await open(profileId: 'viewer-2')).of(TitleKind.anime).isEmpty, isTrue);
  });

  test('habits follow the profile to another device, and so does forgetting them', () async {
    final store = MemoryViewerStore();
    final phone = await open(store: store);
    await choose(phone, 'Anime A', audio: _ja);
    phone.settleAudio(TitleKind.movie, const TrackTaste('en'));
    await phone.sync(force: true);

    resetSharedPreferencesForTest();
    final computer = await open(store: store);
    expect(computer.of(TitleKind.anime).isEmpty, isTrue);
    // The first title waits for what the phone learned.
    expect(await start(computer, _episode('Anime B')), (2, null));
    expect(computer.of(TitleKind.movie).audio, const TrackTaste('en'));

    await Future<void>.delayed(const Duration(milliseconds: 5));
    computer.forgetKind(TitleKind.anime);
    await computer.sync(force: true);
    await phone.sync(force: true);
    expect(phone.of(TitleKind.anime).isEmpty, isTrue);
  });

  test('nothing is written where nothing changed, and out of reach it waits', () async {
    final store = MemoryViewerStore();
    final habits = await open(store: store);
    await choose(habits, 'Anime A', audio: _ja);
    await habits.sync(force: true);
    await habits.sync(force: true);
    expect(store.writes, 1);

    final alone = await open(store: MemoryViewerStore(broken: true), profileId: 'viewer-3');
    await choose(alone, 'Anime A', audio: _ja);
    await alone.sync(force: true);
    expect(alone.of(TitleKind.anime).audio, const TrackTaste('ja'));
  });

  test('what cannot be read is left out', () async {
    final store = MemoryViewerStore()
      ..rows[TrackHabits.rowIdFor('viewer-1')] = {
        'tracks':
            '{"picks": {"a": 5, "b": {"kind": "anime", "at": 3, "audio": "ja", "audioMeant": true}}, "rules": []}',
      };
    final habits = await open(store: store);
    await habits.sync();
    expect(habits.of(TitleKind.anime).audio, const TrackTaste('ja'));
  });
}
