import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../../services/scrub_preview_source.dart';
import '../../../utils/formatters.dart';

/// From where to where something reaches across the window.
typedef PreviewSpan = ({double left, double right});

/// What hangs above the timeline while somebody looks for a place in a film:
/// the time under the pointer, and the picture of it where there is one.
///
/// Fills the timeline and draws upwards out of it.
class ScrubPreview extends StatelessWidget {
  const ScrubPreview({super.key, required this.x, required this.time, required this.frame});

  /// Where the pointer is on the timeline.
  final double x;
  final Duration time;
  final ScrubFrame? frame;

  static const double _labelHeight = 24;
  static const double _labelRoom = 120;

  /// From the timeline up to the time, and from there up to the picture.
  static const double _gap = 4;

  /// How wide a picture is above a timeline of [width]. As the pictures of a
  /// server are 320 wide, a larger one would only be blurred.
  static double pictureWidth(double width) => math.min(width, (width * 0.16).clamp(176, 320));

  /// Where a picture of [aspectRatio] is over a timeline of [width], counted
  /// from its top left corner.
  static Rect pictureRect(double x, double width, {required double aspectRatio}) {
    final picture = pictureWidth(width);
    final bottom = -(_gap + _labelHeight + _gap * 2);
    final height = picture / aspectRatio;
    return Rect.fromLTWH(span(x, width, picture: true).left, bottom - height, picture, height);
  }

  /// Half of the room the time takes.
  static double _labelReach(double width) => math.min(width / 2, 34);

  /// What it takes of a timeline of [width] with the pointer at [x].
  static PreviewSpan span(double x, double width, {required bool picture}) {
    final reach = picture ? pictureWidth(width) / 2 : _labelReach(width);
    final middle = x.clamp(reach, width - reach);
    return (left: middle - reach, right: middle + reach);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;
        final picture = pictureWidth(width);
        // So that the time stays on the timeline at both ends.
        final label = _labelReach(width);
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: span(x, width, picture: true).left,
              width: picture,
              bottom: height + _gap + _labelHeight + _gap * 2,
              height: picture * 0.75,
              child: ScrubPicture(frame: frame),
            ),
            Positioned(
              left: x.clamp(label, width - label) - _labelRoom / 2,
              width: _labelRoom,
              bottom: height + _gap,
              height: _labelHeight,
              child: Center(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.72),
                    borderRadius: const BorderRadius.all(Radius.circular(8)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 9),
                    child: Center(
                      widthFactor: 1,
                      child: Text(
                        formatDurationTimestamp(time),
                        maxLines: 1,
                        softWrap: false,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          height: 1,
                          fontWeight: FontWeight.w600,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Fades [child] out while the preview of the timeline is in front of it.
class MakesWayForPreview extends StatefulWidget {
  const MakesWayForPreview({super.key, required this.preview, required this.child});

  final ValueListenable<PreviewSpan?> preview;
  final Widget child;

  @override
  State<MakesWayForPreview> createState() => _MakesWayForPreviewState();
}

class _MakesWayForPreviewState extends State<MakesWayForPreview> {
  /// Closer than this it looks crowded.
  static const double _distance = 12;

  bool _covered = false;

  @override
  void initState() {
    super.initState();
    widget.preview.addListener(_look);
    // It came while the preview was there: a pause with the mouse on the bar.
    if (widget.preview.value != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _look();
      });
    }
  }

  @override
  void didUpdateWidget(MakesWayForPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.preview == widget.preview) return;
    oldWidget.preview.removeListener(_look);
    widget.preview.addListener(_look);
  }

  @override
  void dispose() {
    widget.preview.removeListener(_look);
    super.dispose();
  }

  void _look() {
    final span = widget.preview.value;
    final box = context.findRenderObject();
    var covered = false;
    if (span != null && box is RenderBox && box.hasSize) {
      final left = box.localToGlobal(Offset.zero).dx;
      covered = span.left < left + box.size.width + _distance && span.right > left - _distance;
    }
    if (covered != _covered) setState(() => _covered = covered);
  }

  @override
  Widget build(BuildContext context) =>
      AnimatedOpacity(opacity: _covered ? 0 : 1, duration: const Duration(milliseconds: 120), child: widget.child);
}

/// The picture of [frame], at the bottom of the room it is given.
///
/// Shows nothing until the picture is there, and never an old picture for
/// long: one that belongs to another place in the film is worse than none.
class ScrubPicture extends StatefulWidget {
  const ScrubPicture({super.key, required this.frame});

