import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_source_info.dart';
import 'package:plezy/services/player_sync_offsets.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/subtitle_sync/subtitle_sync.dart';
import 'package:plezy/subtitle_sync/voice_source.dart';
import 'package:plezy/utils/media_server_http_client.dart';
import 'package:plezy/widgets/video_controls/sheets/subtitle_sync_tile.dart';

import '../subtitle_sync/made_up_film.dart';
import '../test_helpers/media_items.dart';
import '../test_helpers/prefs.dart';
import '../test_helpers/theme.dart';
import '../test_helpers/watch_together_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    await SettingsService.getInstance();
  });

  SubtitleSync syncFor(WidgetTester tester, {VoiceSource? source, String codec = 'subrip'}) {
    final player = FakeSyncPlayer();
    final sync = SubtitleSync(
      player: () => player,
      subject: () => SubtitleSyncSubject(
        item: testMediaItem(id: 'film'),
        sourceId: 'film',
        track: MediaSubtitleTrack(id: 1, codec: codec, selected: true, forced: false),
        source: source,
        length: const Duration(minutes: 25),
      ),
    );
    PlayerSyncOffsets.of(player).subtitleFitFor = sync.fitFor;
    addTearDown(sync.dispose);
    return sync;
  }

  Future<void> show(WidgetTester tester, SubtitleSync sync) => tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(extensions: const [testMonoTokens]),
      home: Scaffold(
        body: Center(
          child: SizedBox(width: 320, child: SubtitleSyncTile(sync: sync)),
        ),
      ),
    ),
  );

  testWidgets('goes from the offer to the result, and back', (tester) async {
    SubtitleSync.breather = const Duration(hours: 1);
    final film = MadeUpFilm();
    final sync = syncFor(tester, source: _Server(film));
    await show(tester, sync);
    expect(find.text('Line up with the voices'), findsOneWidget);
    expect(find.byType(VoicesAndLines), findsNothing);

    await tester.runAsync(() async {
      await tester.tap(find.byType(SubtitleSyncTile));
      await tester.pump();
      expect(find.text('Press to stop'), findsOneWidget);
      expect(find.byType(VoicesAndLines), findsOneWidget);
      for (var i = 0; i < 200 && sync.phase == SubtitleSyncPhase.working; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Subtitles lined up'), findsOneWidget);
    expect(find.text('3.2s earlier. Press to undo'), findsOneWidget);

    await tester.runAsync(() async {
      await tester.tap(find.byType(SubtitleSyncTile));
      await pumpEventQueue();
    });
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Out of sync? Press once'), findsOneWidget);
    await tester.pump(const Duration(hours: 2));
  });

  testWidgets('says why it cannot', (tester) async {
    await show(tester, syncFor(tester));
    expect(find.text('Needs the server'), findsOneWidget);
    await show(tester, syncFor(tester, source: _Server(MadeUpFilm()), codec: 'pgssub'));
    expect(find.text('Only for text subtitles'), findsOneWidget);
    await tester.tap(find.byType(SubtitleSyncTile));
    await tester.pump();
    expect(find.text('Only for text subtitles'), findsOneWidget);
  });
}

class _Server implements VoiceSource {
  _Server(this.film);

  final MadeUpFilm film;

  @override
  Future<String> subtitleText(
    String itemId,
    MediaSubtitleTrack track, {
    String? sourceId,
    AbortController? abort,
  }) async => film.srt((time) => time + 3.2);

  @override
  Future<Uint8List> voices(
    String itemId, {
    required double start,
    required double seconds,
    String? sourceId,
    AbortController? abort,
  }) async => adpcmWav(film.sound(start, seconds));
}
