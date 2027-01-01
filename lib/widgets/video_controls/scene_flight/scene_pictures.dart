import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../../../services/device_performance.dart';
import '../../../services/scrub_preview_source.dart';

/// A picture that can be drawn. [shown] goes from 0 to 1 while it appears.
typedef ScenePicture = ({ui.Image image, Rect part, double shown});

class _Sheet {
  ImageStream? coming;
  ImageStreamListener? listener;
  ImageInfo? image;
  double shown = 0;

  int get bytes => (image?.image.width ?? 0) * (image?.image.height ?? 0) * 4;

  void dispose() {
    if (listener case final listener?) coming?.removeListener(listener);
    coming = null;
    listener = null;
    image?.dispose();
    image = null;
  }
}

/// The pictures of the scenes on screen, and of some that were there a moment
/// ago, since somebody who looks for a place goes to and fro.
///
/// It keeps them out of the app's own image cache: that many would push the
/// posters out of it.
class ScenePictures {
  ScenePictures(this.source, {required this._onArrived});

  final ScrubPreviewSource source;
  final VoidCallback _onArrived;

  static int get _room => (DevicePerformance.isReduced ? 24 : 96) * 1024 * 1024;

  /// The ones looked at last are at the end.
  final Map<ImageProvider, _Sheet> _sheets = {};
  final Map<Duration, ScrubFrame?> _frames = {};
  final Map<ImageProvider, DateTime> _failed = {};

  /// The light of the scenes that were in the middle lately.
  final Map<Duration, ui.Image> _lights = {};
  Set<ImageProvider> _wanted = const {};

  /// The shape of the pictures, width / height.
  double? aspect;

  /// The scenes at [times] are on screen, the one in the middle first.
  void show(List<Duration> times) {
    if (_frames.length > 600) _frames.clear();
    final wanted = <ImageProvider>{};
    for (final time in times) {
      final frame = _frames.putIfAbsent(time, () => source.frameAt(time));
      if (frame == null) continue;
      aspect ??= frame.aspectRatio;
      wanted.add(frame.image);
    }
    _wanted = wanted;
    source.bring(times);
    _sheets.removeWhere((image, sheet) {
      if (sheet.image != null || wanted.contains(image)) return false;
      sheet.dispose();
      return true;
    });
    for (final image in wanted) {
      final sheet = _sheets.remove(image);
      if (sheet != null) {
        _sheets[image] = sheet;
      } else if (!_failedLately(image)) {
        _open(image);
      }
    }
    _makeRoom();
  }

  bool _failedLately(ImageProvider image) {
    final at = _failed[image];
    return at != null && DateTime.now().difference(at) < const Duration(seconds: 2);
  }

  void _open(ImageProvider from) {
    final sheet = _sheets[from] = _Sheet();
    final listener = sheet.listener = ImageStreamListener(
      (image, synchronously) {
        sheet
          ..dispose()
          ..image = image
          ..shown = synchronously ? 1 : 0;
        if (!synchronously) unawaited(from.evict());
        _makeRoom();
        _onArrived();
      },
      onError: (_, _) {
        _failed[from] = DateTime.now();
        _sheets.remove(from)?.dispose();
      },
    );
    sheet.coming = from.resolve(ImageConfiguration.empty)..addListener(listener);
  }

  void _makeRoom() {
    var bytes = _sheets.values.fold(0, (sum, sheet) => sum + sheet.bytes);
    for (final image in [..._sheets.keys]) {
      if (bytes <= _room) return;
      if (_wanted.contains(image)) continue;
      final sheet = _sheets.remove(image)!;
      bytes -= sheet.bytes;
      sheet.dispose();
    }
  }

  /// Time goes by: [seconds] since the last call. Whether any picture is still
  /// on its way in.
  bool advance(double seconds) {
    var changing = false;
    for (final sheet in _sheets.values) {
      if (sheet.image == null || sheet.shown >= 1) continue;
      sheet.shown = (sheet.shown + seconds / 0.18).clamp(0, 1);
      changing = true;
    }
    return changing;
  }

  /// The picture of the scene at [time], if it is here.
  ScenePicture? of(Duration time) {
    final frame = _frames[time];
    final sheet = frame == null ? null : _sheets[frame.image];
    final image = sheet?.image?.image;
    return image == null ? null : (image: image, part: frame!.part, shown: sheet!.shown);
  }

  /// The colours of the scene at [time] without any shapes: a picture so small
  /// that nothing but soft light is left of it on a whole screen.
  ui.Image? lightOf(Duration time) {
    final known = _lights.remove(time);
    if (known != null) return _lights[time] = known;
    final picture = of(time);
    if (picture == null) return null;
    final image = picture.image;
    final part = picture.part;
    const size = Size(12, 7);
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawImageRect(
      image,
      Rect.fromLTRB(
        part.left * image.width,
        part.top * image.height,
        part.right * image.width,
        part.bottom * image.height,
      ).deflate(1),
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.medium,
    );
    final drawn = recorder.endRecording();
    final light = drawn.toImageSync(size.width.toInt(), size.height.toInt());
    drawn.dispose();
    if (_lights.length >= 12) _lights.remove(_lights.keys.first)!.dispose();
    return _lights[time] = light;
  }

  void dispose() {
    source.bring(const []);
    for (final light in _lights.values) {
      light.dispose();
    }
    _lights.clear();
    for (final sheet in _sheets.values) {
      sheet.dispose();
    }
    _sheets.clear();
  }
}
