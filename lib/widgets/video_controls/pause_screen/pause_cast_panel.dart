import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../focus/focus_theme.dart';
import '../../../focus/focusable_wrapper.dart';
import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../../media/media_role.dart';
import '../../../media/media_server_client.dart';
import '../../../theme/aurora.dart';
import '../../../utils/initials_palette.dart';
import '../../../utils/media_image_helper.dart';
import '../../app_icon.dart';
import '../../optimized_media_image.dart';
import 'pause_person_view.dart';
import 'pause_screen_controller.dart';

const Color _soft = Color(0x9EFFFFFF);

/// Who is in the film, and what else of theirs is on the server.
class PauseCastPanel extends StatefulWidget {
  const PauseCastPanel({
    super.key,
    required this.controller,
    required this.item,
    required this.client,
    required this.arrival,
    required this.touch,
    required this.onLeave,
  });

  final PauseScreenController controller;

  /// The film or episode that is paused.
  final MediaItem item;
  final MediaServerClient? client;

  /// 0 to 1 while the pause screen comes in; the faces follow one by one.
  final Animation<double> arrival;
  final bool touch;

  /// Gives a remote or keyboard back to the player's buttons.
  final VoidCallback onLeave;

  @override
  State<PauseCastPanel> createState() => _PauseCastPanelState();
}

class _PauseCastPanelState extends State<PauseCastPanel> {
  final ScrollController _scroll = ScrollController();
  final FocusScopeNode _scope = FocusScopeNode(debugLabel: 'PauseScreen');
  final FocusNode _back = FocusNode(debugLabel: 'PauseScreenBack');
  final Map<int, FocusNode> _faces = {};
  int _lastFace = 0;
  bool _shown = false;
  MediaRole? _person;

  @override
  void initState() {
    super.initState();
    widget.controller
      ..attachPanel(_focus)
      ..addListener(_follow);
    _follow();
  }

  @override
  void dispose() {
    widget.controller
      ..removeListener(_follow)
      ..detachPanel(_focus);
    _scroll.dispose();
    _back.dispose();
    _scope.dispose();
    for (final node in _faces.values) {
      node.dispose();
    }
    super.dispose();
  }

  FocusNode _face(int index) => _faces[index] ??= FocusNode(debugLabel: 'PauseScreenFace$index');

  void _focus() {
    if (widget.controller.person != null) {
      _back.requestFocus();
      return;
    }
    final cast = widget.controller.cast;
    _face(math.min(_lastFace, cast.length - 1)).requestFocus();
  }

  void _open(int index) {
    _lastFace = index;
    widget.controller.showPerson(widget.controller.cast[index]);
  }

