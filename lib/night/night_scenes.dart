part of 'night_page.dart';

/// A breath of the chosen scene's colours over the dark, and moonlight.
class _NightSky extends StatelessWidget {
  const _NightSky({required this.pictures, required this.scene});

  final NightPictures pictures;
  final int scene;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: pictures,
    builder: (context, _) => Stack(
      fit: StackFit.expand,
      children: [
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 700),
          layoutBuilder: (current, previous) => Stack(fit: StackFit.expand, children: [...previous, ?current]),
          child: switch (pictures[scene]?.soft) {
            final soft? => RawImage(
              key: ValueKey(scene),
              image: soft,
              fit: BoxFit.cover,
              filterQuality: FilterQuality.medium,
              opacity: const AlwaysStoppedAnimation(0.42),
            ),
            null => const SizedBox.expand(key: ValueKey(-1)),
          },
        ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xE6030406), Color(0x73030406), Color(0xF2030406)],
              stops: [0, 0.45, 1],
            ),
          ),
        ),
      ],
    ),
  );
}

/// The scenes side by side, the chosen one large in the middle. What comes
/// after it may be new to them, so only its colours show.
class _NightScenes extends StatelessWidget {
  const _NightScenes({
    super.key,
    required this.night,
    required this.scenes,
    required this.pictures,
    required this.client,
    required this.place,
    required this.light,
    required this.focusNode,
    required this.width,
    required this.picture,
    required this.describe,
    required this.chosen,
    required this.onKeyEvent,
    required this.onDrag,
    required this.onLetGo,
    required this.onChoose,
  });

  final Night night;
  final List<int> scenes;
  final NightPictures pictures;
  final MediaServerClient? client;
  final Animation<double> place;
  final Animation<double> light;
  final FocusNode focusNode;
  final double width;

  /// How large the chosen one is.
  final Size picture;

  /// What a scene is, in words.
  final String Function(int scene) describe;
  final int chosen;
  final FocusOnKeyEventCallback onKeyEvent;
  final ValueChanged<double> onDrag;
  final ValueChanged<double> onLetGo;
  final ValueChanged<int> onChoose;

  static const double _aside = 0.62;
  static const double _gap = 14;

  /// From the middle of the strip to the middle of a scene [away] from it.
  double _offset(double away) {
    final first = picture.width * (1 + _aside) / 2 + _gap;
    final next = picture.width * _aside + _gap;
    final far = away.abs();
    return (far <= 1 ? far * first : first + (far - 1) * next) * away.sign;
  }

