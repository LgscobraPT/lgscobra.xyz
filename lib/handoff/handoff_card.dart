import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../i18n/strings.g.dart';
import '../media/media_item.dart';
import '../media/media_kind.dart';
import '../media/media_server_client.dart';
import '../theme/aurora.dart';
import '../theme/mono_tokens.dart';
import '../utils/formatters.dart';
import '../utils/platform_detector.dart';
import '../watch_together/widgets/stage_actions.dart';
import '../widgets/app_icon.dart';
import '../widgets/home_stage.dart' show kBackdropFocus;
import '../widgets/optimized_media_image.dart';
import '../widgets/spoiler_veil.dart';
import 'handoff_desk.dart';
import 'spot.dart';

/// Where [device] is, seen from a device of the kind [here].
String whereItIs(SpotDevice device, {required SpotDeviceKind here}) {
  final where = t.handoff.where;
  final another = device.kind == here;
  return switch (device.kind) {
    SpotDeviceKind.phone => another ? where.otherPhone : where.phone,
    SpotDeviceKind.tablet => another ? where.otherTablet : where.tablet,
    SpotDeviceKind.tv => another ? where.otherTv : where.tv,
    SpotDeviceKind.pc => another ? where.otherPc : where.pc,
    SpotDeviceKind.mac => another ? where.otherMac : where.mac,
  };
}

/// The title of another device, with the very second it is at.
class HandoffCard extends StatefulWidget {
  const HandoffCard({
    super.key,
    required this.offer,
    required this.item,
    required this.here,
    required this.onTake,
    required this.onDismiss,
    this.client,
    this.drawn = kAlwaysCompleteAnimation,
    this.busy = false,
  });

  final HandoffOffer offer;
  final MediaItem item;
  final MediaServerClient? client;
  final SpotDeviceKind here;

  /// How much of the card has arrived; its line is drawn along with it.
  final Animation<double> drawn;
  final bool busy;
  final VoidCallback onTake;
  final VoidCallback onDismiss;

  static const _width = 456.0;

  @override
  State<HandoffCard> createState() => _HandoffCardState();
}

class _HandoffCardState extends State<HandoffCard> {
  late final Timer _second = Timer.periodic(const Duration(seconds: 1), (_) {
    // The clock over there runs, or minutes have gone by since.
    if (mounted) setState(() {});
  });

  @override
  void initState() {
    super.initState();
    _second;
  }

  @override
  void dispose() {
    _second.cancel();
    super.dispose();
  }

  String get _state {
    final spot = widget.offer.spot;
    final where = whereItIs(spot.device, here: widget.here);
    if (spot.isStopped) {
      final ago = formatAgo(DateTime.fromMillisecondsSinceEpoch(spot.at));
      return toBulletedString([t.handoff.stopped(where: where), ago]);
    }
    if (widget.offer.leftHere) return t.handoff.moved(where: where);
    return spot.isPlaying ? t.handoff.playing(where: where) : t.handoff.paused(where: where);
  }

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final item = widget.item;
    final spot = widget.offer.spot;
    final position = spot.positionAt(DateTime.now());
    final leftHere = widget.offer.leftHere;
    final large = PlatformDetector.isTV();
    final episode = item.kind == MediaKind.episode;
    final below = episode
        ? toBulletedString([
            ?formatSeasonEpisodeLabel(item.parentIndex, item.index),
            if (item.title case final title? when title.isNotEmpty) title,
          ])
        : item.year?.toString();
    return Semantics(
      container: true,
      liveRegion: true,
      label: _state,
      child: SpoilerArea(
        item: item,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: HandoffCard._width),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: tk.surface,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: tk.text.withValues(alpha: 0.12)),
              boxShadow: const [BoxShadow(color: Color(0xB3000000), blurRadius: 40, offset: Offset(0, 16))],
            ),
            child: Material(
              type: MaterialType.transparency,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(2, 0, 2, 11),
                      child: ExcludeSemantics(
                        child: _Where(spot: spot, text: _state, color: tk.textMuted),
                      ),
                    ),
                    Row(
                      children: [
                        _Still(item: item, client: widget.client, spot: spot, position: position, drawn: widget.drawn),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                item.displayTitle,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 19,
                                  height: 1.2,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.3,
                                  color: tk.text,
                                ),
                              ),
                              if (below != null) ...[
                                const SizedBox(height: 4),
                                Text(
                                  below,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 13, height: 1.3, color: tk.textMuted),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: DefaultTextStyle.merge(
                            style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
                            child: StageButton(
                              main: true,
                              expand: true,
                              autofocus: large,
                              busy: widget.busy,
                              height: 44,
                              icon: leftHere && !spot.isStopped ? Symbols.undo_rounded : Symbols.play_arrow_rounded,
                              label: leftHere && !spot.isStopped
                                  ? t.handoff.back
                                  : t.handoff.go(time: formatDurationTimestamp(position)),
                              onPressed: widget.busy ? null : widget.onTake,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        StageButton(
                          height: 44,
                          label: leftHere && !spot.isStopped ? t.common.ok : t.common.notNow,
                          onPressed: widget.busy ? null : widget.onDismiss,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Which device it is and what it does, with a light that beats while it plays.
class _Where extends StatelessWidget {
  const _Where({required this.spot, required this.text, required this.color});

  final Spot spot;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Stack(
        clipBehavior: Clip.none,
        children: [
          AppIcon(
            switch (spot.device.kind) {
              SpotDeviceKind.phone => Symbols.smartphone_rounded,
              SpotDeviceKind.tablet => Symbols.tablet_rounded,
              SpotDeviceKind.tv => Symbols.tv_rounded,
              SpotDeviceKind.pc => Symbols.desktop_windows_rounded,
              SpotDeviceKind.mac => Symbols.laptop_mac_rounded,
            },
            size: 17,
            color: color,
          ),
          if (spot.isPlaying) const Positioned(right: -2, top: -1, child: _Beat()),
        ],
      ),
      const SizedBox(width: 7),
      Flexible(
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: color),
        ),
      ),
    ],
  );
}