  final ScrubFrame? frame;

  @override
  State<ScrubPicture> createState() => _ScrubPictureState();
}

class _ScrubPictureState extends State<ScrubPicture> {
  /// Reading the next pictures from this device takes less than this, and the
  /// last one may stay meanwhile. Otherwise it would blink.
  static const Duration _patience = Duration(milliseconds: 180);
  static const Duration _fade = Duration(milliseconds: 130);

  ImageInfo? _image;
  ImageProvider? _imageOf;
  Rect _part = Rect.zero;
  double _aspect = 16 / 9;
  bool _visible = false;

  ImageStream? _coming;
  ImageProvider? _comingFrom;
  late final ImageStreamListener _listener = ImageStreamListener(_arrived, onError: (_, _) => _giveUp());
  Timer? _timer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_comingFrom == null && _image == null) _follow();
  }

  @override
  void didUpdateWidget(ScrubPicture oldWidget) {
    super.didUpdateWidget(oldWidget);
    _follow();
  }

  void _follow() {
    final frame = widget.frame;
    if (frame == null) {
      _stopWaiting();
      _comingFrom = null;
      _visible = false;
      return;
    }
    final from = frame.image;
    if (_image != null && from == _imageOf) {
      _stopWaiting();
      _comingFrom = null;
      _show(frame);
      return;
    }
    // On its way, or could not be had.
    if (from == _comingFrom) return;
    _stopWaiting();
    _comingFrom = from;
    if (_visible) _timer = Timer(_patience, _giveUp);
    _coming = from.resolve(createLocalImageConfiguration(context))..addListener(_listener);
  }

  void _show(ScrubFrame frame) {
    _part = frame.part;
    _aspect = frame.aspectRatio;
    _visible = true;
  }

  void _arrived(ImageInfo image, bool synchronously) {
    final frame = widget.frame;
    if (frame == null) return image.dispose();
    _image?.dispose();
    _image = image;
    _imageOf = _comingFrom;
    _comingFrom = null;
    _stopWaiting();
    _show(frame);
    if (!synchronously) setState(() {});
  }

  void _giveUp() {
    if (mounted && _visible) setState(() => _visible = false);
  }

  void _stopWaiting() {
    _timer?.cancel();
    _coming?.removeListener(_listener);
    _coming = null;
  }

  @override
  void dispose() {
    _stopWaiting();
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;
    if (image == null) return const SizedBox.shrink();
    const corners = BorderRadius.all(Radius.circular(10));
    return AnimatedOpacity(
      opacity: _visible ? 1 : 0,
      duration: _fade,
      curve: Curves.easeOut,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: AspectRatio(
          aspectRatio: _aspect,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.black,
              borderRadius: corners,
              boxShadow: [
                BoxShadow(color: Colors.black.withValues(alpha: 0.55), blurRadius: 18, offset: const Offset(0, 4)),
              ],
            ),
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: corners,
                border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
              ),
              child: ClipRRect(
                borderRadius: corners,
                child: CustomPaint(size: Size.infinite, painter: _PartPainter(image.image, _part)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Draws one part of a picture over all the room there is.
class _PartPainter extends CustomPainter {
  _PartPainter(this.image, this.part);

  final ui.Image image;
  final Rect part;

  @override
  void paint(Canvas canvas, Size size) {
    final source = Rect.fromLTRB(
      part.left * image.width,
      part.top * image.height,
      part.right * image.width,
      part.bottom * image.height,
    );
    // Its neighbours on the sheet would shine through at the edges.
    final inside = part.width < 1 || part.height < 1 ? source.deflate(0.5) : source;
    canvas.drawImageRect(image, inside, Offset.zero & size, Paint()..filterQuality = FilterQuality.medium);
  }

  @override
  bool shouldRepaint(_PartPainter old) => old.image != image || old.part != part;
}
