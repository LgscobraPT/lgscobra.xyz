import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/services/video_volume_controller.dart';
import 'package:plezy/watch_together/providers/watch_together_provider.dart';
import 'package:plezy/widgets/video_controls/desktop_video_controls.dart';
import 'package:plezy/widgets/video_controls/models/track_controls_state.dart';
import 'package:plezy/widgets/video_controls/pause_screen/pause_screen_scope.dart';
import 'package:plezy/widgets/video_controls/widgets/player_title_block.dart';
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
    double? titleRoom,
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
      useDpadNavigation: false,
      player: player,
      volumeController: volume,
      metadata: testMediaItem(title: title),
      onPlayPause: () {},
      chapters: const [],
      chaptersLoaded: true,
      seekTimeSmall: 10,
      onSeek: (_) {},
      onSeekEnd: (_) {},
      getReplayIcon: (_) => Icons.replay,
      getForwardIcon: (_) => Icons.forward_10,
      trackControlsState: const TrackControlsState(canControl: true),
    );
    await tester.pumpWidget(
      ChangeNotifierProvider<WatchTogetherProvider>.value(
        value: together,
        child: MaterialApp(
          theme: ThemeData(extensions: const [testMonoTokens]),
          home: Scaffold(
            body: titleRoom == null
                ? controls
                : PauseScreenScope(
                    titleRoom: titleRoom,
                    time: const SizedBox(key: ValueKey('time'), width: 220, height: 100),
                    extras: const SizedBox(key: ValueKey('extras'), width: 180, height: 36),
                    child: controls,
                  ),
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
      await show(tester, width: width, title: title);
      final alone = tester.getRect(find.byType(PlayerTitleBlock));
      await show(tester, width: width, title: title, titleRoom: width / 2);
      expect(tester.takeException(), isNull, reason: reason);
      final beside = tester.getRect(find.byType(PlayerTitleBlock));
      expect(beside.bottomLeft, alone.bottomLeft, reason: reason);
      expect(beside.right, title == long ? closeTo(width / 2, 1) : alone.right, reason: reason);
      final time = tester.getRect(find.byKey(const ValueKey('time')));
      expect((time.right, time.bottom), (width, alone.bottom), reason: 'the time ends the line: $reason');
      final extras = tester.getRect(find.byKey(const ValueKey('extras')));
      expect((extras.left, extras.bottom), (beside.left, beside.top - 12), reason: 'above the title: $reason');
    }
  });
}