  /// Leads a remote or keyboard on when what it stood on makes way.
  void _follow() {
    final shown = widget.controller.castShown;
    final person = widget.controller.person;
    final asked = widget.controller.takePanelFocus();
    if (shown == _shown && person == _person && !asked) return;
    _shown = shown;
    _person = person;
    if (!asked && !_scope.hasFocus) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.controller.castShown) {
        _focus();
      } else if (!widget.controller.focusSpot(PauseSpot.cast)) {
        widget.onLeave();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final person = widget.controller.person;
    return FocusScope(
      node: _scope,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 320),
        reverseDuration: const Duration(milliseconds: 180),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeIn,
        transitionBuilder: (child, animation) {
          // The cast leaves to the left, and somebody of it comes from the right.
          final from = child.key == const ValueKey<String?>(null) ? -0.06 : 0.06;
          return FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween(begin: Offset(from, 0), end: Offset.zero).animate(animation),
              child: child,
            ),
          );
        },
        child: person == null
            ? KeyedSubtree(key: const ValueKey<String?>(null), child: _buildCast())
            : PausePersonView(
                key: ValueKey<String?>(person.id),
                person: person,
                current: widget.item,
                client: widget.client,
                touch: widget.touch,
                backNode: _back,
                onBack: widget.controller.goBack,
              ),
      ),
    );
  }

  Widget _buildCast() {
    final cast = widget.controller.cast;
    final directors = widget.controller.directors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Arriving(
          arrival: widget.arrival,
          order: 0,
          child: Padding(
            padding: const EdgeInsets.only(left: PauseRow.inset),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        t.pauseScreen.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: widget.touch ? 17 : 21,
                          height: 1.2,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (directors.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          '${directors.length == 1 ? t.discover.director : t.discover.directors}: '
                          '${directors.take(2).join(', ')}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: _soft, fontSize: widget.touch ? 12 : 13),
                        ),
                      ],
                    ],
                  ),
                ),
                PauseRoundButton(icon: Symbols.close_rounded, meaning: t.common.close, onTap: widget.controller.goBack),
              ],
            ),
          ),
        ),
        SizedBox(height: widget.touch ? 4 : 10),
        Expanded(
          child: PauseFadingEdges(
            child: ListView.builder(
              controller: _scroll,
              padding: const EdgeInsets.symmetric(vertical: PauseFadingEdges.reach),
              itemCount: cast.length,
              itemBuilder: (context, index) {
                final role = cast[index];
                return _Arriving(
                  arrival: widget.arrival,
                  order: index + 1,
                  child: PauseRow(
                    focusNode: _face(index),
                    meaning: [role.tag, ?role.role].join(', '),
                    onTap: role.id == null ? null : () => _open(index),
                    onLeave: widget.onLeave,
                    builder: (context, lit) =>
                        _CastLine(role: role, client: widget.client, size: widget.touch ? 42 : 52, lit: lit),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _CastLine extends StatelessWidget {
  const _CastLine({required this.role, required this.client, required this.size, required this.lit});

  final MediaRole role;
  final MediaServerClient? client;
  final double size;
  final bool lit;

  @override
  Widget build(BuildContext context) {
    final part = role.role;
    return Row(
      children: [
        AnimatedScale(
          scale: lit ? 1.06 : 1,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          child: PauseFace(name: role.tag, imagePath: role.thumbPath, client: client, size: size),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                role.tag,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 15, height: 1.25, fontWeight: FontWeight.w600),
              ),
              if (part != null && part.isNotEmpty)
                Text(
                  part,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: _soft, fontSize: 13, height: 1.35),
                ),
            ],
          ),
        ),
        if (role.id != null)
          AnimatedOpacity(
            opacity: lit ? 1 : 0,
            duration: const Duration(milliseconds: 180),
            child: const AppIcon(Symbols.chevron_right_rounded, color: _soft, size: 22),
          ),
      ],
    );
  }
}

/// A person's picture, or their initial where the server has none.
class PauseFace extends StatelessWidget {
  const PauseFace({super.key, required this.name, required this.imagePath, required this.client, required this.size});

  final String name;
  final String? imagePath;
  final MediaServerClient? client;
  final double size;

  /// Fetches the picture, so that it is there by the time the face is.
  static Future<void> precache(
    BuildContext context,
    MediaRole person, {
    required MediaServerClient? client,
    required double size,
  }) => OptimizedMediaImage.precache(
    context,
    client: client,
    imagePath: person.thumbPath,
    width: size,
    height: size,
    imageType: ImageType.avatar,
  );

  @override
  Widget build(BuildContext context) {
    Widget initial() => ColoredBox(
      color: colorForName(name, Theme.of(context)),
      child: Center(
        child: Text(
          initialOf(name),
          style: TextStyle(color: Colors.white, fontSize: size * 0.4, fontWeight: FontWeight.w600),
        ),
      ),
    );
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: ClipOval(
        child: SizedBox.square(
          dimension: size,
          child: OptimizedMediaImage(
            client: client,
            imagePath: imagePath,
            width: size,
            height: size,
            // Portraits are upright: the middle would cut off the hair.
            alignment: const Alignment(0, -0.7),
            imageType: ImageType.avatar,
            placeholder: (_, _) => initial(),
            errorWidget: (_, _, _) => initial(),
          ),
        ),
      ),
    );
  }
}

/// One line of the pause screen: a pill that lights up under the mouse, a
/// finger or a remote.
class PauseRow extends StatefulWidget {
  const PauseRow({
    super.key,
    required this.builder,
    required this.meaning,
    required this.onTap,
    this.onLeave,
    this.focusNode,
    this.checked,
    this.tooltip,
  });

