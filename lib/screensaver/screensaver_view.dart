import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../i18n/app_locale_utils.dart';
import '../i18n/server_names.dart';
import '../i18n/strings.g.dart';
import '../media/media_item.dart';
import '../media/media_server_client.dart';
import '../services/device_performance.dart';
import '../utils/formatters.dart';
import '../utils/platform_detector.dart';
import '../widgets/fitting_title_text.dart';
import '../widgets/optimized_media_image.dart';
import 'scene_painter.dart';
import 'scene_reel.dart';
import 'steady_frames.dart';

/// The whole screen given to slow pictures of what is on the server, with the
/// name of each and the hour.
///
/// On a wide screen the words stand on one line at the bottom, as they do on a
/// paused film. An upright phone has the hour on top, where its own lock screen
/// has it.
class ScreensaverView extends StatefulWidget {
  const ScreensaverView({super.key, required this.reel, required this.client, this.resting = false, this.now});

  final SceneReel reel;
  final MediaServerClient? client;

  /// Nobody has come for a long time: only the hour is left, dimmed, and the
  /// device gets some rest.
  final bool resting;

  /// Overridden by tests only.
  final DateTime Function()? now;

  @override
  State<ScreensaverView> createState() => _ScreensaverViewState();
}

class _ScreensaverViewState extends State<ScreensaverView> {
  static const _goesDark = Duration(seconds: 4);

  late final _frames = SteadyFrames(widget.reel.advance, perSecond: DevicePerformance.isReduced ? 30 : 60);
  final SceneDust? _dust = DevicePerformance.isReduced ? null : SceneDust();
  Timer? _dark;
  Timer? _minute;
  late DateTime _now = _clock();
  bool _still = false;

  DateTime _clock() => (widget.now ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    _frames.start();
    _waitForMinute();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
  }

