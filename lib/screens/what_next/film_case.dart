import 'package:flutter/material.dart';

import '../../focus/focusable_wrapper.dart';
import '../../media/media_item.dart';
import '../../media/media_server_client.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../widgets/optimized_media_image.dart';

/// A poster in its case on the cinema's wall, with a word on why it hangs
/// there. The chosen one is lit; its word stands above its name instead.
class FilmCase extends StatefulWidget {
  const FilmCase({
    super.key,
    required this.film,
    required this.client,
    required this.reason,
    required this.width,
    required this.chosen,
    required this.onFocused,
    required this.onPressed,
    this.focusNode,
  });

  final MediaItem film;
  final MediaServerClient? client;
  final String reason;

  /// Of the case while it is chosen.
  final double width;
  final bool chosen;
  final VoidCallback onFocused;
  final VoidCallback onPressed;
  final FocusNode? focusNode;

  static const _rest = 0.87;
  static const _aspect = 1.5;
  static const _wordGap = 9.0;
  static const _wordStyle = TextStyle(fontSize: 12, height: 1.35, fontWeight: FontWeight.w600);

  static double widthOf(double width, {required bool chosen}) => chosen ? width : width * _rest;

  static double heightOf(BuildContext context, double width) =>
      width * _aspect +
      _wordGap +
      MediaQuery.textScalerOf(context).scale(_wordStyle.fontSize! * _wordStyle.height!) * 2;

  @override
  State<FilmCase> createState() => _FilmCaseState();
}

class _FilmCaseState extends State<FilmCase> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final chosen = widget.chosen;
    final width = FilmCase.widthOf(widget.width, chosen: chosen);
    final lit = chosen || _hovered;
    return AnimatedContainer(
      duration: tk.expressive,
      curve: Easing.emphasizedDecelerate,
      width: width,
      height: FilmCase.heightOf(context, widget.width),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FocusableWrapper(
            focusNode: widget.focusNode,
            semanticLabel: '${widget.film.displayTitle}, ${widget.reason}',
            borderRadius: tk.radiusMd,
            disableScale: true,
            onSelect: widget.onPressed,
            onFocusChange: (focused) {
              if (focused) widget.onFocused();
            },
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              onEnter: (_) => setState(() => _hovered = true),
              onExit: (_) => setState(() => _hovered = false),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onPressed,
                child: AspectRatio(
                  aspectRatio: 1 / FilmCase._aspect,
                  child: AnimatedContainer(
                    duration: tk.expressive,
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      gradient: chosen ? tk.auroraLine : null,
                      color: chosen ? null : tk.text.withValues(alpha: _hovered ? 0.6 : 0.14),
                      borderRadius: BorderRadius.circular(tk.radiusMd),
                      boxShadow: chosen
                          ? [BoxShadow(color: tk.auroraLight.withValues(alpha: tk.auroraLight.a * 0.8), blurRadius: 34)]
                          : null,
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(tk.radiusMd - 2),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          OptimizedMediaImage.poster(
                            client: widget.client,
                            imagePath: widget.film.thumbPath,
                            width: widget.width,
                            height: widget.width * FilmCase._aspect,
                          ),
                          AnimatedOpacity(
                            opacity: lit ? 0 : 0.5,
                            duration: tk.normal,
                            child: ColoredBox(color: tk.bg),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: FilmCase._wordGap),
          SizedBox(
            height: FilmCase.heightOf(context, 0) - FilmCase._wordGap,
            child: AnimatedOpacity(
              opacity: chosen ? 0 : 1,
              duration: tk.normal,
              // Said by the case itself.
              child: ExcludeSemantics(
                child: Text(
                  widget.reason,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: FilmCase._wordStyle.copyWith(color: tk.text.withValues(alpha: _hovered ? 1 : 0.66)),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
