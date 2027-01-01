import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_source_info.dart';
import 'package:plezy/mpv/mpv.dart';
import 'package:plezy/services/player_sync_offsets.dart';
import 'package:plezy/services/scoped_player_prefs.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/subtitle_sync/subtitle_sync.dart';
import 'package:plezy/subtitle_sync/voice_source.dart';
import 'package:plezy/utils/media_server_http_client.dart';

import '../test_helpers/media_items.dart';
import '../test_helpers/prefs.dart';
import 'made_up_film.dart';

void main() {
  final film = MadeUpFilm();
  late _Player player;
  late _Server server;
  late MediaItem item;
  MediaSubtitleTrack? track;
  late SubtitleSync sync;
  late int ended;

  MediaSubtitleTrack subtitles(int id, {String codec = 'subrip'}) =>
      MediaSubtitleTrack(id: id, index: id, codec: codec, languageCode: 'eng', selected: true, forced: false);

  setUp(() async {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    await SettingsService.getInstance();
    SubtitleSync.breather = Duration.zero;
    player = _Player();
    server = _Server(film);
    item = testMediaItem(id: 'film', serverId: 'home');
    track = subtitles(1);
    ended = 0;
    sync = SubtitleSync(
      player: () => player,
      subject: () => SubtitleSyncSubject(
        item: item,
        sourceId: 'file',
        track: track,
        source: server,
        length: Duration(seconds: film.seconds.round()),
      ),
      onEnded: () => ended++,
    );
    PlayerSyncOffsets.of(player).subtitleFitFor = sync.fitFor;
    sync.showingChanged();
    await pumpEventQueue();
  });

  tearDown(() => sync.dispose());

  double delay() => PlayerSyncOffsets.of(player).subtitleMs / 1000;

  /// Waits for the lines to be in place, not for the check of the rest.
  Future<void> press() async {
    final over = Completer<void>();
    void listen() {
      if (sync.phase != SubtitleSyncPhase.working && !over.isCompleted) over.complete();
    }

    unawaited(sync.start());
    sync.addListener(listen);
    await over.future;
    sync.removeListener(listen);
  }

  test('one press puts late lines in place, after three short pieces', () async {
    server.text = film.srt((time) => time + 3.2);
    expect(sync.isLinedUp, isFalse);
    await press();
    expect(sync.phase, SubtitleSyncPhase.done);
    expect(delay(), closeTo(-3.2, 0.15));
    expect(player.delays.last, closeTo(-3.2, 0.15));
    expect(sync.moved.inMilliseconds, closeTo(-3200, 150));
    expect(sync.isLinedUp, isTrue);
    expect(server.heard, hasLength(3));
    expect(ended, 1);
    expect(sync.glimpse!.lines, isNotEmpty);
  });

  test('the check of the rest finds a jump, and the delay follows the film', () async {
    server.text = film.srt((time) => time < 900 ? time + 1 : time + 6);
    await sync.start();
    expect(sync.fitFor(item)!.isSteady, isFalse);
    await player.at(300);
    expect(delay(), closeTo(-1, 0.15));
    await player.at(1200);
    expect(delay(), closeTo(-6, 0.15));
    await player.at(400);
    expect(delay(), closeTo(-1, 0.15));
  });

  test('a second press puts them back', () async {
    await ScopedPlayerPrefs.write(ScopedPlayerPrefs.subtitleSyncOffset, item, 400);
    await PlayerSyncOffsets.of(player).applyFor(item);
    server.text = film.srt((time) => time + 3.2);
    await press();
    await sync.undo();
    expect(sync.phase, SubtitleSyncPhase.idle);
    expect(delay(), 0.4, reason: 'the delay set for everything is back');
    expect(sync.isLinedUp, isFalse);
  });

  test('subtitles of another film stay where they are', () async {
    server.text = MadeUpFilm(seed: 5).srt((time) => time);
    await press();
    expect(sync.phase, SubtitleSyncPhase.failed);
    expect(delay(), 0);
    expect(player.delays, isEmpty);
    expect(ended, 1);
  });

  test('a server that answers with an error fails, and can be tried again', () async {
    server.text = film.srt((time) => time + 3.2);
    server.broken = true;
    await press();
    expect(sync.phase, SubtitleSyncPhase.failed);
    server.broken = false;
    await press();
    expect(sync.phase, SubtitleSyncPhase.done);
  });

  test('says nothing more once stopped', () async {
    server.text = film.srt((time) => time + 3.2);
    final running = sync.start();
    sync.cancel();
    await running;
    expect(sync.phase, SubtitleSyncPhase.idle);
    expect(player.delays, isEmpty);
    expect(ended, 0);
  });

  test('is remembered for these subtitles only', () async {
    server.text = film.srt((time) => time + 3.2);
    await press();
    track = subtitles(2);
    sync.showingChanged();
    await pumpEventQueue();
    expect(sync.phase, SubtitleSyncPhase.idle);
    expect(delay(), 0);
    track = subtitles(1);
    sync.showingChanged();
    await pumpEventQueue();
    expect(delay(), closeTo(-3.2, 0.15));
    item = testMediaItem(id: 'next', serverId: 'home');
    sync.showingChanged();
    await pumpEventQueue();
    expect(delay(), 0);
  });

  test('a delay set by hand afterwards counts for these subtitles', () async {
    expect(await sync.setByHand(700), isFalse, reason: 'not lined up, so a delay like any other');
    server.text = film.srt((time) => time + 3.2);
    await press();
    expect(await sync.setByHand(-2500), isTrue);
    expect(delay(), closeTo(-2.5, 0.001));
    expect(sync.isLinedUp, isTrue);
    expect(await sync.setByHand(0), isTrue);
    expect(delay(), 0);
    expect(sync.isLinedUp, isFalse);
    expect(ScopedPlayerPrefs.resolve(ScopedPlayerPrefs.subtitleSyncOffset, item), 0);
  });

  test('is silent when its card is open, and names what stands in the way', () async {
    sync.watchers++;
    server.text = film.srt((time) => time + 3.2);
    await press();
    expect(ended, 0);

    track = subtitles(3, codec: 'pgssub');
    expect(sync.obstacle, SubtitleSyncObstacle.pictures);
    await sync.start();
    expect(sync.phase, isNot(SubtitleSyncPhase.working));
    track = null;
    expect(sync.isOffered, isFalse);
  });
}

