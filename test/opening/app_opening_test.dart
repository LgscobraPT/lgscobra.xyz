import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/opening/app_opening.dart';
import 'package:plezy/opening/opening_art.dart';
import 'package:plezy/opening/opening_mode.dart';
import 'package:plezy/opening/opening_painter.dart';
import 'package:plezy/opening/opening_sound.dart';
import 'package:plezy/services/settings_service.dart';

import '../test_helpers/prefs.dart';

class _Sound extends OpeningSound {
  _Sound({this.restored = false});

  final bool restored;
  final List<String> calls = [];

  @override
  void play() => calls.add('play');

  @override
  void stop() => calls.add('stop');

  @override
  Future<bool> isRestored() async => restored;
}

/// Reads the app's files as they are.
class _Files extends AssetBundle {
  @override
  Future<ByteData> load(String key) async => ByteData.sublistView(File(key).readAsBytesSync());

  @override
  Future<T> loadStructuredData<T>(String key, Future<T> Function(String value) parser) async =>
      parser(await loadString(key));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final navigator = GlobalKey<NavigatorState>();
  final focus = FocusNode();
  final keys = <LogicalKeyboardKey>[];
  var taps = 0;
  late OpeningArt art;

  setUp(() async {
    art = await OpeningArt.load(_Files());
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    keys.clear();
    taps = 0;
  });

  Future<void> start(WidgetTester tester, _Sound sound, {OpeningMode mode = OpeningMode.withSound}) async {
    await tester.runAsync(() async {
      final settings = await SettingsService.getInstance();
      await settings.write(SettingsService.openingMode, mode);
    });
    await tester.pumpWidget(
      AppOpening(
        sound: sound,
        loadArt: () async => art,
        child: MaterialApp(
          navigatorKey: navigator,
          navigatorObservers: [OpeningObserver()],
          home: Focus(
            focusNode: focus,
            autofocus: true,
            onKeyEvent: (_, event) {
              keys.add(event.logicalKey);
              return KeyEventResult.handled;
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => taps++,
              child: const Text('starting'),
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 4; i++) {
      await tester.pump();
    }
    // No frame reaches a screen in a test, so this is how long it waits for one.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
  }

  void openPage() => navigator.currentState!.push(
    PageRouteBuilder<void>(
      pageBuilder: (_, _, _) => GestureDetector(onTap: () => taps++, child: const Text('home')),
    ),
  );

  Future<void> run(WidgetTester tester, double seconds) async {
    for (var left = (seconds * 1000).round(); left > 0; left -= 50) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets('plays with its sound and opens onto the first page', (tester) async {
    final sound = _Sound();
    await start(tester, sound);
    expect(_painter(tester), isNotNull);
    expect(sound.calls, ['play']);

    await run(tester, 1);
    openPage();
    await run(tester, 1.6);
    expect(_painter(tester)!.reveal.value, 0);

    await run(tester, 0.6);
    expect(_painter(tester)!.reveal.value, greaterThan(0));

    await run(tester, 0.8);
    expect(_painter(tester), isNull);
    expect(find.text('home'), findsOneWidget);
    expect(sound.calls, ['play']);
  });

  testWidgets('large pages wait for the calm after the strike', (tester) async {
    await start(tester, _Sound());
    var calm = false;
    unawaited(AppOpening.calm().then((_) => calm = true));
    await run(tester, 1.8);
    expect(calm, isFalse);
    await run(tester, 0.4);
    expect(calm, isTrue);
    AppOpening.dismiss();
    await tester.pump();
  });

  testWidgets('waits for a page that is still loading', (tester) async {
    await start(tester, _Sound());
    AppOpening.pageLoading();
    openPage();
    await run(tester, 3.4);
    // Loading took longer than anybody waits for: it opens all the same.
    expect(_painter(tester)!.reveal.value, greaterThan(0));
    await run(tester, 1);
    expect(_painter(tester), isNull);
  });

  testWidgets('gives way to the start screen when no page comes', (tester) async {
    await start(tester, _Sound());
    await run(tester, 4);
    expect(_painter(tester), isNotNull);
    await run(tester, 0.8);
    expect(_painter(tester), isNull);
    expect(find.text('starting'), findsOneWidget);
  });

  testWidgets('a click skips it and does not reach the page', (tester) async {
    final sound = _Sound();
    await start(tester, sound);
    await run(tester, 0.4);
    openPage();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(const Offset(200, 200));
    expect(sound.calls, ['play', 'stop']);
    await run(tester, 1.1);
    expect(_painter(tester), isNull);
    expect(taps, 0);
  });

  testWidgets('keys skip it, except those of the system', (tester) async {
    final sound = _Sound();
    await start(tester, sound);
    await run(tester, 0.4);
    await tester.sendKeyEvent(LogicalKeyboardKey.audioVolumeDown);
    expect(keys, isNotEmpty);
    expect(sound.calls, ['play']);
    keys.clear();
    expect(await tester.sendKeyEvent(LogicalKeyboardKey.enter), isTrue);
    expect(sound.calls, ['play', 'stop']);
    await run(tester, 0.6);
    expect(_painter(tester), isNull);
    expect(keys, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(keys, isNotEmpty);
  });

  testWidgets('the back button skips it instead of closing the app', (tester) async {
    final sound = _Sound();
    await start(tester, sound);
    await run(tester, 0.4);
    expect(await tester.binding.handlePopRoute(), isTrue);
    expect(sound.calls, ['play', 'stop']);
    await run(tester, 0.6);
    expect(_painter(tester), isNull);
  });

  testWidgets('without sound', (tester) async {
    final sound = _Sound();
    await start(tester, sound, mode: OpeningMode.silent);
    expect(_painter(tester), isNotNull);
    expect(sound.calls, isEmpty);
    AppOpening.dismiss();
    await tester.pump();
    expect(_painter(tester), isNull);
  });

  testWidgets('turned off, or put back by Android, the app is simply there', (tester) async {
    for (final (mode, restored) in [(OpeningMode.off, false), (OpeningMode.withSound, true)]) {
      final sound = _Sound(restored: restored);
      await start(tester, sound, mode: mode);
      expect(_painter(tester), isNull);
      expect(sound.calls, isEmpty);
      await tester.tapAt(const Offset(200, 200));
      expect(taps, 1);
      taps = 0;
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('can be watched again', (tester) async {
    final sound = _Sound();
    await start(tester, sound, mode: OpeningMode.off);
    AppOpening.replay(withSound: true);
    for (var i = 0; i < 4; i++) {
      await tester.pump();
    }
    // No frame reaches a screen in a test, so this is how long it waits for one.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(sound.calls, ['play']);
    await run(tester, 2);
    expect(_painter(tester)!.shade.value, 1);
    await run(tester, 1.7);
    expect(_painter(tester), isNull);
  });

  test('takes the logo apart', () {
    expect(art.letters, hasLength('lgscobra.xyz'.length));
    expect(art.upperHalf.getBounds().top, lessThan(10));
    expect(art.lowerHalf.getBounds().bottom, greaterThan(200));
    final window = art.window.getBounds();
    expect((Offset.zero & OpeningArt.logoSize).contains(window.topLeft), isTrue);
    expect(art.cobraCells.first.getBounds().top, greaterThan(art.cobraCells.last.getBounds().top));
    art.dispose();
  });
}

OpeningPainter? _painter(WidgetTester tester) => tester
    .widgetList<CustomPaint>(find.byType(CustomPaint))
    .map((paint) => paint.painter)
    .whereType<OpeningPainter>()
    .firstOrNull;
