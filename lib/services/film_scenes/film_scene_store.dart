import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/painting.dart' show FileImage, ImageProvider, MemoryImage;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../utils/app_logger.dart';
import 'film_scene.dart';
import 'scene_look.dart';

/// Keeps the scenes of what is watched on this device, so that a film that
/// goes on tomorrow still knows today's.
///
/// They lie in the cache folder, under names that tell nothing about the film.
/// Without a folder they last as long as the player is open.
class FilmSceneStore {
  FilmSceneStore({Future<Directory> Function()? cache, this.room = 96 * 1024 * 1024})
    : _cache = cache ?? getApplicationCacheDirectory;

  static final FilmSceneStore instance = FilmSceneStore();

  final Future<Directory> Function() _cache;

  /// Bytes for all films together. The ones not watched for longest go first.
  final int room;

  /// One film at a time: two players overlap for a moment between episodes.
  Future<void> _queue = Future.value();

  Future<T> _inTurn<T>(Future<T> Function() work) {
    final done = _queue.then((_) => work());
    _queue = done.then((_) {}, onError: (_) {});
    return done;
  }

  /// The scenes kept of [film], and a place for more.
  Future<FilmSceneFolder> open(String film) => _inTurn(() async {
    final name = sha256.convert(utf8.encode(film)).toString().substring(0, 24);
    Directory? folder;
    var scenes = <FilmScene>[];
    try {
      final root = Directory(p.join((await _cache()).path, 'scenes'));
      folder = Directory(p.join(root.path, name));
      scenes = await _read(folder);
      await _makeRoom(root, except: folder);
    } catch (error) {
      appLogger.d('The scenes of this film are not kept', error: error);
      if (scenes.isEmpty) folder = null;
    }
    return FilmSceneFolder._(this, folder, scenes);
  });

  static const String _list = 'scenes.txt';

  static File _pictureOf(Directory folder, Duration time) => File(p.join(folder.path, '${time.inMilliseconds}.png'));

  Future<List<FilmScene>> _read(Directory folder) async {
    final list = File(p.join(folder.path, _list));
    if (!await list.exists()) return [];
    final scenes = <int, FilmScene>{};
    for (final line in await list.readAsLines()) {
      final (time, scene) = _decode(folder, line);
      if (time == null) continue;
      if (scene == null) {
        scenes.remove(time);
      } else {
        scenes[time] = scene;
      }
    }
    final present = {
      await for (final entry in folder.list())
        if (entry is File) p.basenameWithoutExtension(entry.path),
    };
    // Watched again: it is the last one to go when room is needed.
    await list.setLastModified(DateTime.now());
    return [
      for (final time in scenes.keys.toList()..sort())
        if (present.contains('$time')) scenes[time]!,
    ];
  }

  static String _encode(FilmScene scene) => [
    scene.time.inMilliseconds,
    for (final share in [scene.aspect, scene.frame.left, scene.frame.top, scene.frame.right, scene.frame.bottom])
      share.toStringAsFixed(4),
    base64.encode(scene.look.patches),
  ].join(' ');

  /// A line with nothing but a time takes that scene off the list again.
  static (int? time, FilmScene? scene) _decode(Directory folder, String line) {
    final parts = line.split(' ');
    final time = int.tryParse(parts.first);
    if (time == null || time < 0) return (null, null);
    if (parts.length == 1) return (time, null);
    if (parts.length != 7) return (null, null);
    final numbers = [for (final part in parts.sublist(1, 6)) double.tryParse(part)];
    if (numbers.any((number) => number == null || !number.isFinite || number < 0) || numbers.first! <= 0) {
      return (null, null);
    }
    final Uint8List bytes;
    try {
      bytes = base64.decode(parts.last);
    } on FormatException {
      return (null, null);
    }
    final look = SceneLook.fromBytes(bytes);
    if (look == null) return (null, null);
    final moment = Duration(milliseconds: time);
    return (
      time,
      FilmScene(
        time: moment,
        picture: FileImage(_pictureOf(folder, moment)),
        aspect: numbers[0]!,
        look: look,
        frame: SceneFrame(left: numbers[1]!, top: numbers[2]!, right: numbers[3]!, bottom: numbers[4]!),
      ),
    );
  }