  @override
  Widget build(BuildContext context) {
    final scene = picture.width * _aside + _gap;
    final isFirst = chosen == 0;
    final isLast = chosen == scenes.length - 1;
    return Semantics(
      slider: true,
      value: describe(chosen),
      increasedValue: isLast ? null : describe(chosen + 1),
      decreasedValue: isFirst ? null : describe(chosen - 1),
      onIncrease: isLast ? null : () => onChoose(chosen + 1),
      onDecrease: isFirst ? null : () => onChoose(chosen - 1),
      excludeSemantics: true,
      child: Listener(
        onPointerSignal: (event) {
          if (event is! PointerScrollEvent) return;
          final delta = event.scrollDelta.dy.abs() > event.scrollDelta.dx.abs()
              ? event.scrollDelta.dy
              : event.scrollDelta.dx;
          if (delta == 0) return;
          GestureBinding.instance.pointerSignalResolver.register(event, (_) => onChoose(chosen + delta.sign.toInt()));
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragUpdate: (drag) => onDrag(-drag.delta.dx / scene),
          onHorizontalDragEnd: (drag) => onLetGo(-drag.velocity.pixelsPerSecond.dx / scene),
          onHorizontalDragCancel: () => onLetGo(0),
          child: Focus(
            focusNode: focusNode,
            onKeyEvent: onKeyEvent,
            child: SizedBox(
              width: width,
              height: picture.height,
              child: ListenableBuilder(
                listenable: Listenable.merge([place, light, pictures, focusNode]),
                builder: (context, _) => _buildStrip(context),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStrip(BuildContext context) {
    final middle = place.value;
    // They come out from behind the chosen one.
    final open = Curves.easeOutCubic.transform(((light.value - 0.25) / 0.75).clamp(0.0, 1.0));
    final reach = (width / 2 / (picture.width * _aside + _gap)).ceil() + 1;
    final nearest = middle.round();
    final order = [
      for (var index = nearest - reach; index <= nearest + reach; index++)
        if (index >= 0 && index < scenes.length) index,
    ]..sort((a, b) => (b - middle).abs().compareTo((a - middle).abs()));
    return Stack(
      clipBehavior: Clip.none,
      children: [for (final index in order) _buildScene(context, index, index - middle, open)],
    );
  }

  Widget _buildScene(BuildContext context, int index, double away, double open) {
    final far = away.abs().clamp(0.0, 1.0);
    final size = picture * lerpDouble(1, _aside, far)!;
    final center = width / 2 + _offset(away) * open;
    if (center + size.width / 2 < 0 || center - size.width / 2 > width) return const SizedBox.shrink();
    final mark = night.marks[scenes[index]];
    final after = away.clamp(0.0, 1.0);
    final edge = ((away.abs() - 1.6) / 1.6).clamp(0.0, 1.0);
    final focused = far < 0.5 && focusNode.hasFocus && InputModeTracker.isKeyboardMode(context);
    return Positioned(
      key: ValueKey(index),
      left: center - size.width / 2,
      top: (picture.height - size.height) / 2,
      width: size.width,
      height: size.height,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: () => onChoose(index),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(lerpDouble(18, 13, far)!),
              boxShadow: far < 1
                  ? [
                      BoxShadow(
                        color: Color.fromRGBO(0, 0, 0, 0.7 * (1 - far)),
                        blurRadius: 50,
                        offset: const Offset(0, 18),
                      ),
                    ]
                  : null,
            ),
            position: DecorationPosition.background,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(lerpDouble(18, 13, far)!),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(
                    color: const Color(0xFF0D1016),
                    child: _SceneImage(
                      picture: pictures[index],
                      title: night.titles[mark.title],
                      client: client,
                      covered: after,
                    ),
                  ),
                  ColoredBox(color: _black.withValues(alpha: far * (away > 0 ? 0.5 : 0.34) + edge * 0.4)),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(lerpDouble(18, 13, far)!),
                      border: Border.all(
                        width: focused ? 3 : 1,
                        color: Colors.white.withValues(alpha: focused ? 0.95 : lerpDouble(0.22, 0.08, far)!),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SceneImage extends StatelessWidget {
  const _SceneImage({required this.picture, required this.title, required this.client, required this.covered});

  final NightPicture? picture;
  final NightTitle title;
  final MediaServerClient? client;

  /// From seen to not seen.
  final double covered;

  @override
  Widget build(BuildContext context) {
    final picture = this.picture;
    if (picture == null) return Opacity(opacity: 1 - covered, child: _buildStill());
    return Stack(
      fit: StackFit.expand,
      children: [
        if (covered < 1) RawImage(image: picture.sharp, fit: BoxFit.cover, filterQuality: FilterQuality.medium),
        if (covered > 0)
          RawImage(
            image: picture.soft,
            fit: BoxFit.cover,
            filterQuality: FilterQuality.medium,
            opacity: AlwaysStoppedAnimation(covered),
          ),
      ],
    );
  }

  /// The title's own picture, for a server without pictures of the scenes.
  Widget _buildStill() {
    final path = title.item.thumbPath;
    if (path == null) return const SizedBox.shrink();
    final serverId = serverIdOrNull(title.item.serverId);
    return OptimizedMediaImage.thumb(
      client: client,
      imagePath: path,
      localFilePath: serverId == null
          ? null
          : DownloadArtworkService.localPathSync(DownloadStorageService.instance, serverId, path),
      placeholder: (_, _) => const SizedBox.shrink(),
      errorWidget: (_, _, _) => const SizedBox.shrink(),
    );
  }
}

/// The night from the last sign of life to the moment it stopped, a piece for
/// each title, with the moon where they fell asleep.
class _NightLine extends StatelessWidget {
  _NightLine({
    required this.night,
    required this.scenes,
    required this.place,
    required this.light,
    required this.moonKey,
    required this.chosen,
    required this.onChoose,
  });

  final Night night;
  final List<int> scenes;
  final Animation<double> place;
  final Animation<double> light;
  final GlobalKey moonKey;
  final int chosen;
  final ValueChanged<int> onChoose;

  static const double moon = 20;
  static const double _height = 30;

  /// Where a mark is on the line, from 0 to 1.
  double _at(int mark) => night.marks.length < 2 ? 0 : mark / (night.marks.length - 1);

  double _atPlace(double place) {
    final from = place.floor().clamp(0, scenes.length - 1);
    final to = place.ceil().clamp(0, scenes.length - 1);
    return lerpDouble(_at(scenes[from]), _at(scenes[to]), (place - from).clamp(0.0, 1.0))!;
  }

  /// Where each title begins, and the end of the last one.
  late final List<double> _edges = [
    for (var title = 0; title < night.titles.length; title++)
      _at(night.marks.indexWhere((mark) => mark.title == title)),
    1,
  ];

  void _pick(double x, double width) {
    final at = (x / width).clamp(0.0, 1.0);
    var nearest = 0;
    for (var index = 1; index < scenes.length; index++) {
      if ((_at(scenes[index]) - at).abs() < (_at(scenes[nearest]) - at).abs()) nearest = index;
    }
    if (nearest != chosen) onChoose(nearest);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      final title = night.marks[scenes[chosen]].title;
      return ExcludeSemantics(
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (tap) => _pick(tap.localPosition.dx, width),
            onHorizontalDragUpdate: (drag) => _pick(drag.localPosition.dx, width),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  height: _height,
                  child: AnimatedBuilder(
                    animation: Listenable.merge([place, light]),
                    builder: (context, _) {
                      final at = _atPlace(place.value) * width;
                      return Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Positioned.fill(
                            child: CustomPaint(
                              painter: _NightLinePainter(
                                edges: _edges,
                                at: at,
                                drawn: Curves.easeInOutCubic.transform(((light.value - 0.3) / 0.7).clamp(0.0, 1.0)),
                              ),
                            ),
                          ),
                          Positioned(
                            left: at - moon / 2,
                            top: (_height - moon) / 2,
                            width: moon,
                            height: moon,
                            child: Opacity(
                              key: moonKey,
                              // Until it has landed, another one is on its way.
                              opacity: light.isCompleted ? 1 : 0,
                              child: const _Moon(size: moon, strength: 1),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
                if (night.titles.length > 1) ...[
                  const SizedBox(height: 4),
                  _Arriving(
                    light: light,
                    from: 0.5,
                    child: SizedBox(
                      height: 18,
                      child: Stack(
                        children: [
                          for (var index = 0; index < night.titles.length; index++)
                            _buildName(index, width, lit: index == title),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    },
  );

  Widget _buildName(int index, double width, {required bool lit}) {
    final left = _edges[index] * width;
    final room = _edges[index + 1] * width - left;
    final item = night.titles[index].item;
    final season = formatSeasonEpisodeLabel(item.parentIndex, item.index);
    final name = switch (room) {
      >= 62 => season,
      >= 28 when item.index != null => 'E${item.index}',
      _ => null,
    };
    if (name == null) return const SizedBox.shrink();
    return Positioned(
      left: left,
      width: room,
      child: Text(
        name,
        maxLines: 1,
        overflow: TextOverflow.clip,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: Colors.white.withValues(alpha: lit ? 0.92 : 0.42),
        ),
      ),
    );
  }
}

class _NightLinePainter extends CustomPainter {
  const _NightLinePainter({required this.edges, required this.at, required this.drawn});

  final List<double> edges;
  final double at;
  final double drawn;

  static const double _thick = 4;
  static const double _gap = 5;

  @override
  void paint(Canvas canvas, Size size) {
    final top = (size.height - _thick) / 2;
    final dark = Paint()..color = Colors.white.withValues(alpha: 0.16);
    final lit = Paint()
      ..shader = LinearGradient(
        colors: [Colors.white.withValues(alpha: 0.62), _moonlight],
      ).createShader(Rect.fromLTWH(0, top, math.max(at, 1), _thick));
    canvas.clipRect(Rect.fromLTWH(-2, 0, (size.width + 4) * drawn, size.height));
    for (var index = 0; index < edges.length - 1; index++) {
      final left = edges[index] * size.width + (index == 0 ? 0 : _gap / 2);
      final right = edges[index + 1] * size.width - (index == edges.length - 2 ? 0 : _gap / 2);
      if (right <= left) continue;
      final piece = RRect.fromLTRBR(left, top, right, top + _thick, const Radius.circular(_thick / 2));
      canvas.drawRRect(piece, dark);
      if (at <= left) continue;
      canvas
        ..save()
        ..clipRect(Rect.fromLTRB(left, 0, at, size.height))
        ..drawRRect(piece, lit)
        ..restore();
    }
  }

  @override
  bool shouldRepaint(_NightLinePainter old) => old.at != at || old.drawn != drawn || old.edges != edges;
}

class _Moon extends StatelessWidget {
  const _Moon({required this.size, required this.strength});

  final double size;
  final double strength;

  @override
  Widget build(BuildContext context) => Center(
    child: AppIcon(
      Symbols.bedtime_rounded,
      fill: 1,
      size: size,
      color: _moonlight.withValues(alpha: strength),
      shadows: [
        // The line goes on behind it, not through it.
        const Shadow(color: _black, blurRadius: 3),
        Shadow(color: _moonlight.withValues(alpha: 0.5 * strength), blurRadius: 14),
      ],
    ),
  );
}
