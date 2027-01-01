import 'dart:math' as math;
import 'dart:typed_data';

/// The Fourier transform for lists of one [size], a power of two, in place.
class Fourier {
  Fourier(this.size) : _cos = Float64List(size ~/ 2), _sin = Float64List(size ~/ 2), _order = Int32List(size) {
    assert(size > 1 && size & (size - 1) == 0);
    for (var i = 0; i < size ~/ 2; i++) {
      _cos[i] = math.cos(2 * math.pi * i / size);
      _sin[i] = math.sin(2 * math.pi * i / size);
    }
    for (var i = 1, j = 0; i < size; i++) {
      var bit = size >> 1;
      for (; j & bit != 0; bit >>= 1) {
        j ^= bit;
      }
      j ^= bit;
      _order[i] = j;
    }
  }

  final int size;
  final Float64List _cos;
  final Float64List _sin;
  final Int32List _order;

  /// The smallest size that holds [length] values.
  static int sizeFor(int length) {
    var size = 2;
    while (size < length) {
      size <<= 1;
    }
    return size;
  }

  void forward(Float64List re, Float64List im) => _run(re, im, 1);

  /// Without dividing by [size].
  void back(Float64List re, Float64List im) => _run(re, im, -1);

  void _run(Float64List re, Float64List im, int way) {
    final n = size;
    for (var i = 1; i < n; i++) {
      final j = _order[i];
      if (i < j) {
        final a = re[i], b = im[i];
        re[i] = re[j];
        im[i] = im[j];
        re[j] = a;
        im[j] = b;
      }
    }
    for (var half = 1; half < n; half <<= 1) {
      final stride = n ~/ (half << 1);
      for (var start = 0; start < n; start += half << 1) {
        for (var i = 0; i < half; i++) {
          final c = _cos[i * stride], s = -way * _sin[i * stride];
          final p = start + i, q = p + half;
          final a = re[q] * c - im[q] * s, b = re[q] * s + im[q] * c;
          re[q] = re[p] - a;
          im[q] = im[p] - b;
          re[p] += a;
          im[p] += b;
        }
      }
    }
  }
}