  Future<void> _makeRoom(Directory root, {required Directory except}) async {
    if (!await root.exists()) return;
    final films = <({Directory folder, int bytes, DateTime used})>[];
    await for (final entry in root.list()) {
      if (entry is! Directory) continue;
      var bytes = 0;
      var used = DateTime.fromMillisecondsSinceEpoch(0);
      await for (final file in entry.list()) {
        final stat = await file.stat();
        bytes += stat.size;
        if (p.basename(file.path) == _list) used = stat.modified;
      }
      films.add((folder: entry, bytes: bytes, used: used));
    }
    films.sort((a, b) => a.used.compareTo(b.used));
    var all = films.fold(0, (sum, film) => sum + film.bytes);
    for (final film in films) {
      if (all <= room) return;
      if (p.equals(film.folder.path, except.path)) continue;
      await film.folder.delete(recursive: true);
      all -= film.bytes;
    }
  }

  /// Everything of every film.
  Future<void> clear() => _inTurn(() async {
    final root = Directory(p.join((await _cache()).path, 'scenes'));
    if (await root.exists()) await root.delete(recursive: true);
  });

  /// Completes when nothing is being written any more.
  @visibleForTesting
  Future<void> get settled => _queue;
}

/// The scenes of one film.
class FilmSceneFolder {
  FilmSceneFolder._(this._store, this._folder, List<FilmScene> scenes) : _scenes = scenes;

  final FilmSceneStore _store;

  /// Null where nothing can be written.
  final Directory? _folder;
  final List<FilmScene> _scenes;

  /// In order of time.
  List<FilmScene> get scenes => List.unmodifiable(_scenes);

  /// Keeps a scene with its [png]. One of the same moment makes way.
  FilmScene add({
    required Duration time,
    required Uint8List png,
    required double aspect,
    required SceneLook look,
    required SceneFrame frame,
  }) {
    // Its file is still being written while it can be on screen already.
    final ImageProvider picture = MemoryImage(png);
    final scene = FilmScene(time: time, picture: picture, aspect: aspect, look: look, frame: frame);
    _scenes.removeWhere((other) => other.time == time);
    final next = _scenes.indexWhere((other) => other.time > time);
    _scenes.insert(next < 0 ? _scenes.length : next, scene);
    _write((folder) async {
      await folder.create(recursive: true);
      await FilmSceneStore._pictureOf(folder, time).writeAsBytes(png);
      await _append(folder, FilmSceneStore._encode(scene));
      final at = _scenes.indexOf(scene);
      if (at < 0) return;
      _scenes[at] = FilmScene(
        time: time,
        picture: FileImage(FilmSceneStore._pictureOf(folder, time)),
        aspect: aspect,
        look: look,
        frame: frame,
      );
    });
    return scene;
  }

  void remove(FilmScene scene) {
    if (!_scenes.remove(scene)) return;
    _write((folder) async {
      await _append(folder, '${scene.time.inMilliseconds}');
      final picture = FilmSceneStore._pictureOf(folder, scene.time);
      if (await picture.exists()) await picture.delete();
    });
  }

  static Future<void> _append(Directory folder, String line) =>
      File(p.join(folder.path, FilmSceneStore._list)).writeAsString('$line\n', mode: FileMode.append);

  void _write(Future<void> Function(Directory folder) work) {
    final folder = _folder;
    if (folder == null) return;
    unawaited(
      _store._inTurn(() async {
        try {
          await work(folder);
        } catch (error) {
          appLogger.d('A scene of this film is not kept', error: error);
        }
      }),
    );
  }
}
