import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/widgets/fading_picture.dart';

void main() {
  const page = Color(0xFF000000);

  /// The brightest channel in every row of the page, from top to bottom.
  Future<List<int>> rows(WidgetTester tester, Widget picture) async {
    final key = GlobalKey();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: RepaintBoundary(
          key: key,
          child: ColoredBox(
            color: page,
            child: Stack(
              children: [
                // The height a window of odd size gives it.
                Positioned(top: 0, left: 0, right: 0, height: 200.4, child: picture),
              ],
            ),
          ),
        ),
      ),
    );
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final bytes = await tester.runAsync(() async {
      final image = await boundary.toImage();
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      final width = image.width;
      return [for (var y = 0; y < image.height; y++) data!.getUint8((y * width + width ~/ 2) * 4)];
    });
    return bytes!;
  }

  testWidgets('leaves no line where the picture ends', (tester) async {
    final faded = await rows(
      tester,
      const FadingPicture(
        color: page,
        child: ColoredBox(color: Color(0xFFFFFFFF)),
      ),
    );
    expect(faded.first, 255);
    expect(faded[150], inInclusiveRange(20, 200));
    expect(faded.skip(200), everyElement(0));
  });
}
