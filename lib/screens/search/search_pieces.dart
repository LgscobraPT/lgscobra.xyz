import 'package:flutter/material.dart';

import '../../focus/card_focus_scope.dart';
import '../../focus/focusable_wrapper.dart';
import '../../focus/input_mode_tracker.dart';
import '../../media/media_item.dart';
import '../../media/media_server_client.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/media_image_helper.dart';
import '../../utils/platform_detector.dart';
import '../../widgets/home_stage.dart' show kBackdropFocus;
import '../../widgets/optimized_media_image.dart';

/// Something on the search page that can be chosen: it knows when the mouse
/// or the keyboard is on it.
class SearchTouch extends StatefulWidget {
  const SearchTouch({
    super.key,
    required this.label,
    required this.onTap,
    required this.builder,
    this.onHold,
    this.radius = 12,
    this.room = EdgeInsets.zero,
    this.focusNode,
    this.onLit,
    this.onNavigateLeft,
    this.onNavigateUp,
  });

  final String label;
  final VoidCallback onTap;
  final VoidCallback? onHold;
  final Widget Function(BuildContext context, bool lit) builder;
  final double radius;

  /// Between it and the line the keyboard draws around it. Words that start
  /// with the page need some, or the line runs through their first letter.
  final EdgeInsets room;
  final FocusNode? focusNode;

  /// Called when the mouse or the keyboard comes to it, and when it leaves.
  final ValueChanged<bool>? onLit;
  final VoidCallback? onNavigateLeft;
  final VoidCallback? onNavigateUp;

  @override
  State<SearchTouch> createState() => _SearchTouchState();
}

class _SearchTouchState extends State<SearchTouch> {
  bool _hovered = false;
  bool _focused = false;

  void _turn({bool? hovered, bool? focused}) {
    final before = _hovered || _focused;
    setState(() {
      _hovered = hovered ?? _hovered;
      _focused = focused ?? _focused;
    });
    if (before != (_hovered || _focused)) widget.onLit?.call(!before);
  }

  @override
  Widget build(BuildContext context) => FocusableWrapper(
    focusNode: widget.focusNode,
    semanticLabel: widget.label,
    disableScale: true,
    delegateFocusBorder: true,
    descendantsAreFocusable: false,
    useComfortableZone: !PlatformDetector.isTV(),
    scrollAlignment: 0.5,
    onSelect: widget.onTap,
    enableLongPress: widget.onHold != null,
    onLongPress: widget.onHold,
    onNavigateLeft: widget.onNavigateLeft,
    onNavigateUp: widget.onNavigateUp,
    onFocusChange: (focused) => _turn(focused: focused),
    child: MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => _turn(hovered: true),
      onExit: (_) => _turn(hovered: false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onLongPress: widget.onHold,
        onSecondaryTap: widget.onHold,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            widget.builder(context, _hovered || (_focused && InputModeTracker.isKeyboardMode(context))),
            Positioned(
              left: -widget.room.left,
              top: -widget.room.top,
              right: -widget.room.right,
              bottom: -widget.room.bottom,
              child: IgnorePointer(
                child: CardFocusBorder(borderRadius: widget.radius, child: const SizedBox.expand()),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// The wide picture of a title, whole at the right and gone at the left, where
/// words stand.
class MeltingPicture extends StatelessWidget {
  const MeltingPicture({
    super.key,
    required this.item,
    required this.client,
    required this.width,
    required this.height,
    this.light = 1,
    this.clear = 0.62,
  });

  final MediaItem item;
  final MediaServerClient? client;
  final double width;
  final double height;

  /// How strong the picture is.
  final double light;

  /// How far from the left it is whole again, as a share of its width.
  final double clear;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: TweenAnimationBuilder<double>(
      tween: Tween(end: light),
      duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : tokens(context).slow,
      builder: (context, light, child) => ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (bounds) => LinearGradient(
          colors: [
            Colors.transparent,
            Colors.black.withValues(alpha: light * 0.3),
            Colors.black.withValues(alpha: light),
            Colors.black.withValues(alpha: light),
          ],
          stops: [0, clear * 0.45, clear, 1],
        ).createShader(bounds),
        child: child,
      ),
      child: OptimizedMediaImage(
        client: client,
        imagePath: item.heroArtCandidates(containerAspectRatio: 16 / 9).firstOrNull,
        width: width,
        height: height,
        alignment: kBackdropFocus,
        imageType: ImageType.art,
        placeholder: (_, _) => const SizedBox.expand(),
        errorWidget: (_, _, _) => const SizedBox.expand(),
      ),
    ),
  );
}

/// Names a part of the page.
class SearchHeading extends StatelessWidget {
  const SearchHeading(this.text, {super.key, this.count, this.trailing});

  final String text;
  final int? count;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Flexible(
          child: Text.rich(
            TextSpan(
              text: text,
              children: [
                if (count case final count?)
                  TextSpan(
                    text: '   $count',
                    style: TextStyle(color: tk.textMuted, fontWeight: FontWeight.w500),
                  ),
              ],
            ),
            maxLines: 2,
            style: TextStyle(
              color: tk.text,
              fontSize: 21,
              height: 1.25,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.4,
            ),
          ),
        ),
        if (trailing case final trailing?) ...[const SizedBox(width: 16), trailing],
      ],
    );
  }
}

/// A quiet button of words beside a heading.
class SearchTextButton extends StatelessWidget {
  const SearchTextButton(this.text, {super.key, required this.onTap, this.onNavigateLeft});

  final String text;
  final VoidCallback onTap;
  final VoidCallback? onNavigateLeft;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return SearchTouch(
      label: text,
      onTap: onTap,
      onNavigateLeft: onNavigateLeft,
      radius: 8,
      builder: (context, lit) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Text(
          text,
          style: TextStyle(color: lit ? tk.text : tk.textMuted, fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}
