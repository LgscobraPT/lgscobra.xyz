import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import '../mpv/player/player.dart';
import '../utils/app_logger.dart';

/// Light around the film: the black bars take on the colours at the edge of
/// the picture and fade out from there.
///
/// On computers mpv draws it, with assets/shaders/glow/film_glow.glsl.
/// `keepaspect=no` makes mpv scale the picture over the whole window; the
/// shader puts it back into its own shape and lights what is left. That
/// deliberately avoids `video-aspect-override`, which stretches the same way
/// but rewrites the picture's aspect in mpv's video params: every
/// `dwidth`/`dheight` read then answers the window's aspect instead of the
/// picture's (#2447).
///
/// mpv places subtitles against the displayed video rect, which that turns
/// into the whole window; `sub-video-rect-aspect` (a Plezy mpv patch) hands it
/// the picture's real aspect so corner-anchored ASS events and PGS bitmaps stay
/// on the picture (#2120).
///
/// On Android the film goes from the decoder straight to the screen, and a
/// shader would take that away from it, with the HDR and the battery. There
/// the app paints the light itself, see FilmGlow, from a look at the picture
/// now and then; this only says when and for which shape ([paintedAspect]).
class AmbientLightingService {
  AmbientLightingService(this._player, {@visibleForTesting bool? paints}) : _paints = paints ?? Platform.isAndroid;

  static const _shader = 'assets/shaders/glow/film_glow.glsl';

  final Player _player;
  final bool _paints;
  final ValueNotifier<double?> _paintedAspect = ValueNotifier(null);
  double? _aspect;
  String? _shaderPath;
  bool _failed = false;

  /// Turning it on and off takes several steps in the player; one at a time.
  Future<void> _turn = Future.value();
  Future<void> _inTurn(Future<void> Function() work) => _turn = _turn.then((_) => work());

  bool get isEnabled => _aspect != null;

  /// Not on Apple devices: nobody has tried it on their video output.
  bool get isSupported =>
      !_failed && (_paints || (_player.playerType == 'mpv' && !Platform.isIOS && !Platform.isMacOS));

  /// The shape of the picture the app has to paint the light around; null
  /// while it is off or mpv does it.
  ValueListenable<double?> get paintedAspect => _paintedAspect;

  /// Lights a picture of [aspect] (width / height), also when another one was
  /// lit before.
  Future<void> enable(double aspect) => _inTurn(() => _enable(aspect));

  Future<void> _enable(double aspect) async {
    if (!isSupported || _aspect == aspect) return;
    if (_paints) {
      _aspect = aspect;
      _paintedAspect.value = aspect;
      return;
    }

    try {
      // Then mpv leaves every shader out and says nothing.
      if (await _player.getProperty('gpu-dumb-mode') == 'yes') {
        _failed = true;
        return;
      }
      final shader = await _writeShader(aspect);
      if (isEnabled) await _disable();

      // First, so a libmpv without the patch refuses before anything on
      // screen changes.
      await _player.setProperty('sub-video-rect-aspect', aspect.toString());

      // Shader before fill: while mpv still letterboxes, the rect it scales
      // into already has the picture's aspect, so the shader reproduces the
      // plain letterboxed frame and no frame shows the stretched picture.
      await _player.command(['change-list', 'glsl-shaders', 'append', shader]);
      _shaderPath = shader;
      await _player.setProperty('keepaspect', 'no');
      _aspect = aspect;
      appLogger.d('AmbientLightingService: Enabled (video=$aspect)');
    } catch (e, st) {
      appLogger.w('AmbientLightingService: Failed to enable', error: e, stackTrace: st);
    }
  }

  /// Back to black bars.
  Future<void> disable() => _inTurn(_disable);

  Future<void> _disable() async {
    if (!isEnabled) return;
    if (_paints) {
      _aspect = null;
      _paintedAspect.value = null;
      return;
    }

    try {
      // Letterbox first, mirroring [enable]: the shader then reproduces the
      // plain letterboxed frame, so removing it is invisible.
      await _player.setProperty('keepaspect', 'yes');
      if (_shaderPath case final shader?) {
        await _player.command(['change-list', 'glsl-shaders', 'remove', shader]);
      }
      await _player.setProperty('sub-video-rect-aspect', 'no');
      _aspect = null;
      _shaderPath = null;
      appLogger.d('AmbientLightingService: Disabled');
    } catch (e, st) {
      appLogger.w('AmbientLightingService: Failed to disable', error: e, stackTrace: st);
    }
  }

  /// A graphics driver that cannot run the shader would show the picture
  /// stretched, or none: then the bars stay black until the next film.
  Future<void> giveUp() async {
    if (_failed || _paints) return;
    _failed = true;
    await disable();
  }

  static bool _isFromVideoOutput(String prefix) => prefix.startsWith('vo') || prefix.startsWith('libmpv_render');

  /// Whether mpv says with [prefix] and [text] that this graphics card is too
  /// old for shaders. It leaves them all out from then on.
  static bool tellsOfNoShaders(String prefix, String text) =>
      _isFromVideoOutput(prefix) && text.toLowerCase().contains('fbos unsupported');

  /// Whether mpv says with [prefix] and [text] that it could not run a shader.
  static bool tellsOfBrokenShader(String prefix, String text) {
    if (!_isFromVideoOutput(prefix)) return false;
    final said = text.toLowerCase();
    return said.contains('compile log (status=0)') ||
        said.contains('failed creating pass') ||
        said.contains('failed creating render pass') ||
        said.contains('failed executing hook');
  }

  /// Re-append the shader to the chain.
  /// Called by ShaderService after it rebuilds the shader chain (clr + append).
  Future<void> reappendShader() async {
    if (_shaderPath case final shader?) {
      await _player.command(['change-list', 'glsl-shaders', 'append', shader]);
    }
  }

  /// mpv reads shaders from files. The picture's shape is written into it,
  /// because a shader only learns how many pixels it has, and those of a DVD
  /// are not square.
  Future<String> _writeShader(double aspect) async {
    final shader = (await rootBundle.loadString(
      _shader,
    )).replaceFirst('#define ASPECT @ASPECT@', '#define ASPECT ${aspect.toStringAsFixed(8)}');
    final folder = Directory(path.join((await getTemporaryDirectory()).path, 'shaders'));
    await folder.create(recursive: true);
    final file = File(path.join(folder.path, 'film_glow_${(aspect * 100000).round()}.glsl'));
    await file.writeAsString(shader);
    return file.path;
  }
}