  @override
  void didUpdateWidget(ScreensaverView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.resting && !oldWidget.resting) _dark = Timer(_goesDark, _frames.stop);
  }

  @override
  void dispose() {
    _dark?.cancel();
    _minute?.cancel();
    _frames.stop();
    super.dispose();
  }

  void _waitForMinute() {
    _minute = Timer(Duration(seconds: 60 - _now.second), () {
      if (!mounted) return;
      setState(() => _now = _clock());
      _waitForMinute();
    });
  }

  /// Nothing may stay on the same spot for hours, or it burns into the screen.
  /// The words go round in a small circle, one pixel with each minute.
  Offset get _away {
    final turn = (_now.hour * 60 + _now.minute) * 2 * math.pi / 57;
    return Offset(math.cos(turn), math.sin(turn)) * 9;
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final upright = size.height > size.width * 1.15;
    // Darker at night, when the room is too.
    final night = _now.hour >= 23 || _now.hour < 7;
    return ColoredBox(
      color: const Color(0xFF000000),
      child: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedOpacity(
            opacity: widget.resting ? 0 : 1,
            duration: _goesDark,
            child: RepaintBoundary(
              child: CustomPaint(
                painter: ScenePainter(
                  reel: widget.reel,
                  brightness: night ? 0.8 : 0.96,
                  dust: _still ? null : _dust,
                  still: _still,
                ),
              ),
            ),
          ),
          AnimatedOpacity(
            opacity: widget.resting ? 0.42 : 1,
            duration: _goesDark,
            child: ValueListenableBuilder(
              valueListenable: widget.reel.shown,
              builder: (context, scene, _) => _Words(
                now: _now,
                away: _away,
                upright: upright,
                title: widget.resting || scene == null
                    ? null
                    : _Title(
                        key: ValueKey(scene),
                        item: scene.item,
                        client: widget.client,
                        size: size,
                        upright: upright,
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

const _bright = Color(0xF5FFFFFF);
const _soft = Color(0xC4FFFFFF);
const _shadow = [Shadow(color: Color(0x99000000), blurRadius: 22), Shadow(color: Color(0x66000000), blurRadius: 4)];

class _Words extends StatelessWidget {
  const _Words({required this.now, required this.away, required this.upright, required this.title});

  final DateTime now;

  /// How far the words are from their usual place.
  final Offset away;
  final bool upright;
  final Widget? title;

  static const _shade = [Color(0xC2000000), Color(0x6B000000), Color(0x00000000)];

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final padding = MediaQuery.viewPaddingOf(context);
    final name = AnimatedSwitcher(
      duration: const Duration(milliseconds: 2800),
      reverseDuration: const Duration(milliseconds: 900),
      switchInCurve: const Interval(0.5, 1, curve: Curves.easeOut),
      switchOutCurve: Curves.easeIn,
      layoutBuilder: (current, previous) =>
          Stack(alignment: upright ? Alignment.bottomCenter : Alignment.bottomLeft, children: [...previous, ?current]),
      child: title ?? const SizedBox.shrink(),
    );
    final hour = _Hour(now: now, size: size, centred: upright);
    if (upright) {
      return Stack(
        fit: StackFit.expand,
        children: [
          const _Shade(alignment: Alignment.topCenter, share: 0.42, colors: _shade),
          const _Shade(alignment: Alignment.bottomCenter, share: 0.38, colors: _shade),
          Transform.translate(
            offset: away,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                24 + padding.left,
                padding.top + size.height * 0.075,
                24 + padding.right,
                padding.bottom + size.height * 0.07,
              ),
              child: Column(children: [hour, const Spacer(), name]),
            ),
          ),
        ],
      );
    }
    final aside = math.max(28.0, size.width * 0.04);
    return Stack(
      fit: StackFit.expand,
      children: [
        const _Shade(alignment: Alignment.bottomCenter, share: 0.5, colors: _shade),
        Transform.translate(
          offset: away,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              aside + padding.left,
              0,
              aside + padding.right,
              padding.bottom + math.max(24, size.height * 0.06),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Align(alignment: Alignment.bottomLeft, heightFactor: 1, child: name),
                ),
                SizedBox(width: aside),
                hour,
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _Shade extends StatelessWidget {
  const _Shade({required this.alignment, required this.share, required this.colors});

  final Alignment alignment;
  final double share;
  final List<Color> colors;

  @override
  Widget build(BuildContext context) => Align(
    alignment: alignment,
    child: FractionallySizedBox(
      widthFactor: 1,
      heightFactor: share,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: alignment, end: -alignment, colors: colors, stops: const [0, 0.42, 1]),
        ),
      ),
    ),
  );
}

class _Hour extends StatelessWidget {
  const _Hour({required this.now, required this.size, required this.centred});

  final DateTime now;
  final Size size;
  final bool centred;

  @override
  Widget build(BuildContext context) {
    final height = centred ? math.min(size.width * 0.21, 120.0) : (size.height * 0.085).clamp(44.0, 128.0);
    final day = DateFormat.MMMMEEEEd(LocaleSettings.currentLocale.intlLocaleName).format(now);
    final hour = Text(
      formatClockTime(now, is24Hour: MediaQuery.alwaysUse24HourFormatOf(context)),
      maxLines: 1,
      softWrap: false,
      textScaler: TextScaler.noScaling,
      style: TextStyle(
        color: _bright,
        fontSize: height,
        height: 1,
        fontWeight: FontWeight.w300,
        letterSpacing: -height * 0.03,
        shadows: _shadow,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    final date = Text(
      // Some languages write the day in small letters, but this is a line of
      // its own.
      day.isEmpty ? day : day[0].toUpperCase() + day.substring(1),
      maxLines: 1,
      softWrap: false,
      textScaler: TextScaler.noScaling,
      style: TextStyle(
        color: _soft,
        fontSize: math.max(14, height * 0.235),
        height: 1.25,
        fontWeight: FontWeight.w500,
        shadows: _shadow,
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: centred ? CrossAxisAlignment.center : CrossAxisAlignment.end,
      children: centred ? [date, SizedBox(height: height * 0.06), hour] : [hour, SizedBox(height: height * 0.1), date],
    );
  }
}

class _Title extends StatelessWidget {
  const _Title({super.key, required this.item, required this.client, required this.size, required this.upright});

  final MediaItem item;
  final MediaServerClient? client;
  final Size size;
  final bool upright;

  @override
  Widget build(BuildContext context) {
    final alignment = upright ? Alignment.bottomCenter : Alignment.bottomLeft;
    final height = upright ? 84.0 : (size.height * 0.11).clamp(54.0, 150.0);
    final width = math.min(size.width * (upright ? 0.74 : 0.34), height * 4.2);
    final line = math.max(14.0, upright ? 15.5 : size.height * 0.02);
    final facts = [if (item.year != null) '${item.year}', ...?item.genres?.take(2).map(serverNameInAppLanguage)];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: upright ? CrossAxisAlignment.center : CrossAxisAlignment.start,
      children: [
        ClearLogoImage(
          client: client,
          logoPath: item.clearLogoPath,
          width: width,
          height: height,
          fallbackWidth: math.min(size.width * (upright ? 0.86 : 0.5), height * 7),
          alignment: alignment,
          fallbackBuilder: (context) => FittingTitleText(
            item.displayTitle,
            alignment: alignment,
            textAlign: upright ? TextAlign.center : TextAlign.start,
            style: TextStyle(
              color: _bright,
              fontSize: height * 0.44,
              height: 1.08,
              fontWeight: FontWeight.w700,
              letterSpacing: -height * 0.008,
              shadows: _shadow,
            ),
          ),
        ),
        SizedBox(height: line * 0.9),
        Text(
          toBulletedString(facts),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textScaler: TextScaler.noScaling,
          style: TextStyle(color: _soft, fontSize: line, height: 1.3, fontWeight: FontWeight.w500, shadows: _shadow),
        ),
        if (PlatformDetector.isTV()) ...[
          SizedBox(height: line * 0.5),
          Text(
            t.screensaver.pressOk,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textScaler: TextScaler.noScaling,
            style: TextStyle(color: _soft.withValues(alpha: 0.55), fontSize: line * 0.88, shadows: _shadow),
          ),
        ],
      ],
    );
  }
}
