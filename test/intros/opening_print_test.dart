import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/intros/opening_print.dart';

import 'tunes.dart';

void main() {
  OpeningPrint listen(Uint8List sound) => OpeningPrint.of(sound)!;

  test('the same song is known at another volume, a little later and with noise over it', () {
    final print = listen(tune(1));
    expect(print.sameAs(listen(tune(1))), isTrue);
    expect(print.sameAs(listen(tune(1, volume: 0.2))), isTrue);
    expect(print.sameAs(listen(tune(1, from: 2.3, volume: 0.6, noise: 0.02))), isTrue);
    expect(listen(tune(1, from: 3.1)).sameAs(print), isTrue);
  });

  test('another song is not', () {
    final prints = [for (var song = 1; song <= 12; song++) listen(tune(song))];
    for (var a = 0; a < prints.length; a++) {
      for (var b = a + 1; b < prints.length; b++) {
        expect(prints[a].differenceTo(prints[b]), greaterThan(OpeningPrint.sameBelow + 0.03), reason: '$a and $b');
      }
    }
  });

  test('silence and a moment of sound say nothing', () {
    expect(OpeningPrint.of(Uint8List(80000)..fillRange(0, 80000, 0xff)), isNull);
    expect(OpeningPrint.of(Uint8List.sublistView(tune(1), 0, 20000)), isNull);
    expect(OpeningPrint.of(Uint8List(0)), isNull);
  });

  test('silence they share does not make two songs the same', () {
    Uint8List after4s(int song) => Uint8List(80000)
      ..fillRange(0, 32000, 0xff)
      ..setAll(32000, Uint8List.sublistView(tune(song), 0, 48000));
    expect(listen(after4s(1)).sameAs(listen(after4s(2))), isFalse);
    expect(listen(after4s(1)).sameAs(listen(tune(1))), isTrue);
  });

  test('it is kept as text', () {
    final print = listen(tune(3));
    final encoded = print.encode();
    expect(encoded.length, lessThan(450));
    expect(OpeningPrint.decode(encoded)!.words, print.words);
    expect(OpeningPrint.decode('no print'), isNull);
    expect(OpeningPrint.decode('AAAA'), isNull);
  });

  test('it listens inside the opening, however short', () {
    for (final seconds in [5, 12, 30, 90, 170]) {
      final (:offset, :length) = OpeningPrint.windowOf(Duration(seconds: seconds));
      expect(offset + length, lessThanOrEqualTo(Duration(seconds: seconds)));
      expect(length.inMilliseconds, math.min(10000, seconds * 1000 - offset.inMilliseconds));
    }
  });
}