  /// How far the content stands in from the pill's edge.
  static const double inset = 10;

  final Widget Function(BuildContext context, bool lit) builder;
  final String meaning;
  final VoidCallback? onTap;

  /// Left, where the picture and the player's buttons are.
  final VoidCallback? onLeave;
  final FocusNode? focusNode;
  final bool? checked;
  final String? tooltip;

  @override
  State<PauseRow> createState() => _PauseRowState();
}

class _PauseRowState extends State<PauseRow> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    final lit = enabled && (_hovered || _focused);
    Widget row = AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      padding: const EdgeInsets.symmetric(horizontal: PauseRow.inset, vertical: 7),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        color: Colors.white.withValues(alpha: lit ? 0.07 : 0),
        border: Border.all(color: activeBlue.withValues(alpha: lit ? 0.42 : 0)),
      ),
      child: widget.builder(context, lit),
    );
    if (widget.tooltip case final tooltip?) {
      row = Tooltip(message: tooltip, waitDuration: const Duration(milliseconds: 600), child: row);
    }
    return FocusableWrapper(
      focusNode: widget.focusNode,
      canRequestFocus: enabled,
      semanticLabel: widget.meaning,
      checked: widget.checked,
      onSelect: widget.onTap,
      onNavigateLeft: widget.onLeave,
      onFocusChange: (focused) => setState(() => _focused = focused),
      delegateFocusBorder: true,
      disableScale: true,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: widget.onTap, child: row),
      ),
    );
  }
}

/// A round button of the pause screen.
class PauseRoundButton extends StatelessWidget {
  const PauseRoundButton({
    super.key,
    required this.icon,
    required this.meaning,
    required this.onTap,
    this.focusNode,
    this.onLeft,
    this.onRight,
    this.onUp,
    this.onDown,
  });

  final IconData icon;
  final String meaning;
  final VoidCallback onTap;
  final FocusNode? focusNode;
  final VoidCallback? onLeft;
  final VoidCallback? onRight;
  final VoidCallback? onUp;
  final VoidCallback? onDown;

  @override
  Widget build(BuildContext context) {
    return FocusableWrapper(
      focusNode: focusNode,
      semanticLabel: meaning,
      onSelect: onTap,
      onNavigateLeft: onLeft,
      onNavigateRight: onRight,
      onNavigateUp: onUp,
      onNavigateDown: onDown,
      borderRadius: 20,
      useBackgroundFocus: true,
      focusColor: FocusTheme.onMediaFocusFill,
      descendantsAreFocusable: false,
      child: IconButton(
        onPressed: onTap,
        tooltip: meaning,
        iconSize: 22,
        constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
        icon: AppIcon(icon, color: Colors.white.withValues(alpha: 0.85), size: 22),
      ),
    );
  }
}

/// Lets a list fade out at its ends instead of being cut off.
class PauseFadingEdges extends StatelessWidget {
  const PauseFadingEdges({super.key, required this.child});

  static const double reach = 14;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (bounds) {
        final share = bounds.height <= 0 ? 0.0 : (reach / bounds.height).clamp(0.0, 0.5);
        return LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: const [Color(0x00FFFFFF), Colors.white, Colors.white, Color(0x00FFFFFF)],
          stops: [0, share, 1 - share, 1],
        ).createShader(bounds);
      },
      child: child,
    );
  }
}

/// Comes in a little after the one before it.
class _Arriving extends StatelessWidget {
  const _Arriving({required this.arrival, required this.order, required this.child});

  final Animation<double> arrival;
  final int order;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final start = math.min(order, 9) * 0.055 + 0.1;
    final own = CurvedAnimation(
      parent: arrival,
      curve: Interval(start, start + 0.4, curve: Curves.easeOutCubic),
    );
    return FadeTransition(
      opacity: own,
      child: SlideTransition(
        position: own.drive(Tween(begin: const Offset(0.07, 0), end: Offset.zero)),
        child: child,
      ),
    );
  }
}
