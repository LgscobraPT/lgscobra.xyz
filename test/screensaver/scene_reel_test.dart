import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/screensaver/scene_reel.dart';
import 'package:plezy/screensaver/scene_relief.dart';

import '../test_helpers/media_items.dart';
import '../test_helpers/pictures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<ui.Image> images;
  late int made;

  Scene scene() => Scene(
    item: testMediaItem(id: '${made++}'),
    image: images[made - 1],
    relief: SceneRelief.flat(),
    path: ScenePath.forTurn(made, focus: const Offset(0.5, 0.5), upright: false),
  );

  setUp(() async {
    made = 0;
    images = [for (var i = 0; i < 4; i++) await plainPicture()];
  });

  void pass(SceneReel reel, double seconds) {
    for (var gone = 0.0; gone < seconds; gone += 0.05) {
      reel.advance(0.05);
    }
  }

  test('each scene stays a while and becomes the next one', () async {
    final reel = SceneReel(next: () async => scene());
    addTearDown(reel.dispose);
    expect(await reel.prepare(), isTrue);
    reel.advance(0);
    await pumpEventQueue();
    expect(reel.shown.value!.item.id, '0');
    expect(reel.scenes, hasLength(1));

    pass(reel, SceneReel.stays + 0.1);
    expect(reel.shown.value!.item.id, '1');
    expect(reel.scenes.map((entry) => entry.scene.item.id), ['0', '1']);
    expect(images[0].debugDisposed, isFalse);

    pass(reel, SceneReel.melts + 0.1);
    expect(reel.scenes.map((entry) => entry.scene.item.id), ['1']);
    expect(images[0].debugDisposed, isTrue, reason: 'pictures of a whole screen must not pile up');
  });

  test('stays with the scene it has for as long as the next one takes', () async {
    final late = Completer<Scene?>();
    var asked = 0;
    final reel = SceneReel(
      next: () => switch (asked++) {
        1 => late.future,
        _ => Future.value(scene()),
      },
    );
    addTearDown(reel.dispose);
    await reel.prepare();
    reel.advance(0);
    pass(reel, 60);
    expect(reel.shown.value!.item.id, '0');
    late.complete(scene());
    await pumpEventQueue();
    reel.advance(0.05);
    expect(reel.shown.value!.item.id, '1');
  });

  test('says when there is nothing to show', () async {
    final reel = SceneReel(next: () async => null);
    expect(await reel.prepare(), isFalse);
    reel.dispose();
  });

  test('a scene that comes after it is gone is thrown away', () async {
    final late = Completer<Scene?>();
    final reel = SceneReel(next: () => late.future);
    final ready = reel.prepare();
    reel.dispose();
    late.complete(scene());
    await ready;
    await pumpEventQueue();
    expect(images[0].debugDisposed, isTrue);
  });
}
