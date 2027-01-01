import 'dart:ui' as ui;

import 'package:flutter/material.dart' hide ThemeMode;
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/look/title_air.dart';
import 'package:plezy/look/title_light.dart';
import 'package:plezy/look/title_look_scope.dart';
import 'package:plezy/look/title_looks.dart';
import 'package:plezy/look/title_mood.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/theme/mono_tokens.dart';

import '../test_helpers/prefs.dart';

/// A picture of one colour.
Future<ImageProvider> _picture(WidgetTester tester, Color color) async =>
    (await tester.runAsync<ImageProvider>(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(color, BlendMode.src);
      final image = await recorder.endRecording().toImage(64, 40);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      return MemoryImage(bytes!.buffer.asUint8List());
    }))!;

void main() {
  late SettingsService settings;
  late ScrollController scroll;
  final page = GlobalKey();

  setUp(() async {
    resetSharedPreferencesForTest();
    TitleLooks.forget();
    settings = await SettingsService.getInstance();
    scroll = ScrollController();
    addTearDown(scroll.dispose);
  });

  TitleLookScopeState scope() => TitleLookScope.maybeOf(page.currentContext!)!;
  Color accent() => Theme.of(page.currentContext!).colorScheme.primary;
  String? lettering() => Theme.of(page.currentContext!).textTheme.displaySmall!.fontFamily;
  Color? button() => Theme.of(page.currentContext!).extension<MonoTokens>()!.fill;

  Future<void> open(WidgetTester tester, {bool givesWay = false}) => tester.pumpWidget(
    MaterialApp(
      theme: monoTheme(MonoPalette.cobra),
      home: TitleLookScope(
        child: Scaffold(
          key: page,
          body: Builder(
            builder: (context) => Stack(
              children: [
                SingleChildScrollView(controller: scroll, child: const SizedBox(height: 3000)),
                Positioned.fill(child: TitleLight(scope: TitleLookScope.maybeOf(context)!, pictureHeight: 300)),
                if (TitleAir.isWelcome(context))
                  Positioned.fill(
                    child: TitleAir(
                      scope: TitleLookScope.maybeOf(context)!,
                      pictureHeight: 300,
                      scrollController: scroll,
                      givesWay: givesWay,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  /// Lets the pictures load, which takes real time, and the page turn.
  Future<void> settle(WidgetTester tester) async {
    // Decoding goes back and forth between the engine and the test.
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
    }
    await tester.pump(const Duration(seconds: 2));
  }

  /// What runs on a page has to stop with it.
  Future<void> leave(WidgetTester tester) => tester.pumpWidget(const SizedBox());

  testWidgets('a page takes the colours and the letters of its title', (tester) async {
    final red = await _picture(tester, const Color(0xFFB3202A));
    await open(tester);
    final usual = (accent(), lettering(), button());

    scope().describe(key: 'a', still: red, poster: null, kind: (genres: ['Horror'], isAnime: false));
    await settle(tester);

    expect(lettering(), TitleMood.dread.font);
    expect(accent(), isNot(usual.$1));
    expect(button(), isNotNull);
    expect(scope().light.value, isNotNull);

    // Switched off, it looks like the rest of the app again.
    await settings.write(SettingsService.titleLooks, false);
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect((accent(), lettering(), button()), usual);
    expect(scope().look.value, isNull);
    await leave(tester);
  });

  testWidgets('a page stays as it is with the looks switched off', (tester) async {
    await settings.write(SettingsService.titleLooks, false);
    final red = await _picture(tester, const Color(0xFFB3202A));
    await open(tester);
    final usual = (accent(), lettering(), button());
    scope().describe(key: 'a', still: red, poster: null, kind: (genres: ['Horror'], isAnime: false));
    await settle(tester);
    expect((accent(), lettering(), button()), usual);
    expect(TitleLooks.knownOf('a'), isNull, reason: 'nothing is read for nobody');
    await leave(tester);
  });

  testWidgets('letters never change in front of one\'s eyes', (tester) async {
    final blue = await _picture(tester, const Color(0xFF1746A2));
    await open(tester);
    final usual = lettering();
    scope().describe(key: 'a', still: blue, poster: null, kind: null);
    await settle(tester);
    expect(lettering(), usual);

    scope().describe(key: 'a', still: blue, poster: null, kind: (genres: ['Animation'], isAnime: true));
    await settle(tester);
    expect(lettering(), TitleMood.anime.font);
    await leave(tester);

    // The next time the page has them before the server answers.
    await open(tester);
    scope().describe(key: 'a', still: blue, poster: null, kind: null);
    await tester.pump();
    await tester.pump();
    expect(lettering(), TitleMood.anime.font);
    await leave(tester);
  });

  testWidgets('an anime of any mood has the letters of an anime', (tester) async {
    final blue = await _picture(tester, const Color(0xFF1746A2));
    await open(tester);
    scope().describe(key: 'a', still: blue, poster: null, kind: (genres: ['Animation', 'Horror'], isAnime: true));
    await settle(tester);
    expect(scope().look.value!.mood, TitleMood.dread);
    expect(lettering(), TitleMood.anime.font);
    await leave(tester);
  });

  testWidgets('a picture that does not load changes nothing', (tester) async {
    await open(tester);
    final usual = (accent(), lettering());
    scope().describe(key: 'a', still: null, poster: null, kind: (genres: ['Horror'], isAnime: false));
    await settle(tester);
    expect((accent(), lettering()), usual);
    await leave(tester);
  });

  group('the air', () {
    AirPainter painter(WidgetTester tester) => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((paint) => paint.painter)
        .whereType<AirPainter>()
        .single;

    Future<void> openWith(WidgetTester tester, {bool givesWay = false}) async {
      final blue = await _picture(tester, const Color(0xFF1746A2));
      await open(tester, givesWay: givesWay);
      scope().describe(key: 'a', still: blue, poster: null, kind: (genres: ['Crime'], isAnime: false));
      await settle(tester);
    }

    testWidgets('moves, and rests out of sight', (tester) async {
      await openWith(tester);
      final time = painter(tester).time;
      var before = time.value;
      await tester.pump(const Duration(seconds: 1));
      expect(time.value, greaterThan(before));

      scroll.jumpTo(1000);
      await tester.pump();
      before = time.value;
      await tester.pump(const Duration(seconds: 1));
      expect(time.value, before);

      scroll.jumpTo(0);
      await tester.pump(const Duration(seconds: 1));
      expect(time.value, greaterThan(before));
      await leave(tester);
    });

    testWidgets('gives way to a clip', (tester) async {
      await openWith(tester, givesWay: true);
      final opacity = tester.widget<AnimatedOpacity>(
        find.descendant(of: find.byType(TitleAir), matching: find.byType(AnimatedOpacity)),
      );
      expect(opacity.opacity, 0);
      await leave(tester);
    });

    testWidgets('can be drawn in every mood, at any time', (tester) async {
      await openWith(tester);
      final sparks = scope().look.value!.sparks;
      for (final mood in TitleMood.values) {
        for (final isDark in [true, false]) {
          for (final at in [0.0, 12.3, 900.0]) {
            final recorder = ui.PictureRecorder();
            final canvas = Canvas(recorder), time = ValueNotifier(at);
            final air = AirPainter(mood: mood, sparks: sparks, time: time, isDark: isDark);
            for (final size in const [Size(1600, 700), Size(390, 420), Size.zero]) {
              air.paint(canvas, size);
            }
            time.dispose();
            recorder.endRecording().dispose();
          }
        }
      }
      await leave(tester);
    });
  });
}
