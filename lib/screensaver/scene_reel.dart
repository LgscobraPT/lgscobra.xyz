import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../media/media_item.dart';
import 'scene_relief.dart';

/// A still of a title, ready to be shown.
class Scene {
  Scene({required this.item, required this.image, required this.relief, required this.path});

  final MediaItem item;
  final ui.Image image;
  final SceneRelief relief;
  final ScenePath path;

  /// When it began to appear, on the clock of the [SceneReel].
  double begun = 0;

  void dispose() => image.dispose();
}

/// Where the camera is: which part of the picture it looks at, how close, and
/// from which side.
@immutable
class SceneView {
  const SceneView({required this.centre, required this.zoom, this.side = Offset.zero, this.push = 0});

  /// The point of the picture in the middle of the screen, from 0 to 1.
  final Offset centre;
  final double zoom;

  /// How far what is near has moved against what is far, from -1 to 1.
  final Offset side;

  /// How much more what is near has grown than what is far, from -1 to 1.
  final double push;
}

/// The slow way of the camera through one still.
@immutable
class ScenePath {
  const ScenePath(this.from, this.to);

  /// Another one each [turn], so that no two in a row are alike.
  factory ScenePath.forTurn(int turn, {required Offset focus, required bool upright}) {
    if (upright) {
      // It sees a strip of the picture only, and the people may stand on both
      // sides of it: the camera walks past them.
      final middle = Offset(0.5 + (focus.dx - 0.5) * 0.5, 0.5);
      final left = middle - const Offset(0.18, 0), right = middle + const Offset(0.18, 0);
      const zoom = 1.08;
      final push = turn % 4 < 2 ? 0.6 : -0.6;
      return turn.isEven
          ? ScenePath(
              SceneView(centre: left, zoom: zoom, side: const Offset(1, 0), push: -push),
              SceneView(centre: right, zoom: zoom, side: const Offset(-1, 0), push: push),
            )
          : ScenePath(
              SceneView(centre: right, zoom: zoom, side: const Offset(-1, 0), push: -push),
              SceneView(centre: left, zoom: zoom, side: const Offset(1, 0), push: push),
            );
    }
    final middle = Offset(0.5 + (focus.dx - 0.5) * 0.3, 0.5 + (focus.dy - 0.5) * 0.3);
    final left = middle - const Offset(0.016, 0), right = middle + const Offset(0.016, 0);
    const wide = 1.06, close = 1.16, between = 1.10;
    return switch (turn % 4) {
      0 => ScenePath(
        SceneView(centre: Offset.lerp(middle, const Offset(0.5, 0.5), 0.5)!, zoom: wide, push: -1),
        SceneView(centre: middle, zoom: close, push: 1),
      ),
      1 => ScenePath(
        SceneView(centre: left, zoom: between, side: const Offset(1, 0.15)),
        SceneView(centre: right, zoom: between, side: const Offset(-1, -0.15)),
      ),
      2 => ScenePath(
        SceneView(centre: middle, zoom: close, side: const Offset(0, 0.5), push: 0.8),
        SceneView(centre: middle, zoom: wide, side: const Offset(0, -0.5), push: -0.8),
      ),
      _ => ScenePath(
        SceneView(centre: right, zoom: between, side: const Offset(-1, 0.15)),
        SceneView(centre: left, zoom: between, side: const Offset(1, -0.15)),
      ),
    };
  }

  final SceneView from;
  final SceneView to;

  /// The view [share] of the way. It may take longer than planned until the
  /// next picture is here: the camera then slows down and comes to rest.
  SceneView at(double share) {
    final way = share <= 1 ? share : 1 + 0.12 * (1 - math.exp(-(share - 1) / 0.12));
    return SceneView(
      centre: from.centre + (to.centre - from.centre) * way,
      zoom: from.zoom + (to.zoom - from.zoom) * way,
      side: from.side + (to.side - from.side) * way,
      push: from.push + (to.push - from.push) * way,
    );
  }
}

/// Lets one scene follow another: each stays a while and becomes the next one
/// as soon as that is loaded.
class SceneReel extends ChangeNotifier {
  SceneReel({required this.next});

  /// How long a scene is shown, its appearing included.
  static const stays = 16.0;

  /// How long one takes to become the next.
  static const melts = 3.6;

  /// Until asking again when nothing came.
  static const _again = Duration(seconds: 12);

  /// Brings the scene after the last one; null when it could not be loaded.
  final Future<Scene?> Function() next;

  /// What is on the screen, for the words that go with it.
  final ValueNotifier<Scene?> shown = ValueNotifier(null);

  Scene? _before;
  Scene? _ready;
  Timer? _retry;
  double _now = 0;
  bool _loading = false;
  bool _disposed = false;

  /// The clock all movement goes by, in seconds.
  double get now => _now;

  /// The scenes to draw, oldest first, with how far each has come.
  List<({Scene scene, double appeared, double left, double way})> get scenes => [
    for (final scene in [?_before, ?shown.value])
      (
        scene: scene,
        appeared: math.min(1, (_now - scene.begun) / melts),
        left: scene == _before ? math.min(1, (_now - shown.value!.begun) / melts) : 0,
        way: (_now - scene.begun) / (stays + melts),
      ),
  ];

  /// Loads the first scene. False when there is none.
  Future<bool> prepare() async {
    await _load();
    return _ready != null;
  }

  void advance(double seconds) {
    _now += seconds;
    final current = shown.value;
    if (_ready case final ready? when _before == null && (current == null || _now - current.begun >= stays)) {
      _before = current;
      _ready = null;
      shown.value = ready..begun = _now;
      unawaited(_load());
    } else if (_before case final before? when current != null && _now - current.begun >= melts) {
      _before = null;
      before.dispose();
    }
    notifyListeners();
  }

  Future<void> _load() async {
    if (_loading || _disposed || _ready != null) return;
    _loading = true;
    Scene? scene;
    try {
      scene = await next();
    } finally {
      _loading = false;
    }
    if (_disposed) return scene?.dispose();
    _ready = scene;
    if (scene == null) _retry = Timer(_again, () => unawaited(_load()));
  }

  @override
  void dispose() {
    _disposed = true;
    _retry?.cancel();
    for (final scene in [_before, shown.value, _ready]) {
      scene?.dispose();
    }
    _before = _ready = null;
    shown.dispose();
    super.dispose();
  }
}
