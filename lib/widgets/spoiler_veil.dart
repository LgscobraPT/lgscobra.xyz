import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../i18n/strings.g.dart';
import '../media/media_item.dart';
import '../media/media_item_types.dart';
import '../services/device_performance.dart';
import '../services/settings_service.dart';
import '../theme/mono_tokens.dart';
import 'app_icon.dart';

/// The episodes someone asked to see before watching them. It is a peek, so it
/// lasts until the app closes and is saved nowhere.
class SpoilerPeeks extends ChangeNotifier {
  SpoilerPeeks._();

  static final SpoilerPeeks instance = SpoilerPeeks._();

  final Set<String> _keys = {};

  bool contains(MediaItem episode) => _keys.contains(episode.globalKey);

  void show(MediaItem episode) {
    if (_keys.add(episode.globalKey)) notifyListeners();
  }

  void hide(MediaItem episode) {
    if (_keys.remove(episode.globalKey)) notifyListeners();
  }

  @visibleForTesting
  void clear() => _keys.clear();
}

/// Whether the picture and the story of [item] would give away something its
/// viewer has not got to yet, and has not asked to see either.
bool hidesSpoilersOf(MediaItem item) => canPeekAt(item) && !SpoilerPeeks.instance.contains(item);

/// Whether [item] is hidden, or would be had nobody asked to see it.
bool canPeekAt(MediaItem item) =>
    item.shouldHideSpoiler && (SettingsService.instanceOrNull?.read(SettingsService.hideSpoilers) ?? false);

/// Marks a list of the episodes of a series, where the ones to come stand next
/// to each other. Only there are they blurred: a row such as Continue Watching
/// shows one episode, the one its viewer is about to see.
class EpisodeList extends InheritedWidget {
  const EpisodeList({super.key, required super.child});

  static bool isAround(BuildContext context) => context.getInheritedWidgetOfExactType<EpisodeList>() != null;

  @override
  bool updateShouldNotify(EpisodeList oldWidget) => false;
}

/// The card of an episode. Pointing at it with the mouse brings every
/// [SpoilerVeil] on it into focus, and leaving it blurs them again.
///
/// A finger and a remote have nothing to point with. They ask for the episode
/// instead, by a tap on its story or in its menu: see [SpoilerPeeks].
class SpoilerArea extends StatefulWidget {
  const SpoilerArea({super.key, required this.item, required this.child});

  /// Anything but an episode is left alone.
  final Object? item;
  final Widget child;

  @override
  State<SpoilerArea> createState() => _SpoilerAreaState();
}

class _SpoilerAreaState extends State<SpoilerArea> with SingleTickerProviderStateMixin {
  static const _clearing = Duration(milliseconds: 480);
  static const _blurring = Duration(milliseconds: 260);

  late final AnimationController _veil = AnimationController(
    vsync: this,
    duration: _blurring,
    reverseDuration: _clearing,
    value: _covers ? 1 : 0,
  );

  /// Quick at first and then settling, like a lens that finds its focus. A
  /// mouse on its way elsewhere is gone before there is anything to make out.
  late final CurvedAnimation _amount = CurvedAnimation(
    parent: _veil,
    curve: Curves.easeOut,
    reverseCurve: Curves.easeInQuad,
  );
  late final Listenable _changes = Listenable.merge([
    SettingsService.instanceOrNull?.listenable(SettingsService.hideSpoilers),
    SpoilerPeeks.instance,
  ]);
  bool _pointedAt = false;

  MediaItem? get _episode => switch (widget.item) {
    final MediaItem item when item.isEpisode => item,
    _ => null,
  };

  bool get _covers => switch (_episode) {
    final episode? => !_pointedAt && hidesSpoilersOf(episode),
    null => false,
  };

  @override
  void initState() {
    super.initState();
    _changes.addListener(_update);
  }

  @override
  void didUpdateWidget(SpoilerArea oldWidget) {
    super.didUpdateWidget(oldWidget);
    final before = oldWidget.item;
    final after = widget.item;
    // Another episode in the same place never shows what this one was allowed.
    if (before is MediaItem && after is MediaItem && before.globalKey != after.globalKey) {
      _pointedAt = false;
      _veil.value = _covers ? 1 : 0;
    } else {
      _run();
    }
  }

  @override
  void dispose() {
    _changes.removeListener(_update);
    _amount.dispose();
    _veil.dispose();
    super.dispose();
  }

  void _run() {
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (still) {
      _veil.value = _covers ? 1 : 0;
    } else if (_covers) {
      _veil.forward();
    } else {
      _veil.reverse();
    }
  }

  void _update() => setState(_run);

  void _point(bool at) {
    if (_pointedAt == at) return;
    _pointedAt = at;
    _update();
  }

  @override
  Widget build(BuildContext context) {
    final episode = _episode;
    if (episode == null) return widget.child;
    return MouseRegion(
      // Not onEnter: that also fires for a card the page scrolls under a mouse
      // that stands still, and going down a list would give it all away.
      onHover: (_) => _point(true),
      onExit: (_) => _point(false),
      child: _SpoilerScope(
        veil: _amount,
        covered: _covers,
        peek: () => SpoilerPeeks.instance.show(episode),
        child: widget.child,
      ),
    );
  }
}

class _SpoilerScope extends InheritedWidget {
  const _SpoilerScope({required this.veil, required this.covered, required this.peek, required super.child});

  final Animation<double> veil;
  final bool covered;
  final VoidCallback peek;

  static _SpoilerScope? of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<_SpoilerScope>();

  @override
  bool updateShouldNotify(_SpoilerScope old) => old.veil != veil || old.covered != covered;
}

