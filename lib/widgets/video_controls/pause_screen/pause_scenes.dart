import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../focus/focusable_wrapper.dart';
import '../../../i18n/strings.g.dart';
import '../../../services/film_scenes/film_scene.dart';
import '../../../services/film_scenes/scene_look.dart';
import '../../../theme/aurora.dart';
import '../../../utils/formatters.dart';
import 'pause_arriving.dart';
import 'pause_layout.dart';
import 'pause_screen_controller.dart';
import 'pause_screen_scope.dart';

const Color _soft = Color(0xB8FFFFFF);
const List<Shadow> _shadow = [Shadow(color: Color(0xCC000000), blurRadius: 10)];

/// A scene somebody chose, and where its picture stands on the screen.
typedef ChosenScene = ({FilmScene scene, SceneFrame frame, Duration time, Rect place});

/// The last scenes of the film as small pictures, the newest at the end next
/// to where the film stands. Choosing one goes back to it.
class PauseScenes extends StatefulWidget {
  const PauseScenes({
    super.key,
    required this.controller,
    required this.at,
    required this.kept,
    required this.cardOf,
    required this.arrival,
    required this.onChoose,
    required this.onLeave,
    this.scrolls = false,
    this.wordsInside = false,
    this.padding = EdgeInsets.zero,
  });

  /// More of them would not be looked at.
  static const int _most = 8;

  final PauseScreenController controller;

  /// Where the film stands.
  final Duration at;

  /// All scenes there are, in order of time.
  final List<FilmScene> kept;
  final Size Function(double aspect) cardOf;
  final Animation<double> arrival;

  /// Null for somebody who may not move the film.
  final ValueChanged<ChosenScene>? onChoose;

  /// Gives a remote or keyboard back to the player's buttons.
  final VoidCallback onLeave;

  /// Shows all of them, some out of sight. Otherwise the ones that fit, with
  /// the small buttons at their left and the time at their right.
  final bool scrolls;

  /// How long ago it was stands on the picture instead of below it.
  final bool wordsInside;
  final EdgeInsets padding;

  /// A shot that lasts leaves a scene no more often than this.
  static const Duration _near = Duration(minutes: 1);

  /// The scene to go back to, once the film was taken back from it.
  static FilmScene? returnOf(Duration? cameFrom, Duration at, List<FilmScene> kept) {
    if (cameFrom == null || cameFrom <= at) return null;
    FilmScene? nearest;
    for (final scene in kept) {
      final away = (scene.time - cameFrom).abs();
      if (away > _near || scene.time <= at) continue;
      if (nearest == null || away < (nearest.time - cameFrom).abs()) nearest = scene;
    }
    return nearest;
  }

  /// What there may be to show, however many fit.
  static Set<FilmScene> candidates(Duration at, List<FilmScene> kept, {Duration? cameFrom}) => {
    for (var count = 1; count <= _most; count++) ...scenesLeadingTo(at, kept, count: count),
    ?returnOf(cameFrom, at, kept),
  };

  /// Whether there is anything to show.
  static bool hasAny(Duration at, List<FilmScene> kept, {Duration? cameFrom}) =>
      scenesLeadingTo(at, kept, count: 1).isNotEmpty || returnOf(cameFrom, at, kept) != null;

  @override
  State<PauseScenes> createState() => _PauseScenesState();
}

class _PauseScenesState extends State<PauseScenes> {
  final Map<int, FocusNode> _nodes = {};
  final ScrollController _scroll = ScrollController();

  /// Counted from the newest scene.
  int _last = 0;
  int _count = 0;

  @override
  void initState() {
    super.initState();
    widget.controller.attachSpot(PauseSpot.scenes, _focus);
  }

