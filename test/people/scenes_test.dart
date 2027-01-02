import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/people/scene_film.dart';
import 'package:plezy/people/scene_sheet.dart';
import 'package:plezy/people/scenes.dart';

import '../test_helpers/people_fakes.dart';

const _scene = Scene(itemId: 'f1', at: Duration(seconds: 90), focus: 0.4);

Future<int> _colourOf(ui.Image image) async => (await image.toByteData())!.getUint32(0) >> 8;

void main() {
  late FakeScenes server;
  setUp(() => server = FakeScenes());

  group('A scene', () {
    test('is kept as text and read back', () {
      expect('$_scene', 'f1@90000@40');
      expect(Scene.parse('$_scene'), _scene);
      expect(Scene.parse('f1@90000@999')!.focus, 1);
    });

    test('is none when it cannot be read', () {
      for (final text in [null, '', 'f1', 'f1@90000', '@90000@40', 'f1@-5@40', 'f1@soon@40', 'f1@1@2@3']) {
        expect(Scene.parse(text), isNull, reason: '$text');
      }
    });
  });

  group('A piece', () {
    testWidgets('is waited for while the server makes it', (tester) async {
      server.states['loop'] = SceneState.making;
      String? address;
      unawaited(awaitScene(server, 'f1', ScenePiece.loop(_scene.at), isWanted: () => true).then((it) => address = it));
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      expect(address, isNull);
      expect(server.piecesAsked.length, inInclusiveRange(2, 5), reason: 'not without a pause');
      server.states.clear();
      await tester.pump(const Duration(seconds: 1));
      expect(address, 'https://films.test/f1/loop-90000');
    });

    testWidgets('that cannot be made is not asked for again', (tester) async {
      server.states['loop'] = SceneState.failed;
      expect(await awaitScene(server, 'f1', 'loop-1', isWanted: () => true), isNull);
      expect(server.piecesAsked, ['f1/loop-1']);
    });

    testWidgets('nobody wants is left alone', (tester) async {
      server.states['loop'] = SceneState.making;
      var isWanted = true;
      final address = awaitScene(server, 'f1', 'loop-1', isWanted: () => isWanted);
      await tester.pump();
      isWanted = false;
      await tester.pump(const Duration(seconds: 1));
      expect(await address, isNull);
      expect(server.piecesAsked, hasLength(1));
    });
  });

  group('A strip of film', () {
    test('has pictures from the middle of each part', () {
      final sheet = SceneSheet(_NoImage(), start: const Duration(minutes: 2), span: const Duration(minutes: 24));
      expect(sheet.timeOf(0), const Duration(minutes: 2, seconds: 30));
      expect(sheet.cellAt(const Duration(minutes: 2)), 0);
      expect(sheet.cellAt(const Duration(minutes: 3, seconds: 1)), 1);
      expect(sheet.cellAt(const Duration(hours: 5)), 23);
      expect(sheet.holds(const Duration(minutes: 1)), isFalse);
      expect(sheet.holds(const Duration(minutes: 25)), isTrue);
    });

    test('knows which of them show something', () async {
      final sheet = await SceneSheet.read(await FakeScenes.load('overview'), span: const Duration(minutes: 24));
      final worth = await sheet.worth();
      expect(worth, hasLength(24));
      expect(worth[13], greaterThan(0.5));
      expect(worth[20], 0, reason: 'white is no scene');
      expect(worth[0], lessThan(0.1), reason: 'nor is black');
    });
  });

  group('A film', () {
    /// Lets what is really decoded come through. The film itself waits for more
    /// than a second before it asks for the small one.
    Future<void> wait(bool Function() isDone) async {
      for (var i = 0; i < 1000 && !isDone(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    }

    test('shows its first picture, then runs over and over', () async {
      final film = SceneFilm(scene: _scene, source: server, load: FakeScenes.load);
      await wait(() => film.image != null);
      expect(film.isMoving, isFalse, reason: 'nobody looks yet');
      final seen = <int>[];
      final clock = Stopwatch()..start();
      while (clock.elapsedMilliseconds < 650) {
        film.tick();
        final colour = await _colourOf(film.image!);
        if (seen.isEmpty || seen.last != colour) seen.add(colour);
        await Future<void>.delayed(const Duration(milliseconds: 4));
      }
      expect(film.isMoving, isTrue);
      const red = 0xC82828, green = 0x28C828, blue = 0x2828C8;
      final from = seen.indexOf(red);
      expect(seen.skip(from).take(5), [red, green, blue, red, green]);
      film.dispose();
      expect(film.image, isNull);
      expect(server.piecesAsked, isNot(contains('f1/draft-90000')), reason: 'the scene itself was there');
    });

    test('stays at its first picture where nothing is to move', () async {
      final film = SceneFilm(scene: _scene, source: server, load: FakeScenes.load, moves: false);
      await wait(() => film.image != null);
      film.tick();
      expect(film.isMoving, isFalse);
      expect(server.piecesAsked, ['f1/still-90000']);
      film.dispose();
    });

    test('a small one stands in while the server cuts', () async {
      server.states['loop'] = SceneState.making;
      final film = SceneFilm(scene: _scene, source: server, load: FakeScenes.load);
      await wait(() => server.piecesAsked.contains('f1/draft-90000'));
      expect(server.piecesAsked, contains('f1/draft-90000'));
      for (var i = 0; i < 100 && !film.isMoving; i++) {
        film.tick();
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(film.isMoving, isTrue);
      film.dispose();
    });

    test('says so when there is nothing to show', () async {
      for (final piece in ['still', 'loop', 'draft']) {
        server.states[piece] = SceneState.failed;
      }
      final film = SceneFilm(scene: _scene, source: server, load: FakeScenes.load);
      await wait(() => film.hasFailed);
      expect(film.hasFailed, isTrue);
      expect(film.image, isNull);
      film.dispose();
    });

    test('that is closed early leaves nothing behind', () async {
      final film = SceneFilm(scene: _scene, source: server, load: FakeScenes.load)..dispose();
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(film.image, isNull);
      expect(film.hasFailed, isFalse);
    });
  });
}

class _NoImage implements ui.Image {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
