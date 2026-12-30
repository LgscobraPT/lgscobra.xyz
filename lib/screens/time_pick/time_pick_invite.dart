import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../i18n/strings.g.dart';
import '../../media/media_item.dart';
import '../../media/media_server_client.dart';
import '../../media/time_pick.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/formatters.dart';
import '../../utils/media_image_helper.dart';
import '../../utils/platform_detector.dart';
import '../../widgets/home_stage.dart' show kBackdropFocus;
import '../../widgets/optimized_media_image.dart';
import 'evening_line.dart';
import 'time_pick_screen.dart';

/// Asks on the home page how much time there is: the evening as one line, with
/// a film that ends before the time under the knob is up. Choosing a time opens
/// the page that finds something to watch in it.
class TimePickInvite extends StatefulWidget {
  const TimePickInvite({super.key, required this.titles, required this.clientFor, this.now, this.seed});

  /// What the home page shows anyway, so that asking costs the server nothing.
  final List<MediaItem> titles;
  final MediaServerClient? Function(MediaItem title) clientFor;

  /// Replace the clock and chance in tests.
  final DateTime Function()? now;
  final int? seed;

  @override
  State<TimePickInvite> createState() => _TimePickInviteState();
}

class _TimePickInviteState extends State<TimePickInvite> {
  static const _wideFrom = 760.0;

  /// Hardly anything takes longer, so the line ends here and not at the
  /// [kMostTime] of the page.
  static const _most = Duration(minutes: 210);

  /// How far a mask reaches past what it fades. A picture mostly ends in the
  /// middle of a pixel, and were the mask to end there too, a line would shine
  /// through.
  static const _beyond = 1.0;

  late final int _seed = widget.seed ?? math.Random().nextInt(1 << 30);
  late DateTime _now = _clock();
  Timer? _minute;

  Duration _available = kUsualTime;

  List<TimePick> _along = const [];
  (List<MediaItem>, Duration)? _alongKey;