  @override
  void dispose() {
    widget.controller.detachSpot(PauseSpot.scenes, _focus);
    _scroll.dispose();
    for (final node in _nodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  FocusNode _node(int index) => _nodes[index] ??= FocusNode(debugLabel: 'PauseScene$index');

  bool _focus() {
    if (_count == 0 || widget.onChoose == null) return false;
    _node(_last.clamp(0, _count - 1)).requestFocus();
    return true;
  }

  void _step(int from, int by) {
    final to = from + by;
    if (to >= 0 && to < _count) return _node(to).requestFocus();
    if (widget.scrolls) return;
    if (by > 0) {
      widget.controller.focusLeftOf(PauseSpot.scenes);
    } else {
      widget.controller.focusRightOf(PauseSpot.scenes);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.scrolls) return _build(PauseScenes._most);
    return LayoutBuilder(
      builder: (context, constraints) {
        final room = constraints.maxWidth - widget.padding.horizontal;
        final fits = ((room + PauseLayout.sceneGap) / (_cardSize().width + PauseLayout.sceneGap)).floor();
        return _build(math.min(fits, PauseScenes._most));
      },
    );
  }

  /// What every picture of the film uses of its frame, and the shape of that.
  SceneFrame get _frame => widget.kept
      .map((scene) => scene.frame)
      .fold(const SceneFrame(left: 1, top: 1, right: 1, bottom: 1), (common, frame) => common.within(frame));

  Size _cardSize() {
    if (widget.kept.isEmpty) return widget.cardOf(16 / 9);
    final frame = _frame;
    final middle = widget.kept[widget.kept.length ~/ 2];
    return widget.cardOf(middle.aspect * (1 - frame.left - frame.right) / (1 - frame.top - frame.bottom));
  }

  Widget _build(int count) {
    final back = PauseScenes.returnOf(widget.controller.cameFrom, widget.at, widget.kept);
    final scenes = scenesLeadingTo(widget.at, widget.kept, count: back == null ? count : count - 1);
    // Newest first, as far as the fan and the keys are concerned.
    final entries = [
      if (back != null) (scene: back, time: widget.controller.cameFrom!, isReturn: true),
      for (final scene in scenes.reversed) (scene: scene, time: scene.time, isReturn: false),
    ];
    _count = count < 1 ? 0 : entries.length;
    if (_count == 0) return const SizedBox.shrink();
    final card = _cardSize();
    final frame = _frame;
    final distance = card.width + PauseLayout.sceneGap;
    final cards = [
      // Older ones first, so that they come out from under the newer ones.
      for (var index = entries.length - 1; index >= 0; index--)
        Padding(
          key: ValueKey(entries[index].time),
          padding: EdgeInsets.only(right: index == 0 ? 0 : PauseLayout.sceneGap),
          child: PauseArriving(
            arrival: widget.arrival,
            from: 0.025 * index,
            builder: (context, progress, child) {
              final folded = (1 - progress) * index * distance * 0.86;
              final rise = (1 - progress) * 22;
              return Opacity(
                opacity: (progress * 2).clamp(0.0, 1.0),
                child: Transform.translate(offset: Offset(folded, rise), child: child),
              );
            },
            child: _SceneCard(
              scene: entries[index].scene,
              frame: frame,
              size: card,
              wordsInside: widget.wordsInside,
              arrival: widget.arrival,
              label: entries[index].isReturn ? t.pauseScreen.whereYouWere : _ago(widget.at - entries[index].time),
              time: entries[index].time,
              marked: entries[index].isReturn,
              focusNode: _node(index),
              onFocused: () => _last = index,
              onChoose: switch (widget.onChoose) {
                null => null,
                final choose => (place) => choose((
                  scene: entries[index].scene,
                  frame: frame,
                  time: entries[index].time,
                  place: place,
                )),
              },
              onOlder: () => _step(index, 1),
              onNewer: () => _step(index, -1),
              onUp: () => widget.controller.focusAbove(PauseSpot.scenes),
              onLeave: widget.onLeave,
            ),
          ),
        ),
    ];
    final line = Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: cards);
    if (!widget.scrolls) {
      return Padding(
        padding: widget.padding,
        child: Align(
          alignment: Alignment.bottomRight,
          // Next to the title its height is its own.
          heightFactor: 1,
          child: line,
        ),
      );
    }
    return SingleChildScrollView(
      controller: _scroll,
      scrollDirection: Axis.horizontal,
      reverse: true,
      clipBehavior: Clip.none,
      padding: widget.padding,
      child: line,
    );
  }

  /// The further back, the rounder: to the second it would only look like a
  /// sum.
  static String _ago(Duration away) {
    final seconds = away.inSeconds;
    final step = seconds < 58
        ? 5
        : seconds < 180
        ? 10
        : seconds < 600
        ? 30
        : 60;
    final rounded = Duration(seconds: (seconds / step).round() * step);
    return t.pauseScreen.ago(time: formatDurationWithSeconds(rounded));
  }
}

class _SceneCard extends StatefulWidget {
  const _SceneCard({
    required this.scene,
    required this.frame,
    required this.size,
    required this.wordsInside,
    required this.arrival,
    required this.label,
    required this.time,
    required this.marked,
    required this.focusNode,
    required this.onFocused,
    required this.onChoose,
    required this.onOlder,
    required this.onNewer,
    required this.onUp,
    required this.onLeave,
  });

  final FilmScene scene;
  final SceneFrame frame;
  final Size size;

  final bool wordsInside;
  final Animation<double> arrival;
  final String label;
  final Duration time;
  final bool marked;
  final FocusNode focusNode;
  final VoidCallback onFocused;
  final ValueChanged<Rect>? onChoose;
  final VoidCallback onOlder;
  final VoidCallback onNewer;
  final VoidCallback onUp;
  final VoidCallback onLeave;

  @override
  State<_SceneCard> createState() => _SceneCardState();
}

class _SceneCardState extends State<_SceneCard> {
  static final Animatable<double> _wordsIn = CurveTween(curve: const Interval(0.3, 0.65, curve: Curves.easeOut));

