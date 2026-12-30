import 'package:flutter/material.dart';

import '../utils/media_image_helper.dart';
import 'avatar_gallery.dart';

/// The square of a picture that a profile shows.
///
/// It is written behind the address of the picture, where neither servers nor
/// versions of the app from before it take notice of it.
@immutable
class AvatarCut {
  const AvatarCut({required this.x, required this.y, required this.side, required this.aspect});

  /// The middle, as parts of the picture's width and height.
  final double x;
  final double y;

  /// How large it is, as a part of the picture's height.
  final double side;

  /// The picture's width for each unit of its height.
  final double aspect;

  static final _behind = RegExp(r'#cut=(\d\.\d+),(\d\.\d+),(\d\.\d+),(\d\.\d+)$');

  String behind(String url) => '$url#cut=${[x, y, side, aspect].map((part) => part.toStringAsFixed(3)).join(',')}';

  static ({String url, AvatarCut? cut}) read(String value) {
    final match = _behind.firstMatch(value);
    if (match == null) return (url: value, cut: null);
    double part(int index) => double.parse(match[index]!);
    final cut = AvatarCut(x: part(1), y: part(2), side: part(3), aspect: part(4));
    final sound = cut.side >= 0.05 && cut.side <= 1 && cut.aspect >= 0.2;
    return (url: value.substring(0, match.start), cut: sound ? cut : null);
  }

  @override
  bool operator ==(Object other) =>
      other is AvatarCut && other.x == x && other.y == y && other.side == side && other.aspect == aspect;

  @override
  int get hashCode => Object.hash(x, y, side, aspect);
}

/// A picture from an address filling a square of [size], cut as the address
/// says. Without a word on it portraits keep the face, which sits in the upper
/// part, and lower in AniList's, where hair takes more room.
class AvatarPicture extends StatelessWidget {
  AvatarPicture(String value, {super.key, required this.size, required this.pixels, this.placeholder})
    : _source = AvatarCut.read(value);

  final ({String url, AvatarCut? cut}) _source;
  final double size;

  /// The side it is decoded for, in pixels of the screen.
  final int pixels;

  /// Stands in while there is no picture, or for good when it does not load.
  final Widget? placeholder;

  static ImageProvider provider(String value, int pixels) => _provide(AvatarCut.read(value), pixels);

  static ImageProvider _provide(({String url, AvatarCut? cut}) source, int pixels) {
    // The bound holds the whole picture, of which the square is only a part:
    // the shorter side has to have the pixels, not the longer one.
    final height = source.cut == null ? pixels * 2 : (pixels / source.cut!.side).ceil();
    final width = source.cut == null ? pixels * 2 : (height * source.cut!.aspect).ceil();
    return MediaImageHelper.serverArtworkProvider(imageUrl: source.url, memWidth: width, memHeight: height);
  }

  @override
  Widget build(BuildContext context) {
    final cut = _source.cut;
    return SizedBox.square(
      dimension: size,
      child: Image(
        image: _provide(_source, pixels),
        fit: cut == null ? BoxFit.cover : BoxFit.fill,
        alignment: Alignment(0, _source.url.startsWith(AvatarGallery.charactersFrom) ? -0.25 : -0.5),
        filterQuality: FilterQuality.medium,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => placeholder ?? const SizedBox.shrink(),
        frameBuilder: (_, child, frame, wasSynchronouslyLoaded) {
          if (!wasSynchronouslyLoaded && frame == null) return placeholder ?? const SizedBox.shrink();
          return cut == null ? child : _Cut(cut: cut, size: size, child: child);
        },
      ),
    );
  }
}

/// Lays the whole picture out so that only its cut falls inside the square.
class _Cut extends StatelessWidget {
  const _Cut({required this.cut, required this.size, required this.child});

  final AvatarCut cut;
  final double size;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final height = size / cut.side;
    final width = height * cut.aspect;
    return ClipRect(
      child: OverflowBox(
        alignment: Alignment.topLeft,
        minWidth: width,
        maxWidth: width,
        minHeight: height,
        maxHeight: height,
        child: Transform.translate(offset: Offset(size / 2 - cut.x * width, size / 2 - cut.y * height), child: child),
      ),
    );
  }
}
