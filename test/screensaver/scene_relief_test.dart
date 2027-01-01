import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/screensaver/scene_painter.dart';
import 'package:plezy/screensaver/scene_reel.dart';
import 'package:plezy/screensaver/scene_relief.dart';

void main() {
  const width = SceneRelief.readWidth, height = SceneRelief.readHeight;

  Uint8List picture(Color Function(int x, int y) at) {
    final pixels = Uint8List(width * height * 4);
    for (var y = 0, i = 0; y < height; y++) {
      for (var x = 0; x < width; x++, i += 4) {
        final colour = at(x, y);
        pixels[i] = (colour.r * 255).round();
        pixels[i + 1] = (colour.g * 255).round();
        pixels[i + 2] = (colour.b * 255).round();
        pixels[i + 3] = 255;
      }
    }
    return pixels;
  }

  /// Somebody in focus, left of the middle, before a soft sky.
  final portrait = SceneRelief.fromPixels(
    picture((x, y) {
      final person = (x - 70).abs() < 22 && y > 20;
      if (person) return (x ~/ 2 + y ~/ 2).isEven ? const Color(0xFFD8C0A0) : const Color(0xFF3A2A1C);
      final sky = 150 + (y * 0.5).round();
      return Color.fromARGB(255, sky ~/ 2, sky ~/ 1.4, sky);
    }),
  );

  double nearAt(SceneRelief relief, double x, double y) =>
      relief.near[(y * SceneRelief.down).round() * (SceneRelief.across + 1) + (x * SceneRelief.across).round()];

  test('who is in focus stands before the sky', () {
    expect(nearAt(portrait, 70 / width, 0.5), greaterThan(0.2));
    expect(nearAt(portrait, 0.85, 0.3), lessThan(0));
    expect(portrait.focus.dx, lessThan(0.46));
  });

  test('the rim of the picture goes where the whole of it goes', () {
    for (var column = 0; column <= SceneRelief.across; column++) {
      expect(portrait.near[column], 0);
      expect(portrait.near[SceneRelief.down * (SceneRelief.across + 1) + column], 0);
    }
  });

  test('knows where the light is, and its colour', () {
    final sunset = SceneRelief.fromPixels(
      picture((x, y) => y < height ~/ 2 ? const Color(0xFFFF8030) : const Color(0xFF101014)),
    );
    expect(sunset.light[10], greaterThan(0.5));
    expect(sunset.light[SceneRelief.points - 10], lessThan(0.15));
    expect(sunset.tone.r, 1);
    expect(sunset.tone.b, lessThan(0.4));
  });

  test('a dark picture gives way as evenly as a bright one', () {
    Color at(int x, int y, double light) =>
        Color.from(alpha: 1, red: light * x / width, green: light * x / width, blue: light * x / width);
    for (final light in [0.25, 1.0]) {
      final relief = SceneRelief.fromPixels(picture((x, y) => at(x, y, light)));
      expect(relief.turn.reduce((a, b) => a + b) / SceneRelief.points, closeTo(0.5, 0.02));
      expect(relief.turn[2], lessThan(0.3));
      expect(relief.turn[SceneRelief.across - 2], greaterThan(0.7));
    }
  });

  test('one plain colour moves as one piece', () {
    final plain = SceneRelief.fromPixels(picture((_, _) => const Color(0xFF000000)));
    // The ground still is a little nearer, but nothing breaks.
    expect(plain.near.every((value) => value.isFinite && value.abs() <= 0.6), isTrue);
  });

  group('the net', () {
    for (final (name, size) in const [
      ('a computer', Size(2560, 1370)),
      ('an upright phone', Size(412, 892)),
      ('a phone on its side', Size(892, 412)),
      ('a wide screen', Size(3440, 1440)),
      ('an upright tablet', Size(834, 1194)),
    ]) {
      for (final pixels in const [Size(1920, 1080), Size(1280, 900)]) {
        test('fills $name with a picture of ${pixels.width} by ${pixels.height}, without folds', () {
          for (var turn = 0; turn < 4; turn++) {
            final path = ScenePath.forTurn(turn, focus: portrait.focus, upright: size.height > size.width);
            for (final way in [0.0, 0.5, 1.0, 3.0]) {
              final net = ScenePainter.netFor(size, pixels, portrait, path.at(way));
              const row = SceneRelief.across + 1;
              for (var r = 0; r <= SceneRelief.down; r++) {
                expect(net[r * row * 2], lessThanOrEqualTo(0.01));
                expect(net[(r * row + SceneRelief.across) * 2], greaterThanOrEqualTo(size.width - 0.01));
              }
              for (var c = 0; c <= SceneRelief.across; c++) {
                expect(net[c * 2 + 1], lessThanOrEqualTo(0.01));
                expect(net[(SceneRelief.down * row + c) * 2 + 1], greaterThanOrEqualTo(size.height - 0.01));
              }
              // Nothing passes what lies next to it: no folds, and no part
              // drawn to more than twice the size of another.
              final cell = net[2 * (row + 1)] - net[2 * row];
              for (var i = 0; i < SceneRelief.points; i++) {
                if (i % row < SceneRelief.across) {
                  expect(net[(i + 1) * 2] - net[i * 2], inInclusiveRange(cell * 0.5, cell * 2));
                }
              }
            }
          }
        });
      }
    }
  });

  test('two scenes in a row never take the same way', () {
    for (final upright in [true, false]) {
      final ways = [
        for (var turn = 0; turn < 4; turn++) ScenePath.forTurn(turn, focus: const Offset(0.4, 0.5), upright: upright),
      ];
      for (var turn = 0; turn < 4; turn++) {
        final next = ways[(turn + 1) % 4];
        expect((ways[turn].from.centre, ways[turn].from.zoom), isNot((next.from.centre, next.from.zoom)));
      }
    }
  });

  test('a scene that has to wait for the next one comes to rest', () {
    final path = ScenePath.forTurn(1, focus: const Offset(0.5, 0.5), upright: false);
    final end = path.at(1).centre.dx;
    final later = path.at(2).centre.dx, latest = path.at(50).centre.dx;
    expect((latest - later).abs(), lessThan(1e-3));
    expect((latest - end).abs(), lessThan(math.max(0.02, (end - path.at(0).centre.dx).abs())));
  });
}
