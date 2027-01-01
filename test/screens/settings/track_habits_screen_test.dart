import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/mpv/mpv.dart';
import 'package:plezy/screens/settings/track_habits_screen.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/services/storage_service.dart';
import 'package:plezy/tracks/track_habits.dart';
import 'package:plezy/tracks/track_taste.dart';
import 'package:provider/provider.dart';

import '../../test_helpers/media_items.dart';
import '../../test_helpers/prefs.dart';
import '../../test_helpers/theme.dart';

/// Lets a change reach the server, which it waits with.
Future<void> _send(WidgetTester tester) => tester.pump(const Duration(seconds: 6));

void main() {
  setUp(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    await SettingsService.getInstance();
  });

  Future<TrackHabits> pump(WidgetTester tester, {Size size = const Size(1200, 900)}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    final habits = TrackHabits(
      profileId: 'viewer',
      prefs: (await tester.runAsync(StorageService.getInstance))!.prefs,
      store: () => null,
      isOn: () => SettingsService.instance.read(SettingsService.learnTrackHabits),
    );
    addTearDown(habits.dispose);
    await tester.pumpWidget(
      InputModeTracker(
        child: ChangeNotifierProvider.value(
          value: habits,
          child: MaterialApp(
            theme: ThemeData(extensions: const [testMonoTokens]),
            home: const TrackHabitsScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return habits;
  }

  /// As if Japanese with Portuguese subtitles had been picked in an anime.
  Future<void> pickInAnAnime(WidgetTester tester, TrackHabits habits) async {
    final show = testMediaItem(id: 'show', kind: MediaKind.show, title: 'Sky Courier', genres: ['Anime']);
    habits.meet(show);
    await tester.runAsync(
      () => habits.chose(
        show,
        pressedAudio: true,
        pressedSubtitle: true,
        audio: const AudioTrack(id: '2', language: 'jpn'),
        subtitle: const SubtitleTrack(id: '1', language: 'por'),
        sounds: const [
          AudioTrack(id: '1', language: 'eng'),
          AudioTrack(id: '2', language: 'jpn'),
        ],
        hasSubtitles: true,
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('says what was learned, and where', (tester) async {
    final habits = await pump(tester);
    expect(find.text('Nothing yet'), findsNWidgets(4));

    await pickInAnAnime(tester, habits);
    expect(find.text('Nothing yet'), findsNWidgets(3));
    expect(find.text('Japanese'), findsOneWidget);
    expect(find.text('日本語'), findsOneWidget);
    expect(find.text('Portuguese subtitles'), findsOneWidget);
    expect(find.text('Learned from Sky Courier'), findsOneWidget);
  });

  testWidgets('a kind is settled and forgotten in its card', (tester) async {
    final habits = await pump(tester);
    await tester.tap(find.text('Movies'));
    await tester.pumpAndSettle();
    // Nothing to forget yet.
    expect(find.text('Forget what it learned'), findsNothing);
    await tester.tap(find.text('English').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('No subtitles'));
    await tester.pumpAndSettle();
    expect(habits.of(TitleKind.movie).audio, const TrackTaste('en'));
    expect(habits.of(TitleKind.movie).subtitle, TrackTaste.off);
    expect(find.text('Chosen by you'), findsOneWidget);
    // Nobody chose anything for animation: it follows.
    expect(find.textContaining('Starts like your movies and series'), findsOneWidget);

    await tester.tap(find.text('Forget what it learned'));
    await tester.pumpAndSettle();
    expect(habits.of(TitleKind.movie).isEmpty, isTrue);
    expect(find.text('Nothing yet'), findsNWidgets(4));
    await _send(tester);
  });

  testWidgets('with the keyboard a card opens on its first choice, not on forgetting', (tester) async {
    final habits = await pump(tester);
    await pickInAnAnime(tester, habits);
    InputModeTracker.reportNonPointerInput();
    await tester.pump();
    Focus.of(tester.element(find.text('Learned from Sky Courier'))).requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('Forget what it learned'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(habits.of(TitleKind.anime).audio, TrackTaste.original);
    await _send(tester);
  });

  testWidgets('fits a phone, and steps back while it is switched off', (tester) async {
    await pump(tester, size: const Size(360, 1400));
    expect(tester.takeException(), isNull);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Anime'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text('Original language'), findsNothing);
  });

  testWidgets('tells why nothing starts by habit although it is on', (tester) async {
    await tester.runAsync(() => SettingsService.instance.write(SettingsService.rememberTrackSelections, false));
    await pump(tester);
    expect(find.textContaining('Waits while'), findsOneWidget);
  });
}
