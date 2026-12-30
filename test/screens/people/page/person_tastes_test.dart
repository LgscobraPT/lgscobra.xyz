import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/screens/people/page/person_tastes.dart';

void main() {
  const sizes = [Size(1100, 362), Size(340, 342), Size(700, 342), Size(2100, 362)];
  final balls = {
    'as many as there are': [115.0, 110.0, 100.0, 88.0, 84.0, 82.0, 76.0, 74.0],
    'one that is most of it': [118.0, 40.0, 30.0, 27.0, 27.0],
    'one alone': [118.0],
  };

  for (final size in sizes) {
    balls.forEach((what, radii) {
      test('in ${size.width.round()}x${size.height.round()}, $what: all of them inside, apart, and soon at rest', () {
        final small = [for (final radius in radii) math.min(radius, size.width / 4)];
        final room = BallRoom.fitting(size, small)..isOpen = true;
        var seconds = 0.0;
        while (!room.isAtRest && seconds < 12) {
          room.move(1 / 60);
          seconds += 1 / 60;
        }
        expect(room.isAtRest, isTrue, reason: 'it would be drawn for ever');
        expect(seconds, lessThan(6));
        for (final (i, place) in room.places.indexed) {
          final r = room.radii[i];
          expect(place.dx, inInclusiveRange(r - 3, size.width - r + 3));
          expect(place.dy, inInclusiveRange(r - 0.5, size.height - r + 0.5));
          for (var other = i + 1; other < room.places.length; other++) {
            expect((room.places[other] - place).distance, greaterThan(r + room.radii[other] - 1));
          }
        }
      });
    });
  }

  test('a ball that is held comes along, and falls back', () {
    final room = BallRoom.fitting(const Size(800, 340), [80, 70, 60])
      ..isOpen = true
      ..settle();
    final from = room.places[2];
    final held = room.at(from)!;
    expect(held, 2);
    room.drag(held, const Offset(700, 80));
    for (var i = 0; i < 60; i++) {
      room.move(1 / 60);
    }
    expect((room.places[2] - const Offset(700, 80)).distance, lessThan(12));
    room
      ..release(held)
      ..settle();
    expect(room.isAtRest, isTrue);
    expect((room.places[2] - const Offset(400, 170)).distance, lessThan(260));
  });
}
