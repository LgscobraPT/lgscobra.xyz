import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:plezy/database/app_database.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/intros/intro_habits.dart';
import 'package:plezy/intros/intro_skipped_button.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_source_info.dart';
import 'package:plezy/mpv/mpv.dart';
import 'package:plezy/providers/playback_state_provider.dart';
import 'package:plezy/services/keyboard_shortcuts_service.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/services/storage_service.dart';
import 'package:plezy/services/video_volume_controller.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/watch_together/providers/watch_together_provider.dart';
import 'package:plezy/widgets/video_controls/player_chrome_controller.dart';
import 'package:plezy/widgets/video_controls/video_controls.dart';
import 'package:plezy/widgets/video_controls/widgets/player_toast_indicator.dart';
import 'package:plezy/widgets/video_controls/widgets/skip_marker_button.dart';
import 'package:provider/provider.dart';

import '../test_helpers/media_items.dart';
import '../test_helpers/prefs.dart';
import '../test_helpers/theme.dart';

class _Player implements Player {
  Duration _position = Duration.zero;
  final _positions = StreamController<Duration>.broadcast();

  void emit(Duration position) {
    _position = position;
    _positions.add(position);
  }

  Future<void> close() => _positions.close();

  @override
  String get playerType => 'mpv';

  @override
  PlayerState get state =>
      PlayerState(playing: true, position: _position, duration: const Duration(minutes: 24), seekable: true);

  @override
  Future<void> seek(Duration position) async => emit(position);

  @override
  PlayerStreams get streams => PlayerStreams(
    playing: const Stream.empty(),
    completed: const Stream.empty(),
    buffering: const Stream.empty(),
    position: _positions.stream,
    duration: const Stream.empty(),
    seekable: const Stream.empty(),
    buffer: const Stream.empty(),
    volume: const Stream.empty(),
    rate: const Stream.empty(),
    tracks: const Stream.empty(),
    track: const Stream.empty(),
    log: const Stream.empty(),
    error: const Stream.empty(),
    audioDevice: const Stream.empty(),
    audioDevices: const Stream.empty(),
    bufferRanges: const Stream.empty(),
    playbackRestart: const Stream.empty(),
    playheadJump: const Stream.empty(),
    backendSwitched: const Stream.empty(),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Room extends WatchTogetherProvider {
  @override
  bool get isInSession => true;
}

/// The player with a series whose intro was skipped twice in season 1. There
/// is no server to ask for the sound, so a new season has a new opening.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Player player;
  late IntroHabits habits;
  late PlayerChromeController chrome;
  late PlayerToastController toast;
  late VideoVolumeController volume;
  late PlaybackStateProvider playbackState;
  late WatchTogetherProvider watchTogether;
  late AppDatabase database;
  late SettingsService settings;

  setUp(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    await initializeDateFormatting('en');
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    settings = await SettingsService.getInstance();
    final shortcuts = await KeyboardShortcutsService.getInstance();
    addTearDown(shortcuts.dispose);
    PlatformDetector.debugSetIsDesktopOSOverride(true);
    habits = IntroHabits(profileId: 'p', prefs: (await StorageService.getInstance()).prefs, store: () => null)
      ..skipped('series', season: 1)
      ..skipped('series', season: 1);
    database = AppDatabase.forTesting(NativeDatabase.memory());
    player = _Player();
    chrome = PlayerChromeController(initiallyVisible: false);
    toast = PlayerToastController();
    volume = VideoVolumeController(player: player, settings: settings, initialVolume: 100);
    playbackState = PlaybackStateProvider();
    watchTogether = WatchTogetherProvider();
  });

  tearDown(() async {
    PlatformDetector.debugSetIsDesktopOSOverride(null);
    volume.dispose();
    playbackState.dispose();
    watchTogether.dispose();
    chrome.dispose();
    toast.dispose();
    habits.dispose();
    await player.close();
    await database.close();
  });

