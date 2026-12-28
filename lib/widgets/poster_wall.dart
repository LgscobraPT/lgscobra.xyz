import 'dart:async';

import 'package:flutter/material.dart';

import '../app_config.dart';
import '../services/sign_in_posters.dart';
import '../utils/media_image_helper.dart';

/// Posters of the library's films and series drifting past behind the sign-in
/// form, in tilted rows that move against each other. Empty while no posters
/// are known ([SignInPosters]).
class PosterWall extends StatefulWidget {
  const PosterWall({super.key, this.load = _knownPosters});

  final Future<List<String>> Function() load;

  static Future<List<String>> _knownPosters() async {
    final remembered = await SignInPosters.remembered();
    return remembered.isNotEmpty ? remembered : SignInPosters.shared();
  }

  @override
  State<PosterWall> createState() => _PosterWallState();
}

class _PosterWallState extends State<PosterWall> with SingleTickerProviderStateMixin {
  static const _gap = 16.0;
  static const _tilt = -0.10;

  /// Requested height; enough for a tile on every screen the app runs on.
  static const _imageHeight = 480;

  late final AnimationController _drift = AnimationController(vsync: this, duration: const Duration(seconds: 90));
  List<String> _ids = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final ids = await widget.load();
    if (!mounted || ids.isEmpty) return;
    setState(() => _ids = ids);
    _updateDrift();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateDrift();
  }

  void _updateDrift() {
    if (_ids.isEmpty || MediaQuery.disableAnimationsOf(context)) {
      _drift.stop();
    } else if (!_drift.isAnimating) {
      unawaited(_drift.repeat().orCancel.catchError((Object _) {}));
    }
  }

  @override
  void dispose() {
    _drift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_ids.isEmpty) return const SizedBox.shrink();
    return ExcludeSemantics(
      child: IgnorePointer(
        child: ClipRect(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final size = constraints.biggest;
              final tileHeight = (size.shortestSide * 0.30).clamp(150.0, 330.0);
              final tileWidth = tileHeight / 1.5;
              // The tilt uncovers the corners; the rows reach past them.
              final width = size.width + size.height * _tilt.abs() * 2;
              final rows = ((size.height + size.width * _tilt.abs()) / (tileHeight + _gap)).ceil();
              return OverflowBox(
                maxWidth: double.infinity,
                maxHeight: double.infinity,
                child: Transform.rotate(
                  angle: _tilt,
                  child: SizedBox(
                    width: width,
                    child: Column(
                      mainAxisSize: .min,
                      children: [
                        for (var row = 0; row < rows; row++)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: _gap / 2),
                            child: _PosterRow(
                              drift: _drift,
                              reverse: row.isOdd,
                              width: width,
                              tile: Size(tileWidth, tileHeight),
                              gap: _gap,
                              ids: [
                                for (var i = row; i < _ids.length; i += rows) _ids[i],
                                // Too few titles to give every row its own.
                                if (row >= _ids.length) _ids[row % _ids.length],
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _PosterRow extends StatelessWidget {
  const _PosterRow({
    required this.drift,
    required this.reverse,
    required this.width,
    required this.tile,
    required this.gap,
    required this.ids,
  });

  final Animation<double> drift;
  final bool reverse;
  final double width;
  final Size tile;
  final double gap;
  final List<String> ids;

  @override
  Widget build(BuildContext context) {
    final step = tile.width + gap;
    // One turn of the row's titles, plus what fills the screen at its end.
    final loop = ids.length * step;
    final count = ids.length + (width / step).ceil();
    return SizedBox(
      width: width,
      height: tile.height,
      child: AnimatedBuilder(
        animation: drift,
        builder: (context, child) {
          final shift = drift.value * loop;
          return Transform.translate(offset: Offset(reverse ? shift - loop : -shift, 0), child: child);
        },
        // Painted once, then only moved.
        child: RepaintBoundary(
          child: OverflowBox(
            alignment: Alignment.centerLeft,
            maxWidth: double.infinity,
            child: Row(
              mainAxisSize: .min,
              children: [
                for (var i = 0; i < count; i++)
                  Padding(
                    padding: EdgeInsets.only(right: gap),
                    child: _Poster(id: ids[i % ids.length], size: tile),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Poster extends StatelessWidget {
  const _Poster({required this.id, required this.size});

  final String id;
  final Size size;

  @override
  Widget build(BuildContext context) {
    final ratio = MediaQuery.devicePixelRatioOf(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(size.width * 0.06),
      child: SizedBox.fromSize(
        size: size,
        child: Image(
          image: MediaImageHelper.serverArtworkProvider(
            imageUrl: publicImageUrl(fixedServerUrl, id, height: _PosterWallState._imageHeight),
            memWidth: (size.width * ratio).round(),
            memHeight: (size.height * ratio).round(),
          ),
          fit: BoxFit.cover,
          // A title removed from the library leaves its place empty.
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
          frameBuilder: (_, child, frame, wasSynchronouslyLoaded) => wasSynchronouslyLoaded
              ? child
              : AnimatedOpacity(
                  opacity: frame == null ? 0 : 1,
                  duration: const Duration(milliseconds: 700),
                  child: child,
                ),
        ),
      ),
    );
  }
}
