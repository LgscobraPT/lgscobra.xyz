import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/subtitle_sync/voice_sound.dart';

import 'made_up_film.dart';

void main() {
  final tone = Float32List.fromList([for (var i = 0; i < 9000; i++) 0.5 * math.sin(i * 0.2)]);

  test('gives the sound back', () {
    final heard = readVoiceSound(adpcmWav(tone))!;
    // Whole blocks only.
    expect(heard, hasLength(4 * 2041));
    for (var i = 200; i < heard.length; i++) {
      expect(heard[i], closeTo(tone[i], 0.05), reason: 'sample $i');
    }
  });

  test('leaves a last piece out that was cut off', () {
    final wav = adpcmWav(tone);
    expect(readVoiceSound(Uint8List.sublistView(wav, 0, wav.length - 100)), hasLength(3 * 2041));
  });

  test('refuses what is no such sound', () {
    expect(readVoiceSound(Uint8List(0)), isNull);
    expect(readVoiceSound(Uint8List.fromList(List.filled(500, 60))), isNull);
    final plain = adpcmWav(tone)..[20] = 1;
    expect(readVoiceSound(plain), isNull);
  });
}
