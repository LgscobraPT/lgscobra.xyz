import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/screens/video_player/wakelock_controller.dart';
import 'package:plezy/screensaver/scene_reel.dart';
import 'package:plezy/screensaver/scene_relief.dart';
import 'package:plezy/screensaver/screensaver.dart';
import 'package:plezy/screensaver/screensaver_note.dart';
import 'package:plezy/screensaver/screensaver_view.dart';
import 'package:plezy/screensaver/screensaver_wait.dart';
import 'package:plezy/services/music/music_playback_service.dart';
import 'package:plezy/services/settings_service.dart';

import 'package:plezy/utils/platform_detector.dart';
import 'package:provider/provider.dart';

import '../test_helpers/media_items.dart';
import '../test_helpers/pictures.dart';
import '../test_helpers/prefs.dart';
import '../test_helpers/stub_music_playback_service.dart';
import '../test_helpers/theme.dart';

void main() {
  const names = ['Night Train', 'Low Tide', 'The Orchard'];

  /// What the page under it was told.
  late List<String> under;
  late SettingsService settings;
  late ui.Image picture;
  late int asked;

  setUpAll(initializeDateFormatting);

  setUp(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    resetSharedPreferencesForTest();
    PlatformDetector.debugSetIsDesktopOSOverride(true);
    settings = await SettingsService.getInstance();
    picture = await plainPicture();
    under = [];
    asked = 0;
  });

  tearDown(() => PlatformDetector.debugSetIsDesktopOSOverride(null));

  Future<Scene?> nextScene() async {
    final turn = asked++;
    return Scene(
      item: testMediaItem(
        id: '$turn',
        backend: MediaBackend.jellyfin,
        title: names[turn % names.length],
        year: 2020 + turn,
        backdropPaths: ['/$turn'],
      ),
      image: picture.clone(),
      relief: SceneRelief.flat(),
      path: ScenePath.forTurn(turn, focus: const Offset(0.5, 0.5), upright: false),
    );
  }

  /// Shows a page with one button under it, runs [body] and takes all away.
  Future<void> showing(
    WidgetTester tester,
    Future<void> Function() body, {
    Future<Scene?> Function()? scenes,
    MusicPlaybackService? music,
  }) async {
    final navigator = GlobalKey<NavigatorState>();
    Widget app = MaterialApp(
      theme: ThemeData(extensions: const [testMonoTokens]),
      home: Screensaver(
        navigator: navigator,
        nextScene: scenes ?? nextScene,
        child: Navigator(
          key: navigator,
          onGenerateRoute: (_) => MaterialPageRoute<void>(
            builder: (_) => Scaffold(
              body: Center(
                child: TextButton(autofocus: true, onPressed: () => under.add('pressed'), child: const Text('Play')),
              ),
            ),
          ),
        ),
      ),
    );
    if (music != null) {
      app = ChangeNotifierProvider<MusicPlaybackService>.value(value: music, child: app);
    }
    await tester.pumpWidget(app);
    await tester.pump();
    await body();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> wait(WidgetTester tester, Duration time) async {
    await tester.pump(time);
    // The picture is loaded, and comes.
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// Long enough for it to fade, not for it to come back.
  Future<void> fade(WidgetTester tester) async {
    for (var i = 0; i < 24; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  const wide = Size(1600, 900);

  Future<void> size(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('comes after three minutes without a touch, with the title and the hour', (tester) async {
    await size(tester, wide);
    await showing(tester, () async {
      await wait(tester, const Duration(minutes: 2, seconds: 50));
      expect(Screensaver.isShowing, isFalse);
      expect(asked, 0, reason: 'nothing is loaded before it is time');
      await wait(tester, const Duration(seconds: 10));
      expect(Screensaver.isShowing, isTrue);
      expect(find.text('Night Train'), findsOneWidget);
      expect(find.textContaining(RegExp(r'^\d{1,2}:\d\d')), findsOneWidget);
      // The page under it rests.
      expect(Visibility.of(tester.element(find.text('Play'))), isFalse);
    });
  });

  testWidgets('each setting counts, and off means never', (tester) async {
    await size(tester, wide);
    await settings.write(SettingsService.screensaver, ScreensaverWait.off);
    await showing(tester, () async {
      await wait(tester, const Duration(hours: 2));
      expect(Screensaver.isShowing, isFalse);
      await settings.write(SettingsService.screensaver, ScreensaverWait.one);
      await wait(tester, const Duration(minutes: 1));
      expect(Screensaver.isShowing, isTrue);
    });
  });

  testWidgets('the key that wakes it does nothing else', (tester) async {
    await size(tester, wide);
    await showing(tester, () async {
      await wait(tester, const Duration(minutes: 3));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      await fade(tester);
      expect(Screensaver.isShowing, isFalse);
      expect(under, isEmpty);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(under, ['pressed']);
    });
  });

  testWidgets('the volume leaves it alone', (tester) async {
    await size(tester, wide);
    await showing(tester, () async {
      await wait(tester, const Duration(minutes: 3));
      await tester.sendKeyEvent(LogicalKeyboardKey.audioVolumeUp);
      await fade(tester);
      expect(Screensaver.isShowing, isTrue);
    });
  });

  testWidgets('a click wakes it and is not for the page under it', (tester) async {
    await size(tester, wide);
    await showing(tester, () async {
      await wait(tester, const Duration(minutes: 3));
      await tester.tapAt(const Offset(800, 450));
      await fade(tester);
      expect(Screensaver.isShowing, isFalse);
      expect(under, isEmpty);
      await tester.tapAt(const Offset(800, 450));
      await tester.pump();
      expect(under, ['pressed']);
    });
  });

  testWidgets('a knock on the table does not wake it, a hand on the mouse does', (tester) async {
    await size(tester, wide);
    await showing(tester, () async {
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(300, 300));
      await mouse.moveTo(const Offset(301, 300));
      await wait(tester, const Duration(minutes: 3));
      expect(Screensaver.isShowing, isTrue);
      for (var knock = 0; knock < 8; knock++) {
        await mouse.moveTo(Offset(303 + knock * 3, 301), timeStamp: Duration(seconds: 1 + knock * 3));
      }
      await fade(tester);
      expect(Screensaver.isShowing, isTrue);

      // However long it stood there before.
      await mouse.moveTo(const Offset(380, 340), timeStamp: const Duration(seconds: 40));
      await fade(tester);
      expect(Screensaver.isShowing, isFalse);
      await mouse.removePointer();
    });
  });

  testWidgets('says what was on the screen, for a moment', (tester) async {
    await size(tester, wide);
    await showing(tester, () async {
      await wait(tester, const Duration(minutes: 3));
      await wait(tester, const Duration(seconds: 2));
      await tester.tapAt(const Offset(800, 450));
      await fade(tester);
      expect(find.byType(ScreensaverNote), findsOneWidget);
      expect(find.text('Night Train'), findsOneWidget);
      await tester.pump(const Duration(seconds: 9));
      await fade(tester);
      expect(find.byType(ScreensaverNote), findsNothing);
    });
  });

  group('does not come while', () {
    testWidgets('something keeps the screen on, and goes when that begins', (tester) async {
      await size(tester, wide);
      final film = WakelockController(platformToggle: (_) async {});
      // Not waited for: it runs on the clock of the test.
      addTearDown(() => unawaited(film.setEnabled(false)));
      await showing(tester, () async {
        unawaited(film.setEnabled(true));
        await wait(tester, const Duration(minutes: 30));
        expect(Screensaver.isShowing, isFalse);
        // It was watched until now: the minutes start again.
        unawaited(film.setEnabled(false));
        await wait(tester, const Duration(minutes: 2));
        expect(Screensaver.isShowing, isFalse);
        await wait(tester, const Duration(minutes: 1, seconds: 5));
        expect(Screensaver.isShowing, isTrue);

        unawaited(film.setEnabled(true));
        await fade(tester);
        expect(Screensaver.isShowing, isFalse);
        expect(find.byType(ScreensaverNote), findsNothing);
      });
    });

    testWidgets('music plays', (tester) async {
      await size(tester, wide);
      final music = _Music();
      addTearDown(music.dispose);
      await showing(tester, () async {
        await wait(tester, const Duration(minutes: 10));
        expect(Screensaver.isShowing, isFalse);
        music.plays = false;
        await wait(tester, const Duration(minutes: 3, seconds: 5));
        expect(Screensaver.isShowing, isTrue);
      }, music: music);
    });

    testWidgets('a dialog of the whole app waits for an answer', (tester) async {
      await size(tester, wide);
      await showing(tester, () async {
        unawaited(
          showDialog<void>(
            context: tester.element(find.byType(Screensaver)),
            builder: (_) => const AlertDialog(content: Text('Sure?')),
          ),
        );
        await wait(tester, const Duration(minutes: 10));
        expect(Screensaver.isShowing, isFalse);
      });
    });
  });

  testWidgets('with nothing to show it stays away by itself, and is only a clock when asked for', (tester) async {
    await size(tester, wide);
    await showing(tester, () async {
      await wait(tester, const Duration(minutes: 10));
      expect(Screensaver.isShowing, isFalse);
      Screensaver.start();
      await wait(tester, Duration.zero);
      expect(Screensaver.isShowing, isTrue);
      expect(find.textContaining(RegExp(r'^\d{1,2}:\d\d')), findsOneWidget);
    }, scenes: () async => null);
  });

  testWidgets('after a long time only the hour is left, and the device rests', (tester) async {
    await size(tester, wide);
    await showing(tester, () async {
      await wait(tester, const Duration(minutes: 3));
      await tester.pump(const Duration(minutes: 45));
      await wait(tester, const Duration(seconds: 5));
      expect(Screensaver.isShowing, isTrue);
      expect(find.byType(ScreensaverView), findsOneWidget);
      expect(find.textContaining(RegExp(r'^\d{1,2}:\d\d')), findsOneWidget);
      for (final name in names) {
        expect(find.text(name), findsNothing);
      }
      expect(tester.binding.hasScheduledFrame, isFalse);
      // Waking it then is no question about a title.
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await fade(tester);
      expect(Screensaver.isShowing, isFalse);
      expect(find.byType(ScreensaverNote), findsNothing);
    });
  });

  testWidgets('an upright phone has the hour on top and the title below', (tester) async {
    await size(tester, const Size(412, 892));
    PlatformDetector.debugSetIsDesktopOSOverride(false);
    await showing(tester, () async {
      await wait(tester, const Duration(minutes: 3));
      final hour = tester.getCenter(find.textContaining(RegExp(r'^\d{1,2}:\d\d')));
      final title = tester.getCenter(find.text('Night Train'));
      expect(hour.dy, lessThan(892 * 0.3));
      expect(title.dy, greaterThan(892 * 0.75));
      expect(hour.dx, closeTo(206, 12));
      expect(title.dx, closeTo(206, 12));
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('a TV says how to open the title, and has no note to reach', (tester) async {
    await size(tester, wide);
    TvDetectionService.debugSetAppleTVOverride(true);
    addTearDown(() => TvDetectionService.debugSetAppleTVOverride(null));
    await showing(tester, () async {
      await wait(tester, const Duration(minutes: 3));
      await wait(tester, const Duration(seconds: 2));
      expect(find.text(t.screensaver.pressOk), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await fade(tester);
      expect(Screensaver.isShowing, isFalse);
      expect(find.byType(ScreensaverNote), findsNothing);
    });
  });

  testWidgets('leaving the app puts it away', (tester) async {
    await size(tester, wide);
    addTearDown(() => tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
    await showing(tester, () async {
      await wait(tester, const Duration(minutes: 3));
      expect(Screensaver.isShowing, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await fade(tester);
      expect(Screensaver.isShowing, isFalse);
      await wait(tester, const Duration(minutes: 30));
      expect(Screensaver.isShowing, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await wait(tester, const Duration(minutes: 3, seconds: 5));
      expect(Screensaver.isShowing, isTrue);
    });
  });
}

class _Music extends StubMusicPlaybackService {
  bool plays = true;

  @override
  MusicPlaybackStatus get status => plays ? MusicPlaybackStatus.playing : MusicPlaybackStatus.paused;
}
