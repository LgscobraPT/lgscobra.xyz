import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/people/people.dart';
import 'package:plezy/people/scenes.dart';
import 'package:plezy/screens/people/page/scene_picker.dart';
import 'package:plezy/screens/people/page/scene_strip.dart';
import 'package:plezy/services/jellyfin_client.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/theme/mono_theme.dart';

import '../../../test_helpers/people_fakes.dart';
import '../../../test_helpers/prefs.dart';

final _film = MediaItem.jellyfin(
  id: 'f1',
  kind: MediaKind.movie,
  serverId: 'srv-1',
  title: 'Film',
  durationMs: const Duration(minutes: 96).inMilliseconds,
);
final _series = MediaItem.jellyfin(id: 's1', kind: MediaKind.show, serverId: 'srv-1', title: 'Harbour Lights');

MediaItem _season(int number) => MediaItem.jellyfin(
  id: 'season-$number',
  kind: MediaKind.season,
  serverId: 'srv-1',
  title: number == 0 ? 'Specials' : 'Season $number',
  index: number,
);

MediaItem _episode(int season, int number) => MediaItem.jellyfin(
  id: 'e$season-$number',
  kind: MediaKind.episode,
  serverId: 'srv-1',
  title: 'Chapter $number of $season',
  grandparentId: 's1',
  grandparentTitle: 'Harbour Lights',
  parentIndex: season,
  index: number,
  durationMs: const Duration(minutes: 24).inMilliseconds,
);