/// A picture that is out of focus while the [SpoilerArea] around it is covered.
class SpoilerVeil extends StatelessWidget {
  const SpoilerVeil({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scope = _SpoilerScope.of(context);
    if (scope == null) return child;
    // A box that struggles with effects gets a plain cover in place of a blur.
    if (DevicePerformance.isReduced) {
      return Stack(
        fit: StackFit.passthrough,
        children: [
          child,
          Positioned.fill(
            child: FadeTransition(opacity: scope.veil, child: const _Cover()),
          ),
        ],
      );
    }
    return ClipRect(
      child: SpoilerBlur(amount: scope.veil, strength: _pictureStrength, edges: TileMode.clamp, child: child),
    );
  }

  /// A share of the height, so that a large picture gives away as little as a
  /// small one.
  static Offset _pictureStrength(Size size) {
    final sigma = (size.height * 0.11).clamp(8.0, 40.0);
    return Offset(sigma, sigma);
  }
}

class _Cover extends StatelessWidget {
  const _Cover();

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Theme.of(context).colorScheme.surfaceContainerHighest,
    child: Center(child: AppIcon(Symbols.visibility_off_rounded, size: 28, color: tokens(context).textMuted)),
  );
}

/// The story of an episode, unreadable while the [SpoilerArea] around it is
/// covered. It keeps its place, so nothing on the card moves when it clears.
class SpoilerStory extends StatelessWidget {
  const SpoilerStory({super.key, required this.child, this.tapToSee = false});

  final Widget child;

  /// Whether a tap shows it, and it says so: for those without a mouse.
  final bool tapToSee;

  @override
  Widget build(BuildContext context) {
    final scope = _SpoilerScope.of(context);
    if (scope == null) return child;
    final covered = scope.covered;
    final story = ExcludeSemantics(
      excluding: covered,
      child: IgnorePointer(
        ignoring: covered,
        child: DevicePerformance.isReduced
            ? FadeTransition(opacity: ReverseAnimation(scope.veil), child: child)
            : SpoilerBlur(amount: scope.veil, strength: _storyStrength, child: child),
      ),
    );
    if (!tapToSee) {
      return Semantics(label: covered ? t.spoilers.hidden : null, child: story);
    }
    return Semantics(
      label: covered ? t.spoilers.hidden : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: covered ? scope.peek : null,
        excludeFromSemantics: true,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Align(alignment: AlignmentDirectional.topStart, heightFactor: 1, child: story),
            IgnorePointer(
              child: FadeTransition(opacity: scope.veil, child: const _TapToSee()),
            ),
          ],
        ),
      ),
    );
  }

  /// Mostly sideways: the letters of a word run into each other, and what is
  /// left are the lines. As much in every direction could still be guessed.
  static Offset _storyStrength(Size size) => const Offset(12, 3);
}

class _TapToSee extends StatelessWidget {
  const _TapToSee();

  @override
  Widget build(BuildContext context) {
    final color = tokens(context).text;
    return ExcludeSemantics(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIcon(Symbols.visibility_rounded, size: 16, color: color),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              t.spoilers.tapToSee,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: color, fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

/// Blurs [child] by [amount] of [strength]. Only its layer changes while it
/// moves: the picture under it is neither built nor painted again.
@visibleForTesting
class SpoilerBlur extends SingleChildRenderObjectWidget {
  const SpoilerBlur({
    super.key,
    required this.amount,
    required this.strength,
    this.edges = TileMode.decal,
    required super.child,
  });

  final Animation<double> amount;

  /// How far out of focus the child is at most, sideways and up and down.
  final Offset Function(Size size) strength;

  /// What is assumed to lie around the child: by default nothing, so that it
  /// fades out there.
  final TileMode edges;

  @override
  RenderObject createRenderObject(BuildContext context) => RenderSpoilerBlur(amount, strength, edges);

  @override
  void updateRenderObject(BuildContext context, RenderSpoilerBlur renderObject) {
    renderObject
      ..amount = amount
      ..strength = strength;
  }
}

@visibleForTesting
class RenderSpoilerBlur extends RenderProxyBox {
  RenderSpoilerBlur(this._amount, this._strength, this._edges) : _blurred = _amount.value > 0;

  final TileMode _edges;

  Animation<double> _amount;
  set amount(Animation<double> value) {
    if (identical(value, _amount)) return;
    if (attached) _amount.removeListener(_changed);
    _amount = value;
    if (attached) _amount.addListener(_changed);
    _changed();
  }

  Offset Function(Size size) _strength;
  set strength(Offset Function(Size size) value) {
    if (value == _strength) return;
    _strength = value;
    _changed();
  }

  bool _blurred;

  /// How far out of focus the child is now.
  Offset get sigma => _strength(size) * _amount.value;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _amount.addListener(_changed);
    _changed();
  }

  @override
  void detach() {
    _amount.removeListener(_changed);
    super.detach();
  }

  void _changed() {
    final blurred = _amount.value > 0;
    if (blurred == _blurred) {
      if (blurred) markNeedsCompositedLayerUpdate();
      return;
    }
    _blurred = blurred;
    markNeedsCompositingBitsUpdate();
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => child != null && _blurred;

  @override
  bool get isRepaintBoundary => alwaysNeedsCompositing;

  @override
  OffsetLayer updateCompositedLayer({required covariant ImageFilterLayer? oldLayer}) {
    final sigma = this.sigma;
    return (oldLayer ?? ImageFilterLayer())
      ..imageFilter = ui.ImageFilter.blur(sigmaX: sigma.dx, sigmaY: sigma.dy, tileMode: _edges);
  }
}
