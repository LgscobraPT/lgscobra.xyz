import 'dart:math' as math;
import 'dart:typed_data';

/// A colour the way an eye sorts it (OKLCH): how light, how strong, and which.
///
/// Two colours with the same [light] look equally bright whatever their [hue],
/// which HSL does not give: its yellow glares where its blue is dark.
class Tone {
  const Tone(this.light, this.chroma, this.hue);

  /// From red, green and blue, each 0 to 1.
  factory Tone.fromRgb(double red, double green, double blue) {
    final r = _toLinear(red), g = _toLinear(green), b = _toLinear(blue);
    final l = _cubeRoot(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
    final m = _cubeRoot(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
    final s = _cubeRoot(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
    final across = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s;
    final along = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s;
    return Tone(
      0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
      math.sqrt(across * across + along * along),
      (math.atan2(along, across) * 180 / math.pi + 360) % 360,
    );
  }

  /// From 0xRRGGBB, whatever stands in front of it.
  factory Tone.fromRgb24(int rgb) =>
      Tone.fromRgb((rgb >> 16 & 0xFF) / 255, (rgb >> 8 & 0xFF) / 255, (rgb & 0xFF) / 255);

  /// 0 is black, 1 is white.
  final double light;

  /// 0 is grey; what a screen can show ends between 0.13 and 0.32.
  final double chroma;

  /// In degrees: 30 is red, 60 orange, 100 yellow, 145 green, 195 turquoise,
  /// 255 blue, 300 violet, 350 pink.
  final double hue;

  Tone copyWith({double? light, double? chroma, double? hue}) =>
      Tone(light ?? this.light, chroma ?? this.chroma, hue ?? this.hue);

  /// How far apart two hues are, at most 180.
  static double between(double a, double b) {
    final way = (a - b).abs() % 360;
    return way > 180 ? 360 - way : way;
  }

  /// As 0xRRGGBB. What no screen can show loses strength until one can: its
  /// hue and its brightness stay.
  int toRgb24() {
    var low = 0.0, high = chroma;
    var rgb = _rgb(chroma);
    if (!_fits(rgb)) {
      for (var i = 0; i < 12; i++) {
        final middle = (low + high) / 2;
        if (_fits(_rgb(middle))) {
          low = middle;
        } else {
          high = middle;
        }
      }
      rgb = _rgb(low);
    }
    int part(double value) => (_fromLinear(value.clamp(0.0, 1.0)) * 255).round();
    return part(rgb.$1) << 16 | part(rgb.$2) << 8 | part(rgb.$3);
  }

  static bool _fits((double, double, double) rgb) {
    bool inside(double value) => value > -0.0005 && value < 1.0005;
    return inside(rgb.$1) && inside(rgb.$2) && inside(rgb.$3);
  }

  (double, double, double) _rgb(double chroma) {
    final across = chroma * math.cos(hue * math.pi / 180);
    final along = chroma * math.sin(hue * math.pi / 180);
    double cube(double value) => value * value * value;
    final l = cube(light + 0.3963377774 * across + 0.2158037573 * along);
    final m = cube(light - 0.1055613458 * across - 0.0638541728 * along);
    final s = cube(light - 0.0894841775 * across - 1.2914855480 * along);
    return (
      4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
      -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
      -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s,
    );
  }

  static double _cubeRoot(double value) => math.pow(math.max(0, value), 1 / 3).toDouble();
  static double _toLinear(double value) =>
      value <= 0.04045 ? value / 12.92 : math.pow((value + 0.055) / 1.055, 2.4).toDouble();
  static double _fromLinear(double value) =>
      value <= 0.0031308 ? value * 12.92 : 1.055 * math.pow(value, 1 / 2.4).toDouble() - 0.055;

  @override
  String toString() => 'Tone(${light.toStringAsFixed(2)}, ${chroma.toStringAsFixed(3)}, ${hue.round()})';
}

/// What a picture is painted with.
class PictureTones {
  const PictureTones({required this.ground, required this.accent, required this.second});

  /// What most of it is steeped in: the haze over a desert, the night over a
  /// city. Its chroma says how much; near 0 for black and white.
  final Tone ground;

  /// The colour one remembers: a red coat in a grey crowd.
  final Tone accent;

  /// The one beside it, or [accent] again where there is no other.
  final Tone second;

  bool get isGrey => accent.chroma < _grey;

  static const double _grey = 0.012;
  static const double _leastSight = 0.000010;
  static const int _sectors = 36;

  /// Reads [pixels], red, green and blue one after the other ([step] 4 where
  /// alpha follows). Null for a picture with nothing in it.
  static PictureTones? read(Uint8List pixels, {int step = 4}) {
    final count = pixels.length ~/ step;
    // One sum for each tenth of the colour circle: how much of the picture is
    // steeped in it, and how much of it catches the eye.
    final steeped = Float64List(_sectors), vivid = Float64List(_sectors);
    final lights = Float64List(_sectors), chromas = Float64List(_sectors);
    final across = Float64List(_sectors), along = Float64List(_sectors);
    var seen = 0, strength = 0.0, brightness = 0.0;
    for (var i = 0; i < count; i++) {
      final at = i * step;
      if (step == 4 && pixels[at + 3] < 128) continue;
      final tone = Tone.fromRgb(pixels[at] / 255, pixels[at + 1] / 255, pixels[at + 2] / 255);
      seen++;
      brightness += tone.light;
      // In the dark a colour is a number that nobody sees.
      final visible = ((tone.light - 0.16) / 0.24).clamp(0.0, 1.0);
      final chroma = tone.chroma * visible;
      // Not the cast of an old print either.
      if (chroma < 0.010) continue;
      strength += chroma;
      // Faces and hands are in every picture and say nothing about this one.
      final skin =
          (1 - Tone.between(tone.hue, 52) / 26).clamp(0.0, 1.0) *
          (1 - (tone.chroma - 0.075).abs() / 0.06).clamp(0.0, 1.0) *
          ((tone.light - 0.35) / 0.15).clamp(0.0, 1.0);
      final weight = 1 - 0.75 * skin;
      final sector = (tone.hue / 360 * _sectors).floor() % _sectors;
      steeped[sector] += chroma * weight;
      final eye = math.pow(chroma, 2.2) * weight;
      vivid[sector] += eye;
      lights[sector] += tone.light * eye;
      chromas[sector] += tone.chroma * eye;
      across[sector] += math.cos(tone.hue * math.pi / 180) * eye;
      along[sector] += math.sin(tone.hue * math.pi / 180) * eye;
    }
    if (seen == 0) return null;
    strength /= seen;
    brightness /= seen;

    Tone toneAt(int sector) {
      var weight = 0.0, light = 0.0, chroma = 0.0, x = 0.0, y = 0.0;
      for (var way = -1; way <= 1; way++) {
        final i = (sector + way) % _sectors;
        weight += vivid[i];
        light += lights[i];
        chroma += chromas[i];
        x += across[i];
        y += along[i];
      }
      if (weight == 0) return Tone(brightness, 0, 250);
      return Tone(light / weight, chroma / weight, (math.atan2(y, x) * 180 / math.pi + 360) % 360);
    }

    final haze = _smooth(steeped), sights = _smooth(vivid);
    final ground = toneAt(_peak(haze)).copyWith(light: brightness, chroma: strength);
    final first = _peak(sights);
    final accent = toneAt(first);
    // Too little colour to speak of. One red coat is enough.
    if (sights[first] / seen < _leastSight) {
      final grey = Tone(0.75, 0, ground.hue);
      return PictureTones(ground: ground.copyWith(chroma: 0), accent: grey, second: grey);
    }
    final other = _peak(sights, awayFrom: accent.hue);
    final hasOther = other >= 0 && sights[other] > sights[first] * 0.05;
    return PictureTones(ground: ground, accent: accent, second: hasOther ? toneAt(other) : accent);
  }

  static Float64List _smooth(Float64List sums) => Float64List.fromList([
    for (var i = 0; i < _sectors; i++) sums[i] + 0.7 * (sums[(i + 1) % _sectors] + sums[(i - 1) % _sectors]),
  ]);

  /// The fullest sector; -1 where none is at least 60 degrees [awayFrom].
  static int _peak(Float64List sums, {double? awayFrom}) {
    var best = -1;
    for (var i = 0; i < _sectors; i++) {
      final hue = (i + 0.5) * 360 / _sectors;
      if (awayFrom != null && Tone.between(hue, awayFrom) < 60) continue;
      if (best < 0 || sums[i] > sums[best]) best = i;
    }
    return best;
  }

  @override
  String toString() => 'PictureTones(ground: $ground, accent: $accent, second: $second)';
}
