import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/painting.dart' show FileImage, MemoryImage;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:plezy/services/film_scenes/film_scene_store.dart';
import 'package:plezy/services/film_scenes/scene_look.dart';

import '../../test_helpers/scene_pictures.dart';

void main() {
  late Directory cache;
  setUp(() async => cache = await Directory.systemTemp.createTemp('film_scenes_test_'));
  tearDown(() => cache.delete(recursive: true));

  FilmSceneStore store({int room = 1 << 20}) => FilmSceneStore(cache: () async => cache, room: room);
  final look = SceneLook.of(shotOf(2));
  const frame = SceneFrame(top: 0.125, bottom: 0.12);

  void add(FilmSceneFolder folder, int seconds, {Uint8List? png}) => folder.add(
    time: Duration(seconds: seconds),
    png: png ?? tinyPng,
    aspect: 2.35,
    look: look,
    frame: frame,
  );

  List<int> times(FilmSceneFolder folder) => [for (final scene in folder.scenes) scene.time.inSeconds];

  test('a film still knows its scenes the next time', () async {
    final before = store();
    final folder = await before.open('me\nthe film');
    add(folder, 40);
    add(folder, 12);
    expect(times(folder), [12, 40], reason: 'at once, and in order of time');
    await before.settled;

    final again = await store().open('me\nthe film');
    expect(times(again), [12, 40]);
    final scene = again.scenes.first;
    expect(scene.aspect, closeTo(2.35, 0.0001));
    expect(scene.look.differenceFrom(look), 0);
    expect([scene.frame.top, scene.frame.bottom, scene.frame.left], [0.125, 0.12, 0]);
    expect(await (scene.picture as FileImage).file.readAsBytes(), tinyPng);
    expect((await store().open('somebody else\nthe film')).scenes, isEmpty);
  });

  test('the files tell nothing about the film', () async {
    final films = store();
    add(await films.open('me\nthe film'), 12);
    await films.settled;
    final names = [await for (final entry in cache.list(recursive: true)) p.relative(entry.path, from: cache.path)];
    expect(names, hasLength(4));
    expect(names.where((name) => name.contains('film') || name.contains('me')), isEmpty);
  });

  test('a scene can be taken back, or taken again', () async {
    final films = store();
    final folder = await films.open('film');
    add(folder, 12);
    add(folder, 24);
    add(folder, 36);
    folder.remove(folder.scenes.first);
    final other = Uint8List.fromList([...tinyPng, 0]);
    add(folder, 24, png: other);
    await films.settled;
    expect(times(folder), [24, 36]);

    final again = await store().open('film');
    expect(times(again), [24, 36]);
    expect(await (again.scenes.first.picture as FileImage).file.readAsBytes(), other);
  });

  test('a list that was cut off or tampered with does no harm', () async {
    final films = store();
    final folder = await films.open('film');
    add(folder, 12);
    add(folder, 24);
    add(folder, 36);
    await films.settled;
    final list =
        await cache.list(recursive: true).firstWhere((entry) => p.basename(entry.path) == 'scenes.txt') as File;
    await File(p.join(list.parent.path, '24000.png')).delete();
    final lines = await list.readAsLines();
    await list.writeAsString(
      [
        ...lines,
        '-5 1 0 0 0 0 AAAA',
        '48000 2.3 0 0 0 0 AAAA',
        '48000 zero 0 0 0 0 AAAA',
        '48000 2.35 0 0 0 0 ///',
        'rubbish',
        lines.first.substring(0, 20),
      ].join('\n'),
    );
    expect(times(await store().open('film')), [12, 36]);
  });

  test('the film not watched for longest makes room', () async {
    final png = Uint8List(4000);
    final films = store(room: png.length * 5);
    for (final (index, film) in ['first', 'second', 'third'].indexed) {
      final folder = await films.open(film);
      for (var i = 0; i < 2; i++) {
        add(folder, i * 12, png: png);
      }
      await films.settled;
      final list = (await cache.list(recursive: true).toList()).whereType<File>().where(
        (file) =>
            p.basename(file.path) == 'scenes.txt' && DateTime.now().difference(file.lastModifiedSync()).inDays < 1,
      );
      // As if each had been watched on another day.
      for (final file in list) {
        await file.setLastModified(DateTime.now().subtract(Duration(days: 30 - index)));
      }
    }
    expect(times(await films.open('second')), hasLength(2), reason: 'this one is on screen now');
    expect(times(await films.open('first')), isEmpty);
  });

  test('without a folder they last as long as the player is open', () async {
    final films = FilmSceneStore(cache: () async => throw const FileSystemException('none'));
    final folder = await films.open('film');
    add(folder, 12);
    await films.settled;
    expect(times(folder), [12]);
    expect(folder.scenes.single.picture, isA<MemoryImage>());
    expect((await films.open('film')).scenes, isEmpty);
  });

  test('all can go at once', () async {
    final films = store();
    add(await films.open('film'), 12);
    await films.clear();
    expect((await films.open('film')).scenes, isEmpty);
    expect(await Directory(p.join(cache.path, 'scenes')).exists(), isFalse);
  });
}
