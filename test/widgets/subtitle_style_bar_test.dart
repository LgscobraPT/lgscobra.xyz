import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/models/subtitle_style.dart';
import 'package:plezy/mpv/mpv.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/services/subtitle_look.dart';
import 'package:plezy/widgets/overlay_sheet.dart';
import 'package:plezy/widgets/subtitle_style_gallery.dart';
import 'package:plezy/widgets/video_controls/sheets/subtitle_style_bar.dart';

import '../test_helpers/prefs.dart';
import '../test_helpers/theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SettingsService settings;
  late _FakePlayer player;
  late List<bool> opened;

  setUp(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    settings = await SettingsService.getInstance();
    player = _FakePlayer();
    opened = [];
  });

  Future<void> open(WidgetTester tester, {bool styled = false, Size size = const Size(1280, 720)}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      InputModeTracker(
        child: MaterialApp(
          theme: ThemeData(extensions: const [testMonoTokens]),
          home: OverlaySheetHost(
            child: Builder(
              builder: (context) => TextButton(
                onPressed: () =>
                    showSubtitleStyleBar(context, player: player, styled: styled, onOpenChanged: opened.add),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await _settle(tester);
  }

  Future<TestGesture> mouse(WidgetTester tester) async {
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: const Offset(640, 700));
    addTearDown(gesture.removePointer);
    return gesture;
  }

  testWidgets('the film takes the style under the mouse and gives it back', (tester) async {
    await open(tester);
    expect(opened, [true]);
    final gesture = await mouse(tester);

    await gesture.moveTo(tester.getCenter(find.text('Neon')));
    await _settle(tester);
    expect(player.properties['sub-font'], 'lgscobra neon');
    expect(settings.read(SettingsService.subtitleStyle), SubtitleStyle.classic);

    await gesture.moveTo(const Offset(640, 700));
    await _settle(tester);
    expect(player.properties['sub-font'], SubtitleLook.familyOf(SubtitleStyle.classic));
  });

  testWidgets('a pressed style stays, and the gallery too', (tester) async {
    await open(tester);

    await tester.tap(find.text('Anime'));
    await _settle(tester);
    expect(SubtitleLook.read(settings), SubtitleLook.of(SubtitleStyle.anime));
    expect(find.byType(SubtitleLookTile), findsWidgets);

    await tester.tapAt(const Offset(640, 700));
    await _settle(tester);
    expect(find.byType(SubtitleLookTile), findsNothing);
    expect(opened, [true, false]);
    expect(player.properties['sub-font'], 'lgscobra anime');
  });

  testWidgets('a look made by hand comes first', (tester) async {
    await settings.write(SettingsService.subtitleTextColor, '#FF8800');
    await open(tester);

    final tiles = tester.widgetList<SubtitleLookTile>(find.byType(SubtitleLookTile)).toList();
    expect(tiles.first.look.textColor, '#FF8800');
    expect(tiles[1].look, SubtitleLook.of(SubtitleStyle.classic));
    expect(find.text('Yours'), findsOneWidget);
  });

  testWidgets('words stand in while nobody speaks, and leave at once', (tester) async {
    await open(tester);
    double shown() => tester
        .widget<AnimatedOpacity>(
          find.ancestor(of: find.text(t.subtitleStyles.example), matching: find.byType(AnimatedOpacity)).first,
        )
        .opacity;
    expect(shown(), 1);

    player.said = 'Who goes there?';
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();
    expect(shown(), 0);

    // The next line often follows right behind.
    player.said = '';
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();
    expect(shown(), 0);
    await _settle(tester);
    expect(shown(), 1);
  });

  testWidgets('a player that cannot tell what is said gets no words', (tester) async {
    player.tells = false;
    await open(tester);
    final words = find.ancestor(of: find.text(t.subtitleStyles.example), matching: find.byType(AnimatedOpacity)).first;
    expect(tester.widget<AnimatedOpacity>(words).opacity, 0);
  });

  testWidgets('subtitles with a look of their own can keep it', (tester) async {
    await SubtitleLook.of(SubtitleStyle.neon).choose(settings);
    player.tracks = const TrackSelection(
      subtitle: SubtitleTrack(id: '1', codec: 'ass'),
    );
    for (final size in const [Size(1280, 720), Size(390, 800)]) {
      await settings.write(SettingsService.subtitleStyleOnStyled, true);
      await open(tester, styled: true, size: size);

      await tester.tap(find.text(t.subtitleStyles.onStyled));
      await _settle(tester);
      expect(settings.read(SettingsService.subtitleStyleOnStyled), isFalse);
      expect(player.properties['sub-ass-override'], settings.read(SettingsService.subAssOverride).name);
      expect(player.properties['sub-font'], SubtitleLook.familyOf(SubtitleStyle.classic));
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('plain subtitles do not ask about that', (tester) async {
    await open(tester);
    expect(find.text(t.subtitleStyles.onStyled), findsNothing);
  });
}

/// The gallery keeps listening to the film, so it never comes to rest.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

class _FakePlayer implements Player {
  final properties = <String, String>{};
  TrackSelection tracks = const TrackSelection();
  String said = '';
  bool tells = true;

  @override
  String get playerType => 'mpv';

  @override
  PlayerState get state => PlayerState(track: tracks);

  @override
  Future<void> setProperty(String name, String value) async => properties[name] = value;

  /// Nothing to say comes as null, like from the real one.
  @override
  Future<String?> getProperty(String name) async => switch (name) {
    _ when !tells => null,
    'sub-text' => said.isEmpty ? null : said,
    'sub-pos' => '100.000000',
    _ => null,
  };

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
