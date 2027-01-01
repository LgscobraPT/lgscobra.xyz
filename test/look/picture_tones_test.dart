import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/look/picture_tones.dart';

/// A picture with so many fields of each colour.
Uint8List _picture(Map<int, int> fields) => Uint8List.fromList([
  for (final MapEntry(key: rgb, value: count) in fields.entries)
    for (var i = 0; i < count; i++) ...[rgb >> 16 & 0xFF, rgb >> 8 & 0xFF, rgb & 0xFF, 0xFF],
]);

void main() {
  group('Tone', () {
    test('goes to what an eye sees and back', () {
      for (final rgb in [0x000000, 0xFFFFFF, 0xE5383B, 0x1D4E89, 0xF4D35E, 0x3A7D44, 0x777777]) {
        expect(Tone.fromRgb24(rgb).toRgb24(), rgb, reason: rgb.toRadixString(16));
      }
    });

    test('keeps hue and brightness of a colour no screen can show', () {
      const wanted = Tone(0.8, 0.35, 30);
      final shown = Tone.fromRgb24(wanted.toRgb24());
      expect(Tone.between(shown.hue, wanted.hue), lessThan(3));
      expect(shown.light, closeTo(wanted.light, 0.02));
      expect(shown.chroma, lessThan(wanted.chroma));
    });

    test('goes the short way round between two hues', () {
      expect(Tone.between(350, 10), 20);
      expect(Tone.between(10, 350), 20);
      expect(Tone.between(0, 180), 180);
    });
  });

  group('PictureTones', () {
    test('has nothing to say about no picture', () => expect(PictureTones.read(Uint8List(0)), isNull));

    test('finds both colours of a film graded in orange and teal', () {
      final tones = PictureTones.read(_picture({0x0B3A40: 500, 0xE07B2A: 300, 0x101010: 200}))!;
      expect(tones.isGrey, isFalse);
      final hues = [tones.accent.hue, tones.second.hue];
      expect(hues.where((hue) => Tone.between(hue, 57) < 20), hasLength(1));
      expect(hues.where((hue) => Tone.between(hue, 205) < 25), hasLength(1));
    });

    test('finds the red coat in a black and white film', () {
      final tones = PictureTones.read(_picture({0x202020: 500, 0x808080: 440, 0xB3202A: 60}))!;
      expect(Tone.between(tones.accent.hue, 24), lessThan(15));
    });

    test('calls a picture without colours grey', () {
      expect(PictureTones.read(_picture({0x111111: 400, 0x999999: 400, 0xEEEEEE: 100}))!.isGrey, isTrue);
    });

    test('does not take a face for the colour of a film', () {
      final tones = PictureTones.read(_picture({0xC99A7E: 500, 0x1746A2: 300, 0x080808: 200}))!;
      expect(Tone.between(tones.accent.hue, 262), lessThan(20));
    });
  });
}
