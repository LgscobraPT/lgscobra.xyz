import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';

import 'opening_shapes.dart';

/// What the opening is drawn from: the logo taken apart, its light, and the
/// letters of the app's name.
class OpeningArt {
  OpeningArt._({
    required this.upperHalf,
    required this.lowerHalf,
    required this.cobra,
    required this.cobraCells,
    required this.window,
    required this.letters,
    required this.glow,
    required this.dot,
  });

  /// Size of the drawing in assets/lgscobra.svg.
  static const Size logoSize = Size(144, 208);

  /// The two ends of the bolt. The lightning goes in at one and out at the other.
  static const Offset topTip = Offset(121.7, 8.9);
  static const Offset bottomTip = Offset(9, 200.7);

  /// Where the snake enters the cobra: the foot of its body.
  static const Offset cobraFoot = Offset(65, 131);

  final Path upperHalf;
  final Path lowerHalf;
  final Path cobra;

  /// The parts of the cobra from its foot to its head, which light up in turn.
  final List<Path> cobraCells;

  /// The logo without gaps, through which the app comes into view.
  final Path window;
  final List<({Path path, double width})> letters;
  final ui.Image? glow;

  /// One soft round light, white, for everything that shines.
  final ui.Image dot;

  static Future<OpeningArt> load(AssetBundle bundle) async {
    final (svg, glow) = await (bundle.loadString('assets/lgscobra.svg'), _loadGlow(bundle)).wait;
    return OpeningArt._fromSvg(svg, glow);
  }

  factory OpeningArt._fromSvg(String svg, ui.Image? glow) {
    final data = RegExp(' d="([^"]+)"').firstMatch(svg)!.group(1)!;
    final parts = [for (final part in data.split('M').skip(1)) parseSvgPath('M$part')];
    // The drawing holds the lower half, the upper half with the L of the
    // cobra's foot, and then the cobra. Eye and nostril are holes in its head.
    final cobra = Path()..fillType = PathFillType.evenOdd;
    for (final part in parts.skip(2)) {
      cobra.addPath(part, Offset.zero);
    }
    final cells = <Path>[];
    final holes = <Path>[];
    for (final part in parts.skip(2)) {
      final bounds = part.getBounds();
      final isHole = bounds.width < 9 && bounds.top < 87 && bounds.height < 6 && bounds.left > 79;
      (isHole ? holes : cells).add(Path()..addPath(part, Offset.zero));
    }
    cells.sort((a, b) => b.getBounds().bottom.compareTo(a.getBounds().bottom));
    for (final cell in cells.where((cell) => cell.getBounds().height > 40)) {
      cell.fillType = PathFillType.evenOdd;
      for (final hole in holes) {
        cell.addPath(hole, Offset.zero);
      }
    }
    return OpeningArt._(
      upperHalf: parts[1],
      lowerHalf: parts[0],
      cobra: cobra,
      cobraCells: cells,
      window: parseSvgPath(openingWindow),
      letters: [for (final letter in openingLetters) (path: parseSvgPath(letter.path), width: letter.width)],
      glow: glow,
      dot: _drawDot(),
    );
  }

  static Future<ui.Image?> _loadGlow(AssetBundle bundle) async {
    final bytes = await bundle.load('assets/opening/glow.webp');
    final codec = await ui.instantiateImageCodec(Uint8List.sublistView(bytes));
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }

  static ui.Image _drawDot() {
    const radius = 48.0;
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawCircle(
      const Offset(radius, radius),
      radius,
      Paint()
        ..shader = ui.Gradient.radial(
          const Offset(radius, radius),
          radius,
          // Falls as light does, and is gone at the edge.
          [for (var i = 0; i <= 8; i++) Color.fromRGBO(255, 255, 255, math.pow(1 - i / 8, 2.2).toDouble())],
          [for (var i = 0; i <= 8; i++) i / 8],
        ),
    );
    final picture = recorder.endRecording();
    final image = picture.toImageSync(radius.round() * 2, radius.round() * 2);
    picture.dispose();
    return image;
  }

  void dispose() {
    glow?.dispose();
    dot.dispose();
  }
}

/// Reads the few commands the logo and the letters use: M, L, Q, C and Z, all
/// absolute.
Path parseSvgPath(String data) {
  final path = Path();
  final tokens = RegExp(r'[A-Za-z]|-?\d*\.?\d+').allMatches(data).map((match) => match.group(0)!).toList();
  var i = 0;
  var command = '';
  double next() => double.parse(tokens[i++]);
  while (i < tokens.length) {
    if (tokens[i].contains(RegExp('[A-Za-z]'))) command = tokens[i++];
    switch (command) {
      case 'M':
        path.moveTo(next(), next());
        command = 'L';
      case 'L':
        path.lineTo(next(), next());
      case 'Q':
        path.quadraticBezierTo(next(), next(), next(), next());
      case 'C':
        path.cubicTo(next(), next(), next(), next(), next(), next());
      case 'Z':
        path.close();
      default:
        throw FormatException('Unknown command in a path', command);
    }
  }
  return path;
}

/// A line of light: bright along its middle and gone at its edges, so it looks
/// blurred without any device having to blur it.
class LightRibbon {
  LightRibbon(int points)
    : _capacity = points,
      _positions = Float32List(points * 6),
      _colors = Int32List(points * 3),
      _indices = Uint16List((points - 1) * 12) {
    for (var i = 0; i < points - 1; i++) {
      final a = i * 3;
      _indices.setAll(i * 12, [a, a + 1, a + 3, a + 1, a + 4, a + 3, a + 1, a + 2, a + 4, a + 2, a + 5, a + 4]);
    }
  }

  final int _capacity;
  final Float32List _positions;
  final Int32List _colors;
  final Uint16List _indices;

  /// Draws a ribbon through [points], which must be as many as this one was
  /// made for. [width] is from edge to edge and [strength] from 0 to 1, both by
  /// the number of the point.
  void draw(
    Canvas canvas,
    List<Offset> points,
    Color color, {
    required double Function(int index) width,
    required double Function(int index) strength,
  }) {
    assert(points.length == _capacity);
    final rgb = color.toARGB32() & 0x00FFFFFF;
    for (var i = 0; i < _capacity; i++) {
      final before = points[math.max(i - 1, 0)];
      final after = points[math.min(i + 1, _capacity - 1)];
      final along = after - before;
      final length = along.distance;
      final normal = length < 1e-6 ? Offset.zero : Offset(-along.dy / length, along.dx / length);
      final side = normal * (width(i) / 2);
      final p = points[i];
      _positions
        ..[i * 6] = p.dx - side.dx
        ..[i * 6 + 1] = p.dy - side.dy
        ..[i * 6 + 2] = p.dx
        ..[i * 6 + 3] = p.dy
        ..[i * 6 + 4] = p.dx + side.dx
        ..[i * 6 + 5] = p.dy + side.dy;
      final alpha = (strength(i).clamp(0.0, 1.0) * 255).round();
      _colors
        ..[i * 3] = rgb
        ..[i * 3 + 1] = (alpha << 24) | rgb
        ..[i * 3 + 2] = rgb;
    }
    final vertices = ui.Vertices.raw(ui.VertexMode.triangles, _positions, colors: _colors, indices: _indices);
    canvas.drawVertices(vertices, BlendMode.dst, _paint);
    vertices.dispose();
  }

  static final Paint _paint = Paint()..blendMode = BlendMode.plus;
}
