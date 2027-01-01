import 'dart:ui' as ui;

/// A picture of one colour, [width] by [height].
Future<ui.Image> plainPicture({int width = 32, int height = 18, ui.Color colour = const ui.Color(0xFF806040)}) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()), ui.Paint()..color = colour);
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  picture.dispose();
  return image;
}