class _Server implements VoiceSource {
  _Server(this.film);

  final MadeUpFilm film;
  String text = '';
  bool broken = false;
  final heard = <double>[];

  @override
  Future<String> subtitleText(
    String itemId,
    MediaSubtitleTrack track, {
    String? sourceId,
    AbortController? abort,
  }) async => text;

  @override
  Future<Uint8List> voices(
    String itemId, {
    required double start,
    required double seconds,
    String? sourceId,
    int? audioStreamIndex,
    AbortController? abort,
  }) async {
    if (broken) throw StateError('broken');
    heard.add(start);
    return adpcmWav(film.sound(start, seconds));
  }
}

class _Player implements Player {
  final delays = <double>[];
  final _positions = StreamController<Duration>.broadcast();
  PlayerState _state = const PlayerState();

  Future<void> at(double seconds) async {
    final position = Duration(milliseconds: (seconds * 1000).round());
    _state = PlayerState(position: position);
    _positions.add(position);
    await pumpEventQueue();
  }

  @override
  PlayerState get state => _state;

  @override
  PlayerStreams get streams => _Streams(_positions.stream);

  @override
  Future<void> setProperty(String name, String value) async {
    if (name == PlayerSyncOffsets.subtitleProperty) delays.add(double.parse(value));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Streams implements PlayerStreams {
  _Streams(this.position);

  @override
  final Stream<Duration> position;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
