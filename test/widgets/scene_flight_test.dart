import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_source_info.dart';
import 'package:plezy/services/scrub_preview_source.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/services/video_volume_controller.dart';
import 'package:plezy/watch_together/providers/watch_together_provider.dart';
import 'package:plezy/widgets/video_controls/desktop_video_controls.dart';
import 'package:plezy/widgets/video_controls/models/track_controls_state.dart';
import 'package:plezy/widgets/video_controls/player_chrome_controller.dart';
import 'package:plezy/widgets/video_controls/scene_flight/scene_flight.dart';
import 'package:plezy/widgets/video_controls/scene_flight/scene_strip.dart';
import 'package:plezy/widgets/video_controls/widgets/player_title_block.dart';
import 'package:plezy/widgets/video_controls/widgets/scrub_preview.dart';
import 'package:plezy/widgets/video_controls/widgets/timeline_slider.dart';
import 'package:provider/provider.dart';

import '../test_helpers/media_items.dart';
import '../test_helpers/prefs.dart';
import '../test_helpers/theme.dart';
import '../test_helpers/watch_together_fakes.dart';

const _second = Duration(seconds: 1);
const _step = Duration(seconds: 10);

class _Sheet extends ImageProvider<_Sheet> {
  const _Sheet();

  @override
  Future<_Sheet> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_Sheet key, ImageDecoderCallback decode) {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawPaint(Paint()..color = Colors.blue);
    return OneFrameImageStreamCompleter(
      SynchronousFuture(ImageInfo(image: recorder.endRecording().toImageSync(320, 180))),
    );
  }
}

/// A film with a picture every ten seconds.
class _Scenes implements ScrubPreviewSource {
  List<Duration> brought = const [];

  @override
  bool get isAvailable => true;

  @override
  Duration? get step => _step;

  @override
  ScrubFrame? frameAt(Duration time) => const SheetScrubFrame(
    sheet: _Sheet(),
    tileColumn: 0,
    tileRow: 0,
    sheetColumns: 1,
    sheetRows: 1,
    sourceTileSize: Size(320, 180),
  );

  @override
  ScrubFrame? getFrame(Duration time, {bool lineIsFree = true}) => frameAt(time);

  @override
  void bring(List<Duration> times) => brought = times;

  @override
  Future<bool> loadAhead(Duration near, {bool lineIsFree = true}) async => false;

  @override
  void dispose() {}
}

