import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../focus/focusable_button.dart';
import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../../media/media_server_client.dart';
import '../../../people/scene_film.dart';
import '../../../theme/mono_tokens.dart';
import '../../../utils/media_image_helper.dart';
import '../../../widgets/app_icon.dart';
import '../../../widgets/home_stage.dart';
import '../../../widgets/optimized_media_image.dart';
import '../person_status.dart';
import '../person_tiles.dart';
import 'reveal.dart';
import 'scene_view.dart';

/// The top of a page with a scene: it runs from edge to edge, and whose page it
/// is stands on it.
class PersonStage extends StatelessWidget {
  const PersonStage({
    super.key,
    required this.film,
    required this.title,
    required this.client,
    required this.isCompact,
    required this.edge,
    required this.back,
    required this.who,
    required this.shown,
    this.whoWidth,
    this.onOpen,
  });

  /// Null where the scene would give something away: a picture of [title]
  /// stands in for it, as it does when the scene cannot be had.
  final SceneFilm? film;
  final MediaItem? title;
  final MediaServerClient? client;
  final bool isCompact;
  final double edge;
  final Widget back;
  final Widget who;
  final Animation<double> shown;

  /// Null for all of it.
  final double? whoWidth;

  /// Goes to what the scene is from.
  final VoidCallback? onOpen;

  /// How much slower the scene goes away than the page.
  static const _drag = 0.38;

  static double _heightOf(Size window, {required bool isCompact}) => isCompact
      ? math.min(window.width * 1.05, window.height * 0.56).clamp(260.0, 620.0)
      : (window.height * 0.84).clamp(math.min(500.0, math.max(400.0, window.height - 10)), 1300.0);

