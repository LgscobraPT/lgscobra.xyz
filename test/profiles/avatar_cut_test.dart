import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/profiles/avatar_cut.dart';
import 'package:plezy/profiles/famous_faces.dart';
import 'package:plezy/profiles/scene_cut.dart';

void main() {
  const url = 'https://media.example/Items/a/Images/Backdrop/0?maxHeight=720&tag=x';
  const cut = AvatarCut(x: 0.25, y: 0.4, side: 0.5, aspect: 1.778);

  test('a cut is read back from behind its address', () {
    final read = AvatarCut.read(cut.behind(url));
    expect(read.url, url);
    expect(read.cut, cut);
    expect(Uri.parse(cut.behind(url)).removeFragment().toString(), url);
  });

  test('anything else is an address and nothing more', () {
    for (final value in [url, '$url#cut=1,2', '$url#cut=0.500,0.500,0.000,1.778', '$url#top']) {
      expect(AvatarCut.read(value).cut, isNull, reason: value);
    }
  });

  test('every famous face is a cut inside its picture', () {
    final faces = [...FamousFaces.films, ...FamousFaces.series, ...FamousFaces.animated];
    expect({for (final face in faces) face.name}, hasLength(faces.length));
    for (final face in faces) {
      final cut = AvatarCut.read(face.value).cut!;
      expect(cut.y - cut.side / 2, greaterThan(-0.002), reason: face.name);
      expect(cut.y + cut.side / 2, lessThan(1.002), reason: face.name);
      expect(cut.x - cut.side / 2 / cut.aspect, greaterThan(-0.002), reason: face.name);
      expect(cut.x + cut.side / 2 / cut.aspect, lessThan(1.002), reason: face.name);
    }
  });

  testWidgets('only the cut falls inside the square', (tester) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(alignment: Alignment.topLeft, child: AvatarPicture(cut.behind(url), size: 100, pixels: 100)),
      ),
    );
    final image = tester.widget<Image>(find.byType(Image));
    final bound = image.image as ResizeImage;
    // Half of the height is shown, so the whole has twice the pixels.
    expect(bound.height, 200);
    expect(bound.width, 356);

    late BuildContext context;
    await tester.pumpWidget(
      Builder(
        builder: (inner) {
          context = inner;
          return Align(
            alignment: Alignment.topLeft,
            child: SizedBox.square(
              dimension: 100,
              child: image.frameBuilder!(context, const SizedBox.expand(key: Key('whole')), 0, true),
            ),
          );
        },
      ),
    );
    final whole = tester.getRect(find.byKey(const Key('whole')));
    expect(whole.size.height, 200);
    expect(whole.size.width, closeTo(355.6, 0.1));
    // The middle of the cut is the middle of the square.
    expect(whole.left + 0.25 * whole.width, closeTo(50, 0.1));
    expect(whole.top + 0.4 * whole.height, closeTo(50, 0.1));
  });

  group('finding the cut', () {
    /// A dull picture with a patch the colour of skin around [x], [y].
    Uint8List picture(int width, int height, int x, int y) {
      final rgba = Uint8List(width * height * 4);
      for (var row = 0; row < height; row++) {
        for (var column = 0; column < width; column++) {
          final inside = (row - y).abs() < 6 && (column - x).abs() < 5;
          final at = (row * width + column) * 4;
          rgba.setAll(at, inside ? [224, 172, 135, 255] : [40, 60, 90, 255]);
        }
      }
      return rgba;
    }

    test('it is where the face is', () {
      for (final (x, y) in [(20, 16), (64, 24), (70, 14)]) {
        final found = SceneCut.find(picture(85, 48, x, y), 85, 48);
        expect(found.x * 85, closeTo(x, 5));
        expect(found.y * 48, closeTo(y, 8));
        expect(found.x * 85 - found.side * 24, greaterThanOrEqualTo(-0.1));
        expect(found.x * 85 + found.side * 24, lessThanOrEqualTo(85.1));
      }
    });

    test('a picture with nothing in it still has one', () {
      final found = SceneCut.find(Uint8List(85 * 48 * 4), 85, 48);
      expect(found.side, greaterThan(0));
    });
  });
}