  void introTest(
    String description,
    Future<void> Function(WidgetTester tester) body, {
    int season = 1,
    bool canControl = true,
  }) => testWidgets(description, (tester) async {
    await tester.pumpWidget(
      InputModeTracker(
        child: MultiProvider(
          providers: [
            Provider<AppDatabase>.value(value: database),
            Provider<IntroHabits>.value(value: habits),
            ChangeNotifierProvider<PlaybackStateProvider>.value(value: playbackState),
            ChangeNotifierProvider<WatchTogetherProvider>.value(value: watchTogether),
          ],
          child: MaterialApp(
            theme: ThemeData(platform: TargetPlatform.windows, extensions: const [testMonoTokens]),
            home: Scaffold(
              body: PlexVideoControls(
                player: player,
                volumeController: volume,
                metadata: testMediaItem(
                  id: 'episode',
                  kind: MediaKind.episode,
                  grandparentId: 'series',
                  parentIndex: season,
                ),
                initialMarkers: [MediaMarker(id: 1, type: 'intro', startTimeOffset: 20000, endTimeOffset: 110000)],
                toastController: toast,
                chromeController: chrome,
                hasFirstFrame: ValueNotifier(true),
                canNavigateMediaItems: false,
                canControl: canControl,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await body(tester);
    chrome.cancelAutoHide();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
  });

  Future<void> at(WidgetTester tester, double seconds) async {
    player.emit(Duration(milliseconds: (seconds * 1000).round()));
    await tester.pump();
    await tester.pump();
  }

  Duration position() => player.state.position;

  introTest('skips the intro by itself, says so, and the note leaves', (tester) async {
    await at(tester, 19.9);
    expect(position(), const Duration(milliseconds: 19900));
    await at(tester, 20.1);
    expect(position(), const Duration(seconds: 110));
    expect(find.byType(IntroSkippedButton), findsOneWidget);
    expect(find.byType(SkipMarkerButton), findsNothing);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 6));
    await tester.pump();
    expect(find.byType(IntroSkippedButton), findsNothing);
    expect(habits['series'].alwaysSkipped, isTrue);
  });

  introTest('goes back to the intro, and leaves it alone then', (tester) async {
    await at(tester, 20.1);
    await tester.pump(const Duration(milliseconds: 1100));
    await tester.tap(find.byType(IntroSkippedButton));
    await tester.pump();
    await tester.pump();
    expect(position(), const Duration(milliseconds: 20100));
    for (var second = 21.0; second <= 111; second++) {
      await at(tester, second);
      expect(position(), Duration(seconds: second.round()));
    }
    expect(habits['series'].alwaysSkipped, isFalse);
  });

  introTest('a press meant for the skip button does not bring the intro back', (tester) async {
    await at(tester, 20.1);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(position(), const Duration(seconds: 110));
    await tester.pump(const Duration(seconds: 1));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(position(), const Duration(milliseconds: 20100));
  });

  introTest('Back takes the note away and stays in the player', (tester) async {
    await at(tester, 20.1);
    await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonB);
    await tester.pump();
    expect(find.byType(IntroSkippedButton), findsNothing);
    expect(position(), const Duration(seconds: 110));
  });

  introTest('lets a new intro play, and says that it is new', season: 2, (tester) async {
    await at(tester, 20.1);
    expect(position(), const Duration(milliseconds: 20100));
    expect(find.byType(NewIntroLabel), findsOneWidget);
    await tester.tap(find.byType(SkipMarkerButton));
    await tester.pump();
    await tester.pump();
    expect(position(), const Duration(seconds: 110));
    expect(find.byType(NewIntroLabel), findsNothing);
    expect(habits['series'].seasons, {1, 2});
  });

  introTest('a guest in a room decides nothing', canControl: false, (tester) async {
    await at(tester, 20.1);
    expect(position(), const Duration(milliseconds: 20100));
    expect(habits['series'].skips, 2);
  });

  group('on a TV', () {
    setUp(() async {
      await TvDetectionService.getInstance(forceTv: true);
      TvDetectionService.setForceTVSync(true);
      PlatformDetector.debugSetIsDesktopOSOverride(false);
      await settings.write(SettingsService.videoPlayerNavigationEnabled, true);
    });
    tearDown(() => TvDetectionService.setForceTVSync(false));

    String? focus() => FocusManager.instance.primaryFocus?.debugLabel;

    introTest('the remote is on the note, and then on the film again', (tester) async {
      InputModeTracker.reportNonPointerInput();
      await at(tester, 20.1);
      await at(tester, 110.5);
      await tester.pump();
      expect(focus(), 'SkipMarkerButton');
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 6));
      await tester.pump();
      expect(find.byType(IntroSkippedButton), findsNothing);
      expect(focus(), 'PlayerSurface');
    });

    introTest('OK on the note goes back to the intro', (tester) async {
      InputModeTracker.reportNonPointerInput();
      await at(tester, 20.1);
      await tester.pump(const Duration(milliseconds: 1100));
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      await tester.pump();
      expect(position(), const Duration(milliseconds: 20100));
    });
  });

  group('in a room', () {
    setUp(() {
      watchTogether.dispose();
      watchTogether = _Room();
    });

    introTest('what one of them always skips plays for all', (tester) async {
      await at(tester, 20.1);
      expect(position(), const Duration(milliseconds: 20100));
      await tester.tap(find.byType(SkipMarkerButton));
      await tester.pump();
      await tester.pump();
      expect(position(), const Duration(seconds: 110));
      expect(habits['series'].skips, 2);
    });
  });

  group('switched off', () {
    setUp(() => settings.write(SettingsService.skipIntroByHabit, false));

    introTest('only the button is there', (tester) async {
      await at(tester, 20.1);
      expect(position(), const Duration(milliseconds: 20100));
      expect(find.byType(SkipMarkerButton), findsOneWidget);
    });
  });
}
