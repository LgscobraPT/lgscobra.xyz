import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../media/media_item.dart';
import '../../../media/media_server_client.dart';
import '../../../mpv/mpv.dart';
import '../../../utils/media_image_helper.dart';
import '../../optimized_media_image.dart';
import '../player_chrome_controller.dart';
import 'pause_cast_panel.dart';
import 'pause_layout.dart';
import 'pause_screen_controller.dart';
import 'picture_shift.dart';

/// The player with its pause screen: on a pause the picture steps aside, and
/// whoever is in the film appears next to it.
///
/// [child] is the video with the player's buttons. It lies over everything the
/// film does not cover, and under the cast.
class PauseScreenHost extends StatefulWidget {
  const PauseScreenHost({
    super.key,
    required this.controller,
    required this.chrome,
    required this.player,
    required this.item,
    required this.client,
    required this.fills,
    required this.movesPicture,
    required this.touch,
    required this.child,
  });

  final PauseScreenController controller;
  final PlayerChromeController chrome;
  final Player player;
  final MediaItem item;
  final MediaServerClient? client;

  /// The picture is cropped, stretched or zoomed to cover the window.
  final bool fills;

  /// The picture can step aside; otherwise the cast stands over it.
  final bool movesPicture;

  /// A phone's or tablet's controls.
  final bool touch;
  final Widget child;

  @override
  State<PauseScreenHost> createState() => _PauseScreenHostState();
}

class _PauseScreenHostState extends State<PauseScreenHost> with SingleTickerProviderStateMixin {
  static const Duration _in = Duration(milliseconds: 460);
  static const Duration _out = Duration(milliseconds: 280);

  late final AnimationController _motion = AnimationController(vsync: this, duration: _in, reverseDuration: _out)
    ..addListener(_movePicture)
    ..addStatusListener(_onMotionStatus);
  late final Animation<double> _travel = CurvedAnimation(
    parent: _motion,
    curve: Curves.easeInOutCubic,
    reverseCurve: Curves.easeInCubic,
  );
  late PictureShift _shift = PictureShift(widget.player);

  /// Where things go while it is up or on its way. Null while the player is
  /// as it always was.
  PauseLayout? _layout;
  Size _size = Size.zero;
  double? _aspect;
  bool _opening = false;

  PauseScreenController get _screen => widget.controller;

  @override
  void initState() {
    super.initState();
    _screen.addListener(_onScreenChanged);
    widget.chrome.addListener(_onChromeChanged);
  }

