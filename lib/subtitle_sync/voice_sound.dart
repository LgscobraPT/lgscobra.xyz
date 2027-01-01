import 'dart:typed_data';

/// Reads the WAV files the server makes: one channel of IMA ADPCM, four bits a
/// sample, which is half the size of the plain kind and still easy to read.
///
/// The server writes them while they are sent, so neither their end nor the
/// lengths in the header can be trusted. Null when it is something else.
Float32List? readVoiceSound(Uint8List wav) {
  if (wav.length < 64) return null;
  final data = ByteData.sublistView(wav);
  if (data.getUint32(0) != _riff || data.getUint32(8) != _wave) return null;
  int? blockSize;
  var at = 12;
  while (at + 8 <= wav.length) {
    final name = data.getUint32(at), length = data.getUint32(at + 4, Endian.little);
    at += 8;
    if (name == _fmt) {
      if (at + 16 > wav.length) return null;
      final kind = data.getUint16(at, Endian.little), channels = data.getUint16(at + 2, Endian.little);
      if (kind != _imaAdpcm || channels != 1) return null;
      blockSize = data.getUint16(at + 12, Endian.little);
    } else if (name == _data) {
      return blockSize == null || blockSize < 5 ? null : _decode(wav, at, blockSize);
    }
    at += length + (length & 1);
  }
  return null;
}

const int _riff = 0x52494646;
const int _wave = 0x57415645;
const int _fmt = 0x666d7420;
const int _data = 0x64617461;
const int _imaAdpcm = 0x11;

Float32List _decode(Uint8List wav, int start, int blockSize) {
  final blocks = (wav.length - start) ~/ blockSize;
  final perBlock = (blockSize - 4) * 2 + 1;
  final sound = Float32List(blocks * perBlock);
  var out = 0;
  for (var block = 0; block < blocks; block++) {
    var at = start + block * blockSize;
    var level = (wav[at] | wav[at + 1] << 8).toSigned(16);
    var step = wav[at + 2].clamp(0, 88);
    sound[out++] = level / 32768;
    final end = at + blockSize;
    for (at += 4; at < end; at++) {
      for (var half = 0; half < 8; half += 4) {
        final bits = wav[at] >> half & 15;
        final size = _steps[step];
        var change = size >> 3;
        if (bits & 1 != 0) change += size >> 2;
        if (bits & 2 != 0) change += size >> 1;
        if (bits & 4 != 0) change += size;
        level = (bits & 8 != 0 ? level - change : level + change).clamp(-32768, 32767);
        step = (step + _turns[bits & 7]).clamp(0, 88);
        sound[out++] = level / 32768;
      }
    }
  }
  return sound;
}

const List<int> _turns = [-1, -1, -1, -1, 2, 4, 6, 8];

const List<int> _steps = [
  7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, 45, 50, 55, 60, 66, 73, 80, 88, 97, //
  107, 118, 130, 143, 157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408, 449, 494, 544, 598, 658, 724, 796, //
  876, 963, 1060, 1166, 1282, 1411, 1552, 1707, 1878, 2066, 2272, 2499, 2749, 3024, 3327, 3660, 4026, 4428, 4871, //
  5358, 5894, 6484, 7132, 7845, 8630, 9493, 10442, 11487, 12635, 13899, 15289, 16818, 18500, 20350, 22385, 24623, //
  27086, 29794, 32767,
];
