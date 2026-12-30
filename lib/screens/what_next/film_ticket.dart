import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../focus/focusable_button.dart';
import '../../i18n/strings.g.dart';
import '../../media/media_item.dart';
import '../../media/media_server_client.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/app_logger.dart';
import '../../utils/media_image_helper.dart';
import '../../utils/snackbar_helper.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/home_stage.dart' show kBackdropFocus;
import '../../widgets/optimized_media_image.dart';

/// The film that just ended, as the ticket to it. Its stub asks whether it
/// was a good one.
class FilmTicket extends StatefulWidget {
  const FilmTicket({
    super.key,
    required this.film,
    required this.client,
    required this.pictureKey,
    required this.printed,
    required this.hasPicture,
    this.height = 68,
  });

  final MediaItem film;
  final MediaServerClient? client;

  /// Marks the place of the picture, which flies in from the screen.
  final GlobalKey pictureKey;

  /// How far the ticket around the picture has come out.
  final Animation<double> printed;

  /// Whether the picture has landed.
  final bool hasPicture;
  final double height;

  static const _margin = 6.0;

  static Size pictureSizeFor(double height) => Size((height - 2 * _margin) * 16 / 9, height - 2 * _margin);

  static const pictureRadius = 8.0;

  @override
  State<FilmTicket> createState() => _FilmTicketState();
}

class _FilmTicketState extends State<FilmTicket> {
  late bool _loved = widget.film.isFavorite ?? false;
  bool _saving = false;

  Future<void> _toggleLoved() async {
    final client = widget.client;
    if (_saving || client == null) return;
    final loved = !_loved;
    _saving = true;
    setState(() => _loved = loved);
    try {
      await client.setFavorite(widget.film, loved);
    } catch (error) {
      appLogger.w('What next: the heart was not saved', error: error);
      if (!mounted) return;
      setState(() => _loved = !loved);
      showErrorSnackBar(context, t.errors.failedToRate);
    } finally {
      _saving = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final picture = FilmTicket.pictureSizeFor(widget.height);
    final stub = widget.height * 0.94;
    final words = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          t.whatNext.watched,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: tk.textMuted, fontSize: 12, height: 1.3, fontWeight: FontWeight.w600),
        ),
        Text(
          widget.film.displayTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: tk.text, fontSize: 15.5, height: 1.3, fontWeight: FontWeight.w700),
        ),
      ],
    );
    return SizedBox(
      height: widget.height,
      child: Stack(
        children: [
          Positioned.fill(
            child: FadeTransition(
              opacity: widget.printed,
              child: CustomPaint(
                painter: _TicketPaper(
                  paper: Color.alphaBlend(tk.surface.withValues(alpha: 0.92), tk.bg),
                  rim: tk.text.withValues(alpha: 0.14),
                  stub: stub,
                ),
              ),
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(FilmTicket._margin),
                child: SizedBox.fromSize(
                  key: widget.pictureKey,
                  size: picture,
                  // Loads out of sight, or the ticket would be empty for a
                  // moment after the landing.
                  child: Visibility.maintain(
                    visible: widget.hasPicture,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(FilmTicket.pictureRadius),
                      child: OptimizedMediaImage(
                        client: widget.client,
                        imagePath: widget.film.heroArtCandidates(containerAspectRatio: 16 / 9).firstOrNull,
                        width: picture.width,
                        height: picture.height,
                        imageType: ImageType.art,
                        alignment: kBackdropFocus,
                        fadeInDuration: Duration.zero,
                      ),
                    ),
                  ),
                ),
              ),
              Flexible(
                child: FadeTransition(
                  opacity: widget.printed,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Padding(padding: const EdgeInsets.only(left: 8, right: 18), child: words),
                      ),
                      SizedBox(
                        width: stub,
                        child: Center(
                          child: _Heart(
                            loved: _loved,
                            size: widget.height * 0.66,
                            onPressed: () => unawaited(_toggleLoved()),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Heart extends StatelessWidget {
  const _Heart({required this.loved, required this.size, required this.onPressed});

  final bool loved;
  final double size;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return Semantics(
      button: true,
      toggled: loved,
      label: t.whatNext.loved,
      child: FocusableButton(
        useBackgroundFocus: true,
        onPressed: onPressed,
        child: Tooltip(
          message: t.whatNext.loved,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onPressed,
              child: SizedBox.square(
                dimension: size,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 420),
                  reverseDuration: const Duration(milliseconds: 90),
                  switchInCurve: Curves.elasticOut,
                  transitionBuilder: (child, animation) => ScaleTransition(scale: animation, child: child),
                  child: ShaderMask(
                    key: ValueKey(loved),
                    blendMode: BlendMode.srcIn,
                    shaderCallback: (bounds) =>
                        (loved
                                ? tk.auroraLine
                                : LinearGradient(
                                    colors: [tk.text.withValues(alpha: 0.7), tk.text.withValues(alpha: 0.7)],
                                  ))
                            .createShader(bounds),
                    child: AppIcon(Symbols.favorite_rounded, fill: loved ? 1 : 0, size: size * 0.6),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Paper with a bite out of both edges where the stub tears off.
class _TicketPaper extends CustomPainter {
  const _TicketPaper({required this.paper, required this.rim, required this.stub});

  final Color paper;
  final Color rim;

  /// Width of the part behind the perforation.
  final double stub;

  static const _bite = 7.0;
  static const _dash = 4.0;

  @override
  void paint(Canvas canvas, Size size) {
    final tear = size.width - stub;
    final sheet = Path.combine(
      PathOperation.difference,
      Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(14))),
      Path()
        ..addOval(Rect.fromCircle(center: Offset(tear, 0), radius: _bite))
        ..addOval(Rect.fromCircle(center: Offset(tear, size.height), radius: _bite)),
    );
    canvas.drawPath(sheet, Paint()..color = paper);
    final line = Paint()
      ..color = rim
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawPath(sheet, line);
    for (var y = _bite + _dash; y < size.height - _bite - _dash / 2; y += _dash * 2) {
      canvas.drawLine(Offset(tear, y), Offset(tear, y + _dash), line);
    }
  }

  @override
  bool shouldRepaint(_TicketPaper oldDelegate) =>
      oldDelegate.paper != paper || oldDelegate.rim != rim || oldDelegate.stub != stub;
}