  @override
  void didUpdateWidget(PauseScreenHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onScreenChanged);
      _screen.addListener(_onScreenChanged);
    }
    if (oldWidget.chrome != widget.chrome) {
      oldWidget.chrome.removeListener(_onChromeChanged);
      widget.chrome.addListener(_onChromeChanged);
    }
    if (oldWidget.player != widget.player) {
      // Another player starts with its picture where it belongs.
      _shift = PictureShift(widget.player);
      _aspect = null;
    }
    if (oldWidget.fills != widget.fills ||
        oldWidget.movesPicture != widget.movesPicture ||
        oldWidget.touch != widget.touch) {
      _followAfterBuild();
    }
  }

  @override
  void dispose() {
    _screen.removeListener(_onScreenChanged);
    widget.chrome.removeListener(_onChromeChanged);
    _motion.dispose();
    super.dispose();
  }

  void _onScreenChanged() {
    if (!mounted) return;
    if (_screen.isPaused && !_screen.isOpen && _layout == null) _fetchAhead();
    if (_screen.isOpen) {
      unawaited(_open());
    } else if (_layout != null) {
      _motion.reverse();
    }
    _holdButtons();
    setState(() {});
  }

  void _onChromeChanged() {
    // Without a place of its own the cast comes and goes with the buttons.
    if (!mounted || _layout == null || _layout!.arrangement == PauseArrangement.aside) return;
    _movePicture();
    setState(() {});
  }

  /// The buttons stay as long as the picture stands aside, and as long as
  /// somebody looks through a person's titles.
  void _holdButtons() {
    final aside = _layout?.arrangement == PauseArrangement.aside;
    if (_screen.isOpen && _layout != null && (aside || _screen.person != null)) {
      widget.chrome.hold(PlayerChromeHold.pauseScreen);
    } else {
      widget.chrome.release(PlayerChromeHold.pauseScreen);
    }
  }

  /// Uses the moment before it opens to have the first faces there.
  void _fetchAhead() {
    final size = widget.touch ? 42.0 : 52.0;
    for (final role in _screen.cast.take(8)) {
      unawaited(
        OptimizedMediaImage.precache(
          context,
          client: widget.client,
          imagePath: role.thumbPath,
          width: size,
          height: size,
          imageType: ImageType.avatar,
        ),
      );
    }
  }

  Future<void> _open() async {
    if (_layout != null) {
      unawaited(_motion.forward());
      return;
    }
    if (_opening) return;
    _opening = true;
    try {
      _aspect = await _shift.aspect() ?? _aspect;
    } finally {
      _opening = false;
    }
    if (!mounted || !_screen.isOpen) return;
    final layout = _resolve();
    if (layout == null) return;
    setState(() => _layout = layout);
    _holdButtons();
    unawaited(_motion.forward());
  }

  PauseLayout? _resolve() {
    final aspect = _aspect;
    return PauseLayout.resolve(
      size: _size,
      padding: MediaQuery.paddingOf(context),
      aspect: aspect ?? 16 / 9,
      fills: widget.fills,
      movesPicture: widget.movesPicture && aspect != null,
      touch: widget.touch,
    );
  }

  void _followAfterBuild() => WidgetsBinding.instance.addPostFrameCallback((_) => _follow());

  /// The window, or how the picture fits it, changed while it is up.
  void _follow() {
    if (!mounted) return;
    if (_layout == null) {
      // It may have been too small a moment ago.
      if (_screen.isOpen) unawaited(_open());
      return;
    }
    final layout = _resolve();
    if (layout == null) {
      _motion.value = 0;
      _finish();
      return;
    }
    if (layout != _layout) setState(() => _layout = layout);
    _holdButtons();
    _movePicture();
  }

  void _movePicture() {
    final layout = _layout;
    final aside = layout != null && layout.arrangement == PauseArrangement.aside;
    _screen.aside.value = aside ? _travel.value : 0;
    if (!aside || _size.isEmpty || _travel.value == 0) {
      // Below the picture is where the cast stands now.
      final below = layout?.arrangement == PauseArrangement.below && widget.chrome.controlsVisible;
      _shift.moveTo(PictureShift.whole, subtitlesInside: below && _screen.isOpen);
      return;
    }
    final place = _place(layout);
    _shift.moveTo(
      Rect.fromLTRB(
        place.left / _size.width,
        place.top / _size.height,
        place.right / _size.width,
        place.bottom / _size.height,
      ),
    );
  }

  Rect _place(PauseLayout layout) => Rect.lerp(layout.from, layout.to, _travel.value)!;

  void _onMotionStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed) _finish();
  }

  void _finish() {
    if (_layout == null) return;
    setState(() => _layout = null);
    _holdButtons();
    _movePicture();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (_size != constraints.biggest) {
          _size = constraints.biggest;
          if (_layout != null) _layout = _resolve() ?? _layout;
          _followAfterBuild();
        }
        final layout = _layout;
        final aside = layout?.arrangement == PauseArrangement.aside;
        final shown = layout != null && (aside || widget.chrome.controlsVisible);
        return Stack(
          fit: StackFit.expand,
          children: [
            if (layout != null)
              Positioned.fill(
                key: const ValueKey('surroundings'),
                child: IgnorePointer(
                  child: aside
                      ? _Surroundings(
                          motion: _travel,
                          place: () => _place(layout),
                          item: widget.item,
                          client: widget.client,
                        )
                      : AnimatedOpacity(
                          opacity: shown ? 1 : 0,
                          duration: const Duration(milliseconds: 200),
                          child: FadeTransition(
                            opacity: _motion,
                            child: _Shade(panel: layout.panel, below: layout.arrangement == PauseArrangement.below),
                          ),
                        ),
                ),
              ),
            Positioned.fill(key: const ValueKey('player'), child: widget.child),
            if (layout != null)
              Positioned.fromRect(
                key: const ValueKey('cast'),
                rect: layout.panel,
                child: _buildPanel(shown: shown),
              ),
          ],
        );
      },
    );
  }

  Widget _buildPanel({required bool shown}) {
    final usable = shown && _screen.isOpen;
    return IgnorePointer(
      ignoring: !usable,
      child: ExcludeFocus(
        excluding: !usable,
        child: AnimatedOpacity(
          opacity: shown ? 1 : 0,
          duration: const Duration(milliseconds: 200),
          child: FadeTransition(
            opacity: _motion,
            // A click between two lines is not one on the film behind them.
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: (event) => widget.chrome.recordPointerDown(event.pointer),
              onPointerUp: (event) => widget.chrome.recordPointerUp(event.pointer),
              onPointerCancel: (event) => widget.chrome.recordPointerUp(event.pointer),
              child: Material(
                type: MaterialType.transparency,
                child: PauseCastPanel(
                  controller: _screen,
                  item: widget.item,
                  client: widget.client,
                  arrival: _motion,
                  touch: widget.touch,
                  onLeave: () => widget.chrome.show(focusPlayPause: true),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Darkens the side of the picture that the cast stands on.
class _Shade extends StatelessWidget {
  const _Shade({required this.panel, required this.below});

  final Rect panel;
  final bool below;

  @override
  Widget build(BuildContext context) {
    // There the cast stands on black already.
    if (below) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final reach = math.max(0.0, constraints.maxWidth - panel.left);
        return Align(
          alignment: Alignment.centerRight,
          child: SizedBox(
            width: math.min(reach * 1.5, constraints.maxWidth),
            height: double.infinity,
            child: const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0x00000308), Color(0xB8000308), Color(0xE0000308)],
                  stops: [0, 0.42, 1],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Everything around the picture while it stands aside: black with a trace of
/// the film's own colours, and an opening where the picture shows through.
class _Surroundings extends StatelessWidget {
  const _Surroundings({required this.motion, required this.place, required this.item, required this.client});

  final Animation<double> motion;
  final Rect Function() place;
  final MediaItem item;
  final MediaServerClient? client;

  static const Color _black = Color(0xFF010307);
  static const double _corner = 14;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: motion,
      builder: (context, light) {
        // A hair inside the picture, whose edge can fall between two pixels.
        final opening = RRect.fromRectAndRadius(place().deflate(0.75), Radius.circular(_corner * motion.value));
        return Stack(
          fit: StackFit.expand,
          children: [
            ClipPath(
              clipper: _Around(opening),
              child: ColoredBox(
                color: Color.lerp(Colors.black, _black, motion.value)!,
                child: Opacity(opacity: motion.value, child: light),
              ),
            ),
            CustomPaint(painter: _Rim(opening, motion.value)),
          ],
        );
      },
      child: _Light(item: item, client: client),
    );
  }
}

class _Around extends CustomClipper<Path> {
  const _Around(this.opening);

  final RRect opening;

  @override
  Path getClip(Size size) => Path()
    ..fillType = PathFillType.evenOdd
    ..addRect(Offset.zero & size)
    ..addRRect(opening);

  @override
  bool shouldReclip(_Around oldClipper) => oldClipper.opening != opening;
}

class _Rim extends CustomPainter {
  const _Rim(this.opening, this.strength);

  final RRect opening;
  final double strength;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRRect(
      opening,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = Colors.white.withValues(alpha: 0.10 * strength),
    );
  }

  @override
  bool shouldRepaint(_Rim oldDelegate) => oldDelegate.opening != opening || oldDelegate.strength != strength;
}

/// The film's own art, so small that only its colours are left.
class _Light extends StatelessWidget {
  const _Light({required this.item, required this.client});

  final MediaItem item;
  final MediaServerClient? client;

  @override
  Widget build(BuildContext context) {
    final url = MediaImageHelper.getOptimizedImageUrl(
      client: client,
      thumbPath: item.artPath ?? item.thumbPath,
      maxWidth: 160,
      maxHeight: 90,
      pixelRatio: 1,
      imageType: ImageType.thumb,
    );
    if (url.isEmpty) return const SizedBox.expand();
    return Image(
      image: MediaImageHelper.serverArtworkProvider(imageUrl: url, memWidth: 9, memHeight: 9),
      fit: BoxFit.cover,
      filterQuality: FilterQuality.high,
      color: Colors.black.withValues(alpha: 0.84),
      colorBlendMode: BlendMode.srcATop,
      frameBuilder: (context, child, frame, atOnce) => AnimatedOpacity(
        opacity: frame == null ? 0 : 1,
        duration: atOnce ? Duration.zero : const Duration(milliseconds: 400),
        child: child,
      ),
      errorBuilder: (_, _, _) => const SizedBox.expand(),
    );
  }
}
