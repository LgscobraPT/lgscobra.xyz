import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../services/scrub_preview_source.dart';
import '../utils/app_logger.dart';
import 'night_watch.dart';

/// One scene, as it was and as no more than a hint of its colours.
class NightPicture {
  const NightPicture({required this.sharp, required this.soft});

  final ui.Image sharp;

  /// So small that nothing can be made out once it is drawn large: what comes
  /// after the chosen scene may be new to whoever looks at it.
  final ui.Image soft;

  void _dispose() {
    sharp.dispose();
    soft.dispose();
  }
}

/// The pictures of the scenes to choose from, by their place in [Night.scenes].
/// They come from the server's own ones for the timeline, if it has any.
class NightPictures extends ChangeNotifier {
  NightPictures(this._night, {required this._sourceOf});

  final Night _night;
  final Future<ScrubPreviewSource?> Function(NightTitle title) _sourceOf;

  final Map<int, NightPicture> _pictures = {};
  final Map<int, Future<ScrubPreviewSource?>> _sources = {};
  bool _disposed = false;

  static const Duration _patience = Duration(seconds: 12);
  static const int _softWidth = 64;

  NightPicture? operator [](int scene) => _pictures[scene];

  /// Width by height of the pictures, once one of them is here.
  double? get aspectRatio => switch (_pictures.values.firstOrNull?.sharp) {
    final image? => image.width / image.height,
    null => null,
  };

  /// Brings them all, one after another, those next to the guess first. Nobody
  /// is waiting, and the server may be off by the morning.
  Future<void> load() async {
    final scenes = _night.scenes;
    final guess = scenes.indexOf(_night.guess);
    final order = List.generate(scenes.length, (index) => index)
      ..sort((a, b) => (a - guess).abs().compareTo((b - guess).abs()));
    for (final scene in order) {
      try {
        final picture = await _bring(_night.marks[scenes[scene]]);
        if (_disposed) {
          picture?._dispose();
          break;
        }
        if (picture == null) continue;
        _pictures[scene] = picture;
        notifyListeners();
      } catch (error) {
        appLogger.d('A scene of the night has no picture', error: error);
      }
    }
    for (final source in _sources.values) {
      unawaited(source.then((source) => source?.dispose(), onError: (_) {}));
    }
    _sources.clear();
  }

  Future<NightPicture?> _bring(NightMark mark) async {
    final source = await (_sources[mark.title] ??= _sourceOf(_night.titles[mark.title]));
    if (_disposed || source == null || !source.isAvailable) return null;
    final frame = source.getFrame(mark.position);
    if (frame == null) return null;
    final sheet = await _resolve(frame.image);
    try {
      final image = sheet.image;
      final part = Rect.fromLTRB(
        frame.part.left * image.width,
        frame.part.top * image.height,
        frame.part.right * image.width,
        frame.part.bottom * image.height,
      );
      // A sheet is up to 23 MB in memory, and one scene is a hundredth of it.
      final sharp = await _draw(Size(part.width.roundToDouble(), part.height.roundToDouble()), (canvas, size) {
        canvas.drawImageRect(image, part.deflate(0.5), Offset.zero & size, Paint());
      });
      final soft = await _draw(
        Size(_softWidth.toDouble(), math.max(1, (_softWidth * sharp.height / sharp.width).roundToDouble())),
        (canvas, size) => _drawSoft(canvas, size, sharp),
      );
      return NightPicture(sharp: sharp, soft: soft);
    } finally {
      sheet.dispose();
    }
  }

  /// A blur fades out towards the edges, where the plain picture then shows.
  static void _drawSoft(ui.Canvas canvas, Size size, ui.Image image) {
    final whole = Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble());
    canvas
      ..drawImageRect(image, whole, Offset.zero & size, Paint()..filterQuality = FilterQuality.medium)
      ..drawImageRect(
        image,
        whole,
        (Offset.zero & size).inflate(4),
        Paint()
          ..filterQuality = FilterQuality.medium
          ..imageFilter = ui.ImageFilter.blur(sigmaX: 4.5, sigmaY: 4.5),
      );
  }

  static Future<ui.Image> _draw(Size size, void Function(ui.Canvas canvas, Size size) paint) async {
    final recorder = ui.PictureRecorder();
    paint(ui.Canvas(recorder), size);
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(size.width.toInt(), size.height.toInt());
    } finally {
      picture.dispose();
    }
  }

  static Future<ImageInfo> _resolve(ImageProvider provider) {
    final done = Completer<ImageInfo>();
    final stream = provider.resolve(ImageConfiguration.empty);
    final listener = ImageStreamListener(
      (image, _) => done.isCompleted ? image.dispose() : done.complete(image),
      onError: (error, stackTrace) {
        if (!done.isCompleted) done.completeError(error, stackTrace);
      },
    );
    stream.addListener(listener);
    return done.future.timeout(_patience).whenComplete(() => stream.removeListener(listener));
  }

  @override
  void dispose() {
    _disposed = true;
    for (final picture in _pictures.values) {
      picture._dispose();
    }
    _pictures.clear();
    super.dispose();
  }
}
