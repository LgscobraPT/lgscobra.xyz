import 'package:flutter/foundation.dart';

import '../utils/json_utils.dart';

/// A few seconds of a film or an episode that someone put at the top of their
/// page, over and over.
@immutable
class Scene {
  const Scene({required this.itemId, required this.at, this.focus = 0.5});

  final String itemId;

  /// Where in the title it begins.
  final Duration at;

  /// What of its width stays in sight on a narrow screen, from 0 to 1.
  final double focus;

  /// How long one is. As in the add-on (SceneCutter.cs).
  static const length = Duration(seconds: 8);

  /// Before the end of a title no scene begins.
  static const room = Duration(seconds: 9);

  /// Scenes begin on these, so that the same one is not cut twice.
  static const step = Duration(milliseconds: 250);

  Scene copyWith({Duration? at, double? focus}) => Scene(itemId: itemId, at: at ?? this.at, focus: focus ?? this.focus);

  /// As it is kept on the server, where the add-on reads it.
  static Scene? parse(String? text) => switch (text?.split('@')) {
    [final item, final at, final focus] when item.isNotEmpty => _of(item, int.tryParse(at), int.tryParse(focus)),
    _ => null,
  };

  /// As the add-on tells of it.
  static Scene? fromJson(Object? json) => switch (json) {
    {'ItemId': final String item} => _of(item, flexibleInt(json['AtMs']), flexibleInt(json['Focus'])),
    _ => null,
  };

  static Scene? _of(String item, int? at, int? focus) => at == null || at < 0
      ? null
      : Scene(
          itemId: item,
          at: Duration(milliseconds: at),
          focus: ((focus ?? 50) / 100).clamp(0, 1),
        );

  @override
  String toString() => '$itemId@${at.inMilliseconds}@${(focus * 100).round()}';

  @override
  bool operator ==(Object other) => other is Scene && other.toString() == toString();

  @override
  int get hashCode => toString().hashCode;
}

/// What the server makes out of a title, by the names it has there.
abstract final class ScenePiece {
  /// [columns] by [rows] pictures from all along it.
  static const overview = 'overview';

  /// As many from [span] of it, from [start] on.
  static String near(Duration start) => 'near-${start.inMilliseconds}';

  /// The first picture of a scene.
  static String still(Duration at) => 'still-${at.inMilliseconds}';

  /// The scene, small and quickly made.
  static String draft(Duration at) => 'draft-${at.inMilliseconds}';

  /// The scene as it stands on a page.
  static String loop(Duration at) => 'loop-${at.inMilliseconds}';

  static const columns = 6;
  static const rows = 4;
  static const count = columns * rows;
  static const span = Duration(minutes: 1);
}

enum SceneState { making, ready, failed }

/// Where scenes come from.
abstract interface class SceneSource {
  /// Whether a piece is there. Asking for one has it made.
  Future<SceneState> sceneState(String itemId, String piece);

  /// The address of its picture, once it is there.
  String scenePicture(String itemId, String piece);
}

/// Waits until [piece] is there and answers with its address; null when it
/// cannot be made, or when nobody wants it any more.
Future<String?> awaitScene(
  SceneSource source,
  String itemId,
  String piece, {
  required bool Function() isWanted,
  Duration patience = const Duration(minutes: 6),
}) async {
  final asked = Stopwatch()..start();
  while (isWanted() && asked.elapsed < patience) {
    final before = asked.elapsed;
    switch (await source.sceneState(itemId, piece)) {
      case SceneState.ready:
        return isWanted() ? source.scenePicture(itemId, piece) : null;
      case SceneState.failed:
        return null;
      case SceneState.making:
        // The server holds its answer back for a while; one that does not is
        // not to be asked without a pause.
        final waited = asked.elapsed - before;
        const least = Duration(seconds: 1);
        if (waited < least) await Future<void>.delayed(least - waited);
    }
  }
  return null;
}