class _Beat extends StatefulWidget {
  const _Beat();

  @override
  State<_Beat> createState() => _BeatState();
}

class _BeatState extends State<_Beat> with SingleTickerProviderStateMixin {
  late final _beat = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _beat.stop();
    } else if (!_beat.isAnimating) {
      unawaited(_beat.repeat());
    }
  }

  @override
  void dispose() {
    _beat.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return RepaintBoundary(
      child: SizedBox.square(
        dimension: 7,
        child: AnimatedBuilder(
          animation: _beat,
          builder: (context, child) {
            final wave = Curves.easeOut.transform(_beat.value);
            return DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: tk.auroraMark,
                border: Border.all(color: tk.surface, width: 1),
                boxShadow: [
                  BoxShadow(
                    color: tk.auroraMark.withValues(alpha: 0.7 * (1 - wave)),
                    spreadRadius: wave * 5,
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Still extends StatelessWidget {
  const _Still({
    required this.item,
    required this.client,
    required this.spot,
    required this.position,
    required this.drawn,
  });

  final MediaItem item;
  final MediaServerClient? client;
  final Spot spot;
  final Duration position;
  final Animation<double> drawn;

  static const _width = 136.0;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final picture = item.kind == MediaKind.episode
        ? item.thumbPath ?? item.grandparentArtPath ?? item.artPath
        : item.artPath ?? item.thumbPath;
    final image = OptimizedMediaImage.thumb(
      client: client,
      imagePath: picture,
      width: _width,
      height: _width * 9 / 16,
      alignment: kBackdropFocus,
    );
    final total = spot.duration.inMilliseconds;
    final fraction = total > 0 ? math.min(1.0, position.inMilliseconds / total) : 0.0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            width: _width,
            height: _width * 9 / 16,
            // Someone in the middle of an episode has not seen all of it.
            child: picture == item.thumbPath ? SpoilerVeil(child: image) : image,
          ),
        ),
        const SizedBox(height: 7),
        SizedBox(
          width: _width - 4,
          height: 3,
          child: DecoratedBox(
            decoration: BoxDecoration(color: tk.text.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(2)),
            child: AnimatedBuilder(
              animation: drawn,
              builder: (context, line) => FractionallySizedBox(
                alignment: AlignmentDirectional.centerStart,
                widthFactor: fraction * Curves.easeOutCubic.transform(drawn.value.clamp(0.0, 1.0)),
                child: line,
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(gradient: tk.auroraLine, borderRadius: BorderRadius.circular(2)),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