void main() {
  setUpAll(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    await initializeDateFormatting('en');
  });

  late FakeSyncPlayer player;
  late PlayerChromeController chrome;
  late _Scenes scenes;
  late List<Duration> seeks;
  late List<Duration> ends;

  /// The controls of a film of 45 minutes, in its tenth, and the strip under
  /// them.
  Future<Rect> show(WidgetTester tester, {bool pictures = true, bool keys = false}) async {
    tester.view.physicalSize = const Size(1200, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    player = FakeSyncPlayer(position: const Duration(minutes: 10));
    chrome = PlayerChromeController();
    scenes = _Scenes();
    seeks = [];
    ends = [];
    final volume = VideoVolumeController(
      player: player,
      settings: await SettingsService.getInstance(),
      initialVolume: 100,
    );
    final together = WatchTogetherProvider();
    addTearDown(() async {
      volume.dispose();
      together.dispose();
      chrome.dispose();
      await player.dispose();
    });
    final chapters = [
      MediaChapter(id: 1, startTimeOffset: 0, endTimeOffset: 1200000, title: 'One'),
      MediaChapter(id: 2, startTimeOffset: 1200000, endTimeOffset: 2700000, title: 'Two'),
    ];
    await tester.pumpWidget(
      ChangeNotifierProvider<WatchTogetherProvider>.value(
        value: together,
        child: MaterialApp(
          theme: ThemeData(extensions: const [testMonoTokens]),
          home: Scaffold(
            body: Stack(
              fit: StackFit.expand,
              children: [
                SceneStrip(flight: chrome.flight, scenes: pictures ? scenes : null, player: player, chapters: chapters),
                DesktopVideoControls(
                  chromeController: chrome,
                  useDpadNavigation: keys,
                  player: player,
                  volumeController: volume,
                  metadata: testMediaItem(title: 'Tide'),
                  onPlayPause: () {},
                  chapters: chapters,
                  chaptersLoaded: true,
                  seekTimeSmall: 10,
                  onSeek: seeks.add,
                  onSeekEnd: ends.add,
                  getReplayIcon: (_) => Icons.replay,
                  getForwardIcon: (_) => Icons.forward_10,
                  trackControlsState: const TrackControlsState(canControl: true),
                  thumbnailDataBuilder: pictures ? scenes.getFrame : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return tester.getRect(find.byType(TimelineSlider));
  }

  /// Lets [time] go by, a picture of the screen after the other.
  Future<void> watch(WidgetTester tester, [Duration time = _second]) async {
    for (var gone = Duration.zero; gone < time; gone += const Duration(milliseconds: 16)) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  Duration at(Rect bar, double x) => const Duration(minutes: 45) * ((x - bar.left) / bar.width);

  Matcher near(Duration time, Duration by) =>
      isA<Duration>().having((it) => (it - time).abs(), 'away from $time', lessThanOrEqualTo(by));

  Future<TestGesture> press(WidgetTester tester, Offset where) =>
      tester.startGesture(where, kind: PointerDeviceKind.mouse);

  final strip = find.descendant(of: find.byType(SceneStrip), matching: find.byType(CustomPaint));

  double seen(WidgetTester tester, Finder what) => tester
      .widget<AnimatedOpacity>(
        find
            .descendant(
              of: find.ancestor(of: what, matching: find.byType(MakesWayForPreview)),
              matching: find.byType(AnimatedOpacity),
            )
            .first,
      )
      .opacity;

  testWidgets('a click on the bar goes there at once, also one that slips', (tester) async {
    final bar = await show(tester);
    final mouse = await press(tester, bar.center);
    expect(seeks, [near(at(bar, bar.center.dx), _second)]);
    await mouse.moveBy(const Offset(3, 0));
    await tester.pump();
    expect(chrome.flight.phase, SceneFlightPhase.idle);
    await mouse.up();
    await tester.pump();
    expect(seeks, hasLength(1));
    expect(ends, seeks);
  });

  testWidgets('dragging flies, and the film goes on with the scene in the middle', (tester) async {
    final bar = await show(tester);
    final mouse = await press(tester, bar.center);
    await mouse.moveBy(const Offset(40, 0));
    await watch(tester, _second ~/ 4);
    expect(chrome.flight.isFlying, isTrue);
    expect(seen(tester, find.byType(PlayerTitleBlock)), 0);
    expect(find.byType(ScrubPreview), findsNothing, reason: 'the scene is large enough');
    await mouse.moveBy(const Offset(200, 0));
    await watch(tester, _second * 2);
    final target = at(bar, bar.center.dx + 240);
    final scene = chrome.flight.scene.value;
    expect(scene, near(target, _step));
    expect(scene.inSeconds % 10, 5, reason: 'where its picture was taken');
    expect(chrome.flight.motion!.isStill, isTrue);
    expect(scenes.brought.first, scene);
    expect(find.text('Two'), findsOneWidget);
    expect(seeks, hasLength(1), reason: 'the film waits');
    expect(ends, isEmpty);

    await mouse.up();
    await tester.pump();
    expect(ends, [scene]);
    expect(chrome.flight.phase, SceneFlightPhase.landing);
    await watch(tester, _second);
    expect(chrome.flight.phase, SceneFlightPhase.landing, reason: 'the film is not there yet');
    await player.seek(const Duration(minutes: 2));
    await watch(tester, _second ~/ 4);
    expect(chrome.flight.phase, SceneFlightPhase.landing, reason: 'that was where the bar was pressed');
    await player.seek(scene);
    await watch(tester, _second ~/ 2);
    expect(chrome.flight.phase, SceneFlightPhase.idle);
    expect(strip, findsNothing);
    expect(seen(tester, find.byType(PlayerTitleBlock)), 1);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('the scene does not stay for a film that never says it is there', (tester) async {
    final bar = await show(tester);
    final mouse = await press(tester, bar.center);
    await mouse.moveBy(const Offset(100, 0));
    await watch(tester);
    await mouse.up();
    await watch(tester, _second * 2.5);
    expect(chrome.flight.phase, SceneFlightPhase.idle);
  });

  testWidgets('further up it goes slower, and back on the bar it follows the hand', (tester) async {
    final bar = await show(tester);
    final mouse = await press(tester, bar.center);
    await mouse.moveBy(const Offset(20, 0));
    await watch(tester);
    final before = chrome.flight.scene.value;
    await mouse.moveBy(const Offset(0, -400));
    await watch(tester);
    expect(chrome.flight.scene.value, near(before, _step), reason: 'straight up only shows what lies between');
    await mouse.moveBy(const Offset(160, 0));
    await watch(tester);
    final moved = chrome.flight.scene.value - before;
    expect(moved, greaterThan(Duration.zero));
    expect(moved, lessThan(at(bar, bar.left + 160) ~/ 8));
    await mouse.moveBy(const Offset(0, 400));
    await mouse.moveBy(const Offset(40, 0));
    await watch(tester);
    expect(chrome.flight.scene.value, near(at(bar, bar.center.dx + 220), _step));
    await mouse.up();
    await watch(tester, _second * 2.5);
  });

  testWidgets('called off, the film is back where it was', (tester) async {
    final bar = await show(tester);
    final mouse = await press(tester, bar.center);
    await mouse.moveBy(const Offset(100, 0));
    await watch(tester, _second ~/ 2);
    expect(strip, findsOneWidget);
    chrome.flight.leave();
    await watch(tester, _second ~/ 2);
    expect(chrome.flight.phase, SceneFlightPhase.idle);
    expect(strip, findsNothing);
    expect(ends, [const Duration(minutes: 10)]);
    await mouse.moveBy(const Offset(50, 0));
    await mouse.up();
    await tester.pump();
    expect(ends, hasLength(1));
    expect(seeks, hasLength(1));
  });

  testWidgets('a press while the last scene still grows goes elsewhere at once', (tester) async {
    final bar = await show(tester);
    final mouse = await press(tester, bar.center);
    await mouse.moveBy(const Offset(100, 0));
    await watch(tester);
    await mouse.up();
    await watch(tester, _second ~/ 10);
    expect(chrome.flight.phase, SceneFlightPhase.landing);
    final again = await press(tester, bar.centerLeft + const Offset(100, 0));
    await watch(tester, _second ~/ 2);
    expect(chrome.flight.phase, SceneFlightPhase.idle);
    expect(seeks.last, near(at(bar, bar.left + 100), _second));
    await again.up();
    await tester.pump();
    expect(ends.last, seeks.last);
  });

  testWidgets('the small picture is back under the mouse after a flight', (tester) async {
    final bar = await show(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: bar.center - const Offset(10, 0));
    addTearDown(mouse.removePointer);
    await mouse.moveTo(bar.center);
    await mouse.down(bar.center);
    await mouse.moveBy(const Offset(150, 0));
    await watch(tester);
    await mouse.up();
    await watch(tester, _second * 2.5);
    expect(tester.widget<ScrubPreview>(find.byType(ScrubPreview)).x, closeTo(bar.width / 2 + 150, 1));
  });

  testWidgets('without pictures the bar works as it always did', (tester) async {
    final bar = await show(tester, pictures: false);
    final mouse = await press(tester, bar.center);
    await mouse.moveBy(const Offset(50, 0));
    await mouse.moveBy(const Offset(50, 0));
    await tester.pump();
    expect(chrome.flight.phase, SceneFlightPhase.idle);
    expect(seeks, hasLength(3));
    await mouse.up();
    expect(ends, [near(at(bar, bar.center.dx + 100), _second)]);
  });

  group('a key held on the bar', () {
    Future<void> hold(WidgetTester tester) async {
      await show(tester, keys: true);
      tester.widget<TimelineSlider>(find.byType(TimelineSlider)).focusNode!.requestFocus();
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
      await watch(tester, _second ~/ 10);
      expect(chrome.flight.isFlying, isFalse, reason: 'one press is one step');
      for (var i = 0; i < 20; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowRight);
        await watch(tester, _second ~/ 20);
      }
      expect(chrome.flight.isFlying, isTrue);
      expect(ends, isEmpty);
    }

    testWidgets('flies, and letting go lands', (tester) async {
      await hold(tester);
      final scene = chrome.flight.scene.value;
      expect(scene, greaterThan(const Duration(minutes: 13)));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(ends, [scene]);
      await watch(tester, _second * 2.5);
      expect(chrome.flight.phase, SceneFlightPhase.idle);
    });

    testWidgets('called off, the film stays where it was', (tester) async {
      await hold(tester);
      chrome.flight.leave();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
      await watch(tester);
      expect(chrome.flight.phase, SceneFlightPhase.idle);
      expect(ends, isEmpty);
    });
  });
}
