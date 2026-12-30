import 'dart:ui' show PointerDeviceKind;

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
import 'package:plezy/widgets/video_controls/pause_screen/pause_screen_scope.dart';
import 'package:plezy/widgets/video_controls/widgets/content_strip.dart';
import 'package:plezy/widgets/video_controls/widgets/player_title_block.dart';
import 'package:plezy/widgets/video_controls/widgets/scrub_preview.dart';
import 'package:plezy/widgets/video_controls/widgets/timeline_slider.dart';
import 'package:provider/provider.dart';

import '../test_helpers/media_items.dart';
import '../test_helpers/prefs.dart';
import '../test_helpers/theme.dart';
import '../test_helpers/watch_together_fakes.dart';

/// The title, and the time a pause puts at the end of its line, stand where
/// the picture of the timeline appears.
void main() {
  setUpAll(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    await initializeDateFormatting('en');
  });

  const time = ValueKey('time');

  Future<void> show(
    WidgetTester tester, {
    bool keys = false,
    bool Function()? pictures,
    ValueNotifier<bool>? paused,
  }) async {
    tester.view.physicalSize = const Size(1200, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    final player = FakeSyncPlayer(position: const Duration(minutes: 1));
    final volume = VideoVolumeController(
      player: player,
      settings: await SettingsService.getInstance(),
      initialVolume: 100,
    );
    final together = WatchTogetherProvider();
    addTearDown(() async {
      volume.dispose();
      together.dispose();
      await player.dispose();
    });
    final bytes = Uint8List(1);
    await tester.pumpWidget(
      ChangeNotifierProvider<WatchTogetherProvider>.value(
        value: together,
        child: MaterialApp(
          theme: ThemeData(extensions: const [testMonoTokens]),
          home: Scaffold(
            body: ValueListenableBuilder(
              valueListenable: paused ?? ValueNotifier(true),
              builder: (context, paused, controls) => PauseScreenScope(
                time: paused ? const SizedBox(key: time, width: 220, height: 60) : null,
                child: controls!,
              ),
              child: DesktopVideoControls(
                useDpadNavigation: keys,
                player: player,
                volumeController: volume,
                metadata: testMediaItem(title: 'Tide'),
                onPlayPause: () {},
                chapters: [
                  MediaChapter(id: 1, startTimeOffset: 0, endTimeOffset: 600000, title: 'One'),
                  MediaChapter(id: 2, startTimeOffset: 600000, endTimeOffset: 2700000, title: 'Two'),
                ],
                chaptersLoaded: true,
                seekTimeSmall: 10,
                onSeek: (_) {},
                onSeekEnd: (_) {},
                getReplayIcon: (_) => Icons.replay,
                getForwardIcon: (_) => Icons.forward_10,
                trackControlsState: const TrackControlsState(canControl: true),
                thumbnailDataBuilder: (_) => (pictures?.call() ?? true) ? BytesScrubFrame(bytes) : null,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  /// What is seen of the title and of the time: they come back or go in the
  /// frame after the one that moves the picture.
  Future<(double, double)> seen(WidgetTester tester) async {
    await tester.pump();
    await tester.pump();
    double of(Finder what) => tester
        .widget<AnimatedOpacity>(
          find
              .descendant(
                of: find.ancestor(of: what, matching: find.byType(MakesWayForPreview)),
                matching: find.byType(AnimatedOpacity),
              )
              .first,
        )
        .opacity;
    return (of(find.byType(PlayerTitleBlock)), of(find.byKey(time)));
  }

  Future<TestGesture> pointer(WidgetTester tester) async {
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    return mouse;
  }

  testWidgets('the title and the time make way for the picture in front of them', (tester) async {
    var there = true;
    await show(tester, pictures: () => there);
    final mouse = await pointer(tester);
    final bar = tester.getRect(find.byType(TimelineSlider));
    final besideTitle = Offset(tester.getRect(find.byType(PlayerTitleBlock)).right + 60, bar.center.dy);
    final besideTime = Offset(tester.getRect(find.byKey(time)).left - 60, bar.center.dy);

    await mouse.moveTo(bar.center);
    expect(await seen(tester), (1, 1));
    await mouse.moveTo(besideTitle);
    expect(await seen(tester), (0, 1), reason: 'half of the picture is over the title');
    await mouse.moveTo(besideTime);
    expect(await seen(tester), (1, 0));
    await mouse.moveTo(const Offset(600, 100));
    expect(await seen(tester), (1, 1));

    there = false;
    await mouse.moveTo(besideTitle);
    expect(await seen(tester), (1, 1), reason: 'the time of the place alone is beside it');
    await mouse.moveTo(besideTime);
    expect(await seen(tester), (1, 1));
    await mouse.moveTo(bar.centerLeft + const Offset(20, 0));
    expect(await seen(tester), (0, 1));
    await mouse.moveTo(bar.centerRight - const Offset(20, 0));
    expect(await seen(tester), (1, 0));
  });

  testWidgets('the time stays away when the film pauses with a picture there', (tester) async {
    final paused = ValueNotifier(false);
    addTearDown(paused.dispose);
    await show(tester, paused: paused);
    expect(find.byKey(time), findsNothing);
    final mouse = await pointer(tester);
    await mouse.moveTo(tester.getRect(find.byType(TimelineSlider)).centerRight - const Offset(20, 0));
    await tester.pump();
    paused.value = true;
    expect(await seen(tester), (1, 0));
    await mouse.moveTo(const Offset(600, 100));
    expect(await seen(tester), (1, 1));
  });

  testWidgets('also while the bar is dragged', (tester) async {
    await show(tester);
    final bar = tester.getRect(find.byType(TimelineSlider));
    final finger = await tester.startGesture(bar.center);
    expect(await seen(tester), (1, 1));
    await finger.moveTo(bar.centerLeft + const Offset(40, 0));
    expect(await seen(tester), (0, 1));
    await finger.up();
    expect(await seen(tester), (1, 1));
  });

  testWidgets('and while an arrow key is held', (tester) async {
    await show(tester, keys: true);
    tester.widget<TimelineSlider>(find.byType(TimelineSlider)).focusNode!.requestFocus();
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowRight);
    expect(await seen(tester), (0, 1));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(seconds: 1));
    expect(await seen(tester), (1, 1));
  });

  testWidgets('they are back after the chapters took the place of the bar', (tester) async {
    await show(tester, keys: true);
    final mouse = await pointer(tester);
    await mouse.moveTo(tester.getRect(find.byType(TimelineSlider)).centerLeft + const Offset(20, 0));
    expect(await seen(tester), (0, 1));
    tester.widget<TimelineSlider>(find.byType(TimelineSlider)).focusNode!.requestFocus();
    await tester.pump();
    for (var press = 0; press < 2; press++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.byType(ContentStrip), findsOneWidget);
    await mouse.moveTo(const Offset(600, 100));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(ContentStrip), findsNothing);
    expect(await seen(tester), (1, 1));
  });
}
