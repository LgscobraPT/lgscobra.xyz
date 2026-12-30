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
import 'package:plezy/widgets/video_controls/widgets/video_timeline_bar.dart';
import 'package:provider/provider.dart';

import '../../test_helpers/media_items.dart';
import '../../test_helpers/prefs.dart';
import '../../test_helpers/theme.dart';
import '../../test_helpers/watch_together_fakes.dart';

/// What the pause screen puts beside the title, among the player's buttons.
void main() {
  setUpAll(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    await initializeDateFormatting('en');
  });

  Future<void> show(
    WidgetTester tester, {
    double width = 1200,
    String title = 'The Long Tide',
    bool paused = true,
    bool keys = false,
    double? titleRoom,
    ScrubFrame? Function(Duration time)? pictures,
  }) async {
    tester.view.physicalSize = Size(width, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    final player = FakeSyncPlayer(position: const Duration(minutes: 10));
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
    final controls = DesktopVideoControls(
      useDpadNavigation: keys,
      player: player,
      volumeController: volume,
      metadata: testMediaItem(title: title),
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
      thumbnailDataBuilder: pictures,
    );
    await tester.pumpWidget(
      ChangeNotifierProvider<WatchTogetherProvider>.value(
        value: together,
        child: MaterialApp(
          theme: ThemeData(extensions: const [testMonoTokens]),
          home: Scaffold(
            body: paused
                ? PauseScreenScope(
                    titleRoom: titleRoom,
                    time: const SizedBox(key: ValueKey('time'), width: 220, height: 100),
                    scenes: Builder(
                      builder: (context) => Text(TimelineTimeShown.of(context) ? 'words gone' : 'words there'),
                    ),
                    child: controls,
                  )
                : controls,
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('a title keeps its place, and a long one makes room at its end', (tester) async {
    const long = 'A title that goes on for so long that a narrow window can never hold all of it, whatever it does';
    for (final (width, title) in const [(600.0, long), (1200.0, long), (1200.0, 'Tide')]) {
      final reason = '$width $title';
      await show(tester, width: width, title: title, paused: false);
      final alone = tester.getRect(find.byType(PlayerTitleBlock));
      await show(tester, width: width, title: title, titleRoom: width / 3);
      expect(tester.takeException(), isNull, reason: 'the scenes make do with what is left: $reason');
      final beside = tester.getRect(find.byType(PlayerTitleBlock));
      expect(beside.bottomLeft, alone.bottomLeft, reason: reason);
      expect(beside.right, title == long ? closeTo(width / 3, 1) : alone.right, reason: reason);
      final time = tester.getRect(find.byKey(const ValueKey('time')));
      expect((time.right, time.bottom), (width, alone.bottom), reason: 'the time ends the line: $reason');
      final scenes = tester.getRect(find.text('words there'));
      expect(scenes.left, greaterThan(beside.right), reason: reason);
      expect(scenes.right, lessThan(time.left), reason: reason);
    }
  });

  testWidgets('the words make way while the mouse is on the bar', (tester) async {
    await show(tester);
    expect(find.text('words there'), findsOneWidget);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    final bar = tester.getCenter(find.byType(VideoTimelineBar));
    await mouse.moveTo(bar);
    await tester.pump();
    expect(find.text('words gone'), findsOneWidget);
    await mouse.moveTo(bar - const Offset(0, 200));
    await tester.pump();
    expect(find.text('words there'), findsOneWidget);
  });

  testWidgets('and while a held arrow key shows a picture there', (tester) async {
    await show(tester, keys: true, pictures: (_) => null);
    tester.widget<VideoTimelineBar>(find.byType(VideoTimelineBar)).focusNode!.requestFocus();
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(find.text('words gone'), findsOneWidget);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('words there'), findsOneWidget);
  });

  testWidgets('they are back after the chapters took the place of the bar', (tester) async {
    await show(tester, keys: true);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.byType(VideoTimelineBar)));
    await tester.pump();
    expect(find.text('words gone'), findsOneWidget);
    tester.widget<VideoTimelineBar>(find.byType(VideoTimelineBar)).focusNode!.requestFocus();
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
    expect(find.text('words there'), findsOneWidget);
  });
}