void main() {
  late FakeScenes server;
  late Map<String, List<MediaItem>> children;
  Scene? chosen;
  final met = <String>[];

  setUp(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    resetSharedPreferencesForTest();
    await SettingsService.getInstance();
    server = FakeScenes();
    chosen = null;
    met.clear();
    children = {
      's1': [_season(0), _season(1), _season(2)],
      'season-0': [_episode(0, 1)],
      'season-1': [_episode(1, 1), _episode(1, 2)],
      'season-2': [_episode(2, 1)],
    };
  });

  /// Lets pictures be read, which takes real time.
  Future<void> settle(WidgetTester tester, {int times = 8}) async {
    for (var i = 0; i < times; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
      await tester.pump(const Duration(milliseconds: 120));
    }
  }

  Future<void> show(
    WidgetTester tester, {
    Size size = const Size(1280, 800),
    double text = 1,
    Scene? now,
    MediaItem? title,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          navigatorKey: navigator,
          theme: monoTheme(MonoPalette.cobra),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)),
            child: child!,
          ),
          home: const Scaffold(),
        ),
      ),
    );
    navigator.currentState!
        .push(
          MaterialPageRoute<Scene>(
            builder: (_) => ScenePicker(
              source: server,
              client: _Library(children),
              person: const Person(id: 'a', name: 'Alex', isMe: true),
              suggestions: [_film, _series],
              onMeet: (title) => met.add(title.id),
              now: now,
              title: title,
              load: FakeScenes.load,
            ),
          ),
        )
        .then((scene) => chosen = scene)
        .ignore();
    await settle(tester);
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await settle(tester, times: 2);
    await tester.pump(const Duration(seconds: 2));
  }

  void pickerTest(String what, Future<void> Function(WidgetTester tester) body) => testWidgets(what, (tester) async {
    await body(tester);
    await close(tester);
  });

  Finder card(String id) => find.byKey(ValueKey(id));
  Duration shownAt(WidgetTester tester) => tester.widget<SceneStrip>(find.byType(SceneStrip).first).at;

  pickerTest('from a film to a scene with something to see', (tester) async {
    await show(tester);
    expect(find.text(t.people.banner.which), findsOneWidget);
    await tester.tap(card('f1'));
    await settle(tester, times: 14);
    expect(find.text(t.people.banner.onComputer), findsOneWidget);
    expect(find.text(t.people.banner.onPhone), findsOneWidget);
    // One of the pictures with something on it; most of these are black.
    expect(shownAt(tester), greaterThan(Duration.zero));
    await tester.tap(find.text(t.people.banner.use));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(chosen!.itemId, 'f1');
    expect(chosen!.at.inMilliseconds % Scene.step.inMilliseconds, 0);
    expect(met, ['f1'], reason: 'the page needs its name');
    expect(server.piecesAsked, containsAll(['f1/overview', 'f1/draft-${chosen!.at.inMilliseconds}']));
    expect(server.piecesAsked, isNot(contains(startsWith('f1/loop'))), reason: 'cut once it is on the page');
  });

  pickerTest('from a series to one of its episodes', (tester) async {
    await SettingsService.instance.write(SettingsService.hideSpoilers, false);
    await show(tester);
    await tester.tap(card('s1'));
    await settle(tester);
    expect(find.text(t.people.banner.episode), findsOneWidget);
    expect(card('e1-2'), findsOneWidget, reason: 'the first season, not the specials');
    expect(find.text('Chapter 1 of 1'), findsOneWidget);
    await tester.tap(find.text('Season 2'));
    await settle(tester);
    expect(card('e1-2'), findsNothing);
    await tester.tap(card('e2-1'));
    await settle(tester);
    expect(find.text('Harbour Lights · S2 E1'), findsOneWidget);
    await tester.tap(find.byTooltip(t.common.back));
    await settle(tester);
    expect(find.text(t.people.banner.episode), findsOneWidget, reason: 'back is one step back');
  });

  pickerTest('episodes not seen keep their names, for who wants that', (tester) async {
    await SettingsService.instance.write(SettingsService.hideSpoilers, true);
    await show(tester);
    await tester.tap(card('s1'));
    await settle(tester);
    expect(card('e1-2'), findsOneWidget);
    expect(find.text('Chapter 2 of 1'), findsNothing);
    expect(find.text('Chapter 1 of 1'), findsOneWidget, reason: 'the first one gives nothing away');
  });

  pickerTest('a scene that is there is where it goes on from', (tester) async {
    const now = Scene(itemId: 'f1', at: Duration(minutes: 12), focus: 0.2);
    await show(tester, now: now, title: _film);
    expect(find.text(t.people.banner.scene), findsOneWidget);
    expect(shownAt(tester), const Duration(minutes: 12));
    expect(server.piecesAsked, contains('f1/draft-720000'));
    await tester.tap(find.text(t.people.banner.use));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(chosen, now);
  });

  pickerTest('another moment on the strip, by hand and by keys', (tester) async {
    await show(
      tester,
      now: const Scene(itemId: 'f1', at: Duration(minutes: 12)),
      title: _film,
    );
    final strip = find.byType(SceneStrip).first;
    await tester.tapAt(tester.getCenter(strip));
    await settle(tester);
    expect((shownAt(tester) - const Duration(minutes: 48)).abs(), lessThan(const Duration(minutes: 1)));
    final before = shownAt(tester);
    await tester.drag(strip, const Offset(120, 0));
    await settle(tester);
    expect(shownAt(tester), greaterThan(before));

    await tester.drag(strip, const Offset(3000, 0));
    await settle(tester);
    expect(shownAt(tester), const Duration(minutes: 96) - Scene.room, reason: 'a scene needs its eight seconds');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await settle(tester, times: 2);
  });

  pickerTest('what shows on a phone goes with the finger', (tester) async {
    await show(
      tester,
      now: const Scene(itemId: 'f1', at: Duration(minutes: 12)),
      title: _film,
    );
    await tester.drag(find.byTooltip(t.people.banner.moveHint), const Offset(60, 0));
    await tester.pump();
    await tester.tap(find.text(t.people.banner.use));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(chosen!.focus, lessThan(0.5));
  });

  pickerTest('says so when nothing can be cut, and leads to other titles', (tester) async {
    server.states['overview'] = SceneState.failed;
    await show(tester);
    await tester.tap(card('f1'));
    await settle(tester);
    expect(find.text(t.people.banner.noScenes), findsOneWidget);
    await tester.tap(find.text(t.people.banner.other));
    await settle(tester);
    expect(find.text(t.people.banner.which), findsOneWidget);
  });

  pickerTest('Escape leaves without a scene', (tester) async {
    await show(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(ScenePicker), findsNothing);
    expect(chosen, isNull);
  });

  for (final (size, text) in const [
    (Size(320, 640), 1.0),
    (Size(390, 844), 1.6),
    (Size(844, 390), 1.0),
    (Size(960, 540), 1.0),
    (Size(1280, 720), 1.0),
    (Size(1920, 1080), 1.3),
  ]) {
    for (final locale in [AppLocale.en, AppLocale.de]) {
      pickerTest('fits ${size.width.round()}x${size.height.round()} with text at $text in ${locale.name}', (
        tester,
      ) async {
        await tester.runAsync(() => LocaleSettings.setLocale(locale));
        await show(tester, size: size, text: text);
        expect(tester.takeException(), isNull);
        await tester.tap(card('s1'));
        await settle(tester);
        expect(tester.takeException(), isNull);
        await tester.tap(card('e1-1'));
        await settle(tester);
        expect(tester.takeException(), isNull);
        if (size.height >= 640) {
          expect(
            tester.getRect(find.text(t.people.banner.use)).bottom,
            lessThan(size.height),
            reason: 'seen without scrolling',
          );
        }
      });
    }
  }
}

class _Library implements JellyfinClient {
  _Library(this.children);

  final Map<String, List<MediaItem>> children;

  @override
  Future<List<MediaItem>> fetchChildren(String parentId) async => children[parentId] ?? const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