  @override
  Widget build(BuildContext context) {
    final window = MediaQuery.sizeOf(context);
    final top = MediaQuery.paddingOf(context).top;
    final height = _heightOf(window, isCompact: isCompact);
    final scene = ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Short of the shades, which would let it through where the last
          // line falls between two pixels.
          Positioned.fill(
            bottom: 1,
            child: _Dragging(by: _drag, child: _buildPicture(context, Size(window.width, height))),
          ),
          // These go with the page, or it would end in a line.
          ..._shades(context),
        ],
      ),
    );
    final from = title == null ? null : _buildFrom(context);
    if (isCompact) {
      return Stack(
        children: [
          Positioned(left: 0, right: 0, top: 0, height: height, child: scene),
          // On the lower part of the scene, and on into the page.
          Padding(
            padding: EdgeInsets.fromLTRB(edge, height - 128, edge, 0),
            child: SizedBox(width: double.infinity, child: who),
          ),
          back,
          if (from != null)
            Positioned(
              right: edge,
              left: edge + 60,
              top: top + 22,
              child: Align(alignment: Alignment.topRight, child: from),
            ),
        ],
      );
    }
    return SizedBox(
      height: height,
      child: Stack(
        children: [
          Positioned.fill(child: scene),
          Positioned(
            left: edge,
            width: whoWidth,
            top: top + 76,
            bottom: math.min(44, height * 0.05),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.bottomLeft,
              child: SizedBox(width: whoWidth, child: who),
            ),
          ),
          if (from != null)
            Positioned(
              right: edge,
              bottom: math.min(44, height * 0.05),
              width: math.max(120, window.width - 2 * edge - (whoWidth ?? 0) - 40),
              child: Align(alignment: Alignment.bottomRight, child: from),
            ),
          back,
        ],
      ),
    );
  }

  Widget _buildPicture(BuildContext context, Size size) {
    final film = this.film;
    if (film == null) return _buildStandIn(size);
    return AnimatedSwitcher(
      duration: canMove(context) ? const Duration(milliseconds: 700) : Duration.zero,
      layoutBuilder: (current, previous) => Stack(fit: StackFit.expand, children: [...previous, ?current]),
      child: Stack(
        key: ValueKey(film),
        fit: StackFit.expand,
        children: [
          ListenableBuilder(
            listenable: film,
            builder: (context, _) => film.hasFailed ? _buildStandIn(size) : const SizedBox.expand(),
          ),
          SceneView(film: film),
        ],
      ),
    );
  }

  Widget _buildStandIn(Size size) {
    final still = title == null ? null : stillFor(title!);
    if (still == null) return const SizedBox.expand();
    return OptimizedMediaImage(
      client: client,
      imagePath: still,
      width: size.width,
      height: size.height,
      alignment: kBackdropFocus,
      imageType: ImageType.art,
    );
  }

  List<Widget> _shades(BuildContext context) {
    final bg = tokens(context).bg;
    Widget shade(AlignmentGeometry begin, AlignmentGeometry end, List<double> alphas, List<double> stops) =>
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: begin,
              end: end,
              colors: [for (final alpha in alphas) bg.withValues(alpha: alpha)],
              stops: stops,
            ),
          ),
        );
    return [
      if (!isCompact)
        shade(Alignment.centerLeft, Alignment.centerRight, const [0.78, 0.56, 0.18, 0], const [0, 0.24, 0.46, 0.64]),
      // Into the page.
      shade(
        Alignment.bottomCenter,
        Alignment.topCenter,
        isCompact ? const [1, 0.8, 0.34, 0] : const [1, 0.72, 0.24, 0],
        isCompact ? const [0, 0.2, 0.42, 0.66] : const [0, 0.12, 0.3, 0.5],
      ),
      // Behind the buttons of the window.
      Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: double.infinity,
          height: 120,
          child: shade(Alignment.topCenter, Alignment.bottomCenter, const [0.6, 0.22, 0], const [0, 0.5, 1]),
        ),
      ),
    ];
  }

  Widget _buildFrom(BuildContext context) {
    final name = titleInShort(title!);
    return Rise(
      shown: shown,
      from: 0.5,
      child: FocusableButton(
        useBackgroundFocus: true,
        onPressed: onOpen,
        child: Semantics(
          label: t.people.banner.from(title: name),
          excludeSemantics: true,
          child: Tooltip(
            message: t.people.banner.from(title: name),
            child: _Credit(name: name, onPressed: onOpen, isSmall: isCompact),
          ),
        ),
      ),
    );
  }
}

/// What the scene is from. Dark whatever is behind it.
class _Credit extends StatefulWidget {
  const _Credit({required this.name, required this.onPressed, required this.isSmall});

  final String name;
  final VoidCallback? onPressed;
  final bool isSmall;

  @override
  State<_Credit> createState() => _CreditState();
}

class _CreditState extends State<_Credit> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return MouseRegion(
      cursor: widget.onPressed == null ? MouseCursor.defer : SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onPressed,
        child: AnimatedContainer(
          duration: tk.fast,
          height: widget.isSmall ? 36 : 40,
          padding: EdgeInsets.fromLTRB(12, 0, widget.isSmall ? 14 : 16, 0),
          decoration: BoxDecoration(
            color: tk.bg.withValues(alpha: _hovered ? 0.8 : 0.55),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: tk.text.withValues(alpha: _hovered ? 0.45 : 0.16)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppIcon(Symbols.movie_rounded, fill: 1, size: 17, color: tk.text.withValues(alpha: 0.85)),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  widget.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: tk.text, fontSize: 14, height: 1.2, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lets its child stay behind as the page scrolls.
class _Dragging extends StatelessWidget {
  const _Dragging({required this.by, required this.child});

  final double by;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final position = Scrollable.maybeOf(context)?.position;
    if (position == null || !canMove(context)) return child;
    return AnimatedBuilder(
      animation: position,
      builder: (context, child) => Transform.translate(
        offset: Offset(0, position.hasPixels ? math.max(0, position.pixels) * by : 0),
        child: child,
      ),
      child: child,
    );
  }
}