  DateTime _clock() => widget.now?.call() ?? DateTime.now();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The hours on the line move only while someone can see them.
    if (TickerMode.valuesOf(context).enabled) {
      _now = _clock();
      _minute ??= _tick();
    } else {
      _minute?.cancel();
      _minute = null;
    }
  }

  Timer _tick() => Timer(Duration(seconds: 60 - _clock().second), () {
    if (!mounted) return;
    setState(() {
      _now = _clock();
      _minute = _tick();
    });
  });

  @override
  void dispose() {
    _minute?.cancel();
    super.dispose();
  }

  static String? _pictureOf(MediaItem title) => title.heroArtCandidates(containerAspectRatio: 16 / 9).firstOrNull;

  /// The titles on the evening, as many as have room with [apart] between them.
  void _place(double width, double apart) {
    final minutes = (_most.inMinutes * apart / width).ceil();
    final key = (widget.titles, Duration(minutes: minutes));
    if (key == _alongKey) return;
    _alongKey = key;
    _along = titlesAlong(
      widget.titles.where((title) => _pictureOf(title) != null),
      around: kUsualTime,
      apart: key.$2,
      most: _most,
      seed: _seed,
    );
  }

  /// The last one that ends before the time is up.
  TimePick? get _pick => _along.where((pick) => pick.left <= _available).lastOrNull;

  void _open([Duration? time]) {
    if (time != null) setState(() => _available = time);
    final item = _pick?.item;
    unawaited(
      openTimePick(context, available: _available, first: item, client: item == null ? null : widget.clientFor(item)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final desktop = PlatformDetector.usesTopNavigation(context);
    final edge = desktop ? PlatformDetector.desktopPageGutter : 16.0;
    return Padding(
      padding: EdgeInsets.fromLTRB(edge, desktop ? 4 : 12, edge, desktop ? 34 : 18),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final wide = width >= _wideFrom;
          final picture = wide ? (width * 0.155).clamp(190.0, 330.0).roundToDouble() : 156.0;
          // A picture begins a little before the time its title ends, so that a
          // mouse on it is at a time there is enough of. A finger covers it
          // anyway, and there it stands right above the knob.
          final before = picture * 16 / 9 * (wide ? 0.3 : 0.5);
          _place(width, picture * 16 / 9 * (wide ? 0.5 : 0.3));
          // The line begins where the pictures end; without any, the words
          // stand right above it.
          final above = _along.isNotEmpty
              ? picture - EveningLine.trackTop
              : wide
              ? 20.0
              : 0.0;
          final evening = SizedBox(
            height: above + EveningLine.height,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                if (_along.isNotEmpty)
                  Positioned(
                    top: -_beyond,
                    left: -edge,
                    right: -edge,
                    height: picture + 2 * _beyond,
                    child: ExcludeSemantics(
                      child: RepaintBoundary(
                        child: _buildScenes(context, width, picture, before: before, edge: edge, words: wide),
                      ),
                    ),
                  ),
                EveningLine(
                  now: _now,
                  available: _available,
                  most: _most,
                  filled: _pick?.left,
                  above: above,
                  onChanged: (time) => setState(() => _available = time),
                  onChosen: _open,
                ),
                if (wide)
                  Positioned(
                    top: 0,
                    left: 0,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 480),
                      child: _buildWords(context),
                    ),
                  ),
              ],
            ),
          );
          return wide
              ? evening
              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [_buildWords(context), evening]);
        },
      ),
    );
  }

  Widget _buildWords(BuildContext context) {
    final tk = tokens(context);
    final pick = _pick;
    final said = TextStyle(color: tk.textMuted, fontSize: 15, height: 1.35);
    String clock(Duration time) =>
        formatClockTime(_now.add(time), is24Hour: MediaQuery.alwaysUse24HourFormatOf(context));
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _open,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              t.timePick.homeTitle,
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontSize: 21, fontWeight: FontWeight.w700, letterSpacing: -0.4),
            ),
            if (_along.isNotEmpty) ...[
              const SizedBox(height: 6),
              AnimatedSwitcher(
                duration: tk.normal,
                layoutBuilder: (current, previous) => Stack(children: [...previous, ?current]),
                child: pick == null
                    ? Text(t.timePick.nothing(time: clock(_available)), maxLines: 1, style: said)
                    : Row(
                        key: ValueKey(pick.item.globalKey),
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              pick.item.grandparentTitle ?? pick.item.displayTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: said.copyWith(color: tk.text, fontWeight: FontWeight.w600),
                            ),
                          ),
                          const SizedBox(width: 9),
                          Text(t.videoControls.endsAt(time: clock(pick.left)), maxLines: 1, style: said),
                        ],
                      ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildScenes(
    BuildContext context,
    double width,
    double height, {
    required double before,
    required double edge,
    required bool words,
  }) {
    final picture = height * 16 / 9;
    final lit = _pick;
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (bounds) => const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Colors.transparent, Colors.black, Colors.black, Colors.transparent],
        stops: [0, 0.14, 0.52, 0.96],
      ).createShader(bounds),
      child: Stack(
        children: [
          // The one that is lit lies over its neighbours.
          for (final pick in [..._along.where((pick) => !identical(pick, lit)), ?lit])
            Positioned(
              key: ValueKey(pick.item.globalKey),
              top: _beyond,
              left: edge + width * pick.left.inSeconds / _most.inSeconds - before,
              width: picture,
              height: height,
              child: _buildScene(context, pick, picture, height, lit: identical(pick, lit)),
            ),
          // Takes the pictures away from behind the words.
          if (words)
            const Positioned(
              top: 0,
              left: 0,
              bottom: 0,
              width: 560,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  backgroundBlendMode: BlendMode.dstOut,
                  gradient: RadialGradient(
                    center: Alignment.topLeft,
                    radius: 1,
                    transform: _Stretched(),
                    colors: [Color(0xCC000000), Color(0x9E000000), Color(0x00000000)],
                    stops: [0, 0.45, 1],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildScene(BuildContext context, TimePick pick, double width, double height, {required bool lit}) {
    final tk = tokens(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: lit ? 1 : 0.3),
      duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : tk.expressive,
      curve: Easing.emphasizedDecelerate,
      builder: (context, light, child) => ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (bounds) {
          final ink = Colors.black.withValues(alpha: light);
          Color part(double share) => Colors.black.withValues(alpha: light * share);
          return LinearGradient(
            colors: [part(0), part(0.18), part(0.82), ink, ink, part(0.82), part(0.18), part(0)],
            stops: const [0, 0.1, 0.26, 0.36, 0.64, 0.74, 0.9, 1],
          ).createShader(bounds);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: _beyond),
          child: child,
        ),
      ),
      child: OptimizedMediaImage(
        client: widget.clientFor(pick.item),
        imagePath: _pictureOf(pick.item),
        width: width - 2 * _beyond,
        height: height,
        alignment: kBackdropFocus,
        imageType: ImageType.art,
        placeholder: (_, _) => const SizedBox.expand(),
        errorWidget: (_, _, _) => const SizedBox.expand(),
      ),
    );
  }
}

/// Turns the circle of a gradient into an ellipse that fills the box.
class _Stretched extends GradientTransform {
  const _Stretched();

  @override
  Matrix4? transform(Rect bounds, {TextDirection? textDirection}) {
    final short = bounds.shortestSide;
    return Matrix4.identity()
      ..translateByDouble(bounds.left, bounds.top, 0, 1)
      ..scaleByDouble(bounds.width / short, bounds.height / short, 1, 1)
      ..translateByDouble(-bounds.left, -bounds.top, 0, 1);
  }
}