  final GlobalKey _picture = GlobalKey();
  bool _hovered = false;
  bool _focused = false;

  void _choose() {
    final box = _picture.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    widget.onChoose?.call(box.localToGlobal(Offset.zero) & box.size);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onChoose != null;
    final lit = enabled && (_hovered || _focused);
    final goBack = t.pauseScreen.backTo(time: formatDurationTimestamp(widget.time));
    final picture = AnimatedSlide(
      offset: lit ? const Offset(0, -0.045) : Offset.zero,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      child: AnimatedContainer(
        key: _picture,
        duration: const Duration(milliseconds: 180),
        width: widget.size.width,
        height: widget.size.height,
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: lit
                ? activeBlue
                : widget.marked
                ? activeBlue.withValues(alpha: 0.6)
                : Colors.white.withValues(alpha: 0.16),
            width: lit ? 2 : 1,
          ),
        ),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          color: const Color(0xFF05080F),
          boxShadow: [
            BoxShadow(
              color: lit ? activeBlue.withValues(alpha: 0.38) : const Color(0x73000000),
              blurRadius: lit ? 20 : 12,
              offset: lit ? Offset.zero : const Offset(0, 3),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Stack(
            fit: StackFit.expand,
            children: [
              AnimatedOpacity(
                opacity: lit ? 1 : 0.9,
                duration: const Duration(milliseconds: 180),
                child: PauseScenePicture(scene: widget.scene, frame: widget.frame, size: widget.size),
              ),
              if (widget.wordsInside)
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x00000308), Color(0xA6000308)],
                      stops: [0.42, 1],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    // They come once the cards are apart.
    final words = FadeTransition(
      opacity: widget.arrival.drive(_wordsIn),
      child: AnimatedOpacity(
        opacity: TimelineTimeShown.of(context) && !lit ? 0 : 1,
        duration: const Duration(milliseconds: 120),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 140),
          child: Text(
            lit ? goBack : widget.label,
            key: ValueKey(lit),
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.fade,
            style: TextStyle(
              color: lit || widget.marked || widget.wordsInside ? Colors.white : _soft,
              fontSize: widget.wordsInside ? 11.5 : 12.5,
              height: 1.25,
              fontWeight: lit || widget.marked || widget.wordsInside ? FontWeight.w600 : FontWeight.w400,
              fontFeatures: const [FontFeature.tabularFigures()],
              shadows: _shadow,
            ),
          ),
        ),
      ),
    );
    return FocusableWrapper(
      focusNode: widget.focusNode,
      canRequestFocus: enabled,
      semanticLabel: goBack,
      onSelect: enabled ? _choose : null,
      onNavigateLeft: widget.onOlder,
      onNavigateRight: widget.onNewer,
      onNavigateUp: widget.onUp,
      onNavigateDown: widget.onLeave,
      onFocusChange: (focused) {
        if (focused) widget.onFocused();
        setState(() => _focused = focused);
      },
      delegateFocusBorder: true,
      disableScale: true,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? _choose : null,
          child: SizedBox(
            width: widget.size.width,
            child: widget.wordsInside
                ? Stack(
                    children: [
                      picture,
                      Positioned(left: 8, right: 8, bottom: 5, child: words),
                    ],
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      picture,
                      SizedBox(
                        height: PauseLayout.labelHeight,
                        child: Align(alignment: Alignment.bottomCenter, child: words),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// The part of a scene's picture that holds the film, filling [size].
class PauseScenePicture extends StatelessWidget {
  const PauseScenePicture({
    super.key,
    required this.scene,
    required this.frame,
    required this.size,
    this.quality = FilterQuality.medium,
  });

  final FilmScene scene;
  final SceneFrame frame;
  final Size size;
  final FilterQuality quality;

  @override
  Widget build(BuildContext context) {
    final across = 1 - frame.left - frame.right;
    final down = 1 - frame.top - frame.bottom;
    final aspect = scene.aspect * across / down;
    // So large that what holds the film covers everything.
    final height = math.max(size.height, size.width / aspect);
    final whole = Size(height * aspect / across, height / down);
    return SizedBox.fromSize(
      size: size,
      child: Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          Positioned(
            left: (size.width - height * aspect) / 2 - frame.left * whole.width,
            top: (size.height - height) / 2 - frame.top * whole.height,
            width: whole.width,
            height: whole.height,
            child: Image(
              image: scene.picture,
              fit: BoxFit.fill,
              filterQuality: quality,
              gaplessPlayback: true,
              excludeFromSemantics: true,
              frameBuilder: (context, child, frame, atOnce) => AnimatedOpacity(
                opacity: frame == null ? 0 : 1,
                duration: atOnce ? Duration.zero : const Duration(milliseconds: 160),
                child: child,
              ),
              errorBuilder: (_, _, _) => const SizedBox.expand(),
            ),
          ),
        ],
      ),
    );
  }
}
