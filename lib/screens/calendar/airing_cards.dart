import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../calendar/airing.dart';
import '../../focus/focusable_button.dart';
import '../../focus/focusable_wrapper.dart';
import '../../i18n/strings.g.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../widgets/app_icon.dart';
import '../watchlist/wanted_title.dart';
import 'calendar_words.dart';

/// An episode with what the page knows about it.
class AiringView {
  const AiringView({
    required this.airing,
    required this.clock,
    required this.now,
    this.seriesOnServer = false,
    this.onServer = false,
    required this.onOpen,
  });

  final Airing airing;
  final CalendarClock clock;
  final DateTime now;

  /// The series is there, and this episode of it.
  final bool seriesOnServer;
  final bool onServer;
  final VoidCallback onOpen;

  /// Sooner than this, it is a matter of hours and not of days.
  static const _soon = Duration(hours: 36);

  bool get isOut => airing.isOut(now);

  /// One thing worth knowing beside the hour.
  String? get standing {
    if (onServer) return t.calendar.onServer;
    if (isOut) return seriesOnServer ? t.calendar.notYet : null;
    if (airing.hasHour && airing.at.difference(now) < _soon) return untilThen(airing.at, now);
    if (airing.isPremiere) return t.calendar.first;
    if (airing.isFinale) return t.calendar.last;
    return null;
  }

  String semantics(BuildContext context) => [
    airing.anime.title,
    episodesOf(airing),
    longDay(airing.day),
    if (airing.hasHour) clock.hour(context, airing.at),
    ?standing,
  ].join(', ');
}

/// The cover of an anime.
class AnimeCover extends StatelessWidget {
  const AnimeCover({super.key, required this.anime, this.faded = false, this.radius});

  final CalendarAnime anime;

  /// Over already, so what is to come stands out.
  final bool faded;
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius ?? tk.radiusSm),
      child: Stack(
        fit: StackFit.expand,
        children: [
          WantedPoster(entry: anime.toEntry(), url: anime.cover),
          IgnorePointer(
            child: AnimatedContainer(
              duration: tk.normal,
              color: tk.bg.withValues(alpha: faded ? 0.55 : 0),
            ),
          ),
        ],
      ),
    );
  }
}

class _Standing extends StatelessWidget {
  const _Standing({required this.view});

  final AiringView view;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final text = view.standing;
    if (text == null) return const SizedBox.shrink();
    final lit = view.onServer || !view.isOut;
    final color = lit ? tk.auroraLine.colors.last : tk.textMuted;
    return Row(
      mainAxisSize: .min,
      children: [
        if (view.onServer) ...[
          AppIcon(Symbols.check_circle_rounded, fill: 1, size: 14, color: color),
          const SizedBox(width: 4),
        ],
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: color,
              fontSize: 12.5,
              height: 1.4,
              fontWeight: lit ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ),
      ],
    );
  }
}

class _Facts extends StatelessWidget {
  const _Facts({required this.view});

  final AiringView view;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final airing = view.airing;
    final elsewhere = view.clock.elsewhere(context, airing);
    final muted = TextStyle(color: tk.textMuted, fontSize: 12.5, height: 1.4);
    final ink = tk.text.withValues(alpha: view.isOut && !view.onServer ? 0.66 : 1);
    return Column(
      crossAxisAlignment: .start,
      mainAxisSize: .min,
      children: [
        Text.rich(
          TextSpan(
            children: [
              if (airing.hasHour)
                TextSpan(
                  text: view.clock.hour(context, airing.at),
                  style: TextStyle(color: ink, fontSize: 14, fontWeight: FontWeight.w800),
                ),
              TextSpan(text: airing.hasHour ? '   ${episodesOf(airing)}' : episodesOf(airing)),
            ],
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: muted.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 2),
        Text(
          airing.anime.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: ink, fontSize: 14, height: 1.3, fontWeight: FontWeight.w600),
        ),
        if (elsewhere != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(elsewhere, maxLines: 1, overflow: TextOverflow.ellipsis, style: muted),
          ),
        _Standing(view: view),
      ],
    );
  }
}

/// An episode in a column of the week: the cover with the facts below.
class AiringPosterCard extends StatelessWidget {
  const AiringPosterCard({
    super.key,
    required this.view,
    this.focusNode,
    this.onNavigateLeft,
    this.onNavigateUp,
    this.onBack,
  });

  final AiringView view;
  final FocusNode? focusNode;
  final VoidCallback? onNavigateLeft;
  final VoidCallback? onNavigateUp;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return Column(
      crossAxisAlignment: .stretch,
      mainAxisSize: .min,
      children: [
        AspectRatio(
          aspectRatio: 2 / 3,
          child: FocusableWrapper(
            semanticLabel: view.semantics(context),
            focusNode: focusNode,
            borderRadius: tk.radiusSm,
            onSelect: view.onOpen,
            onNavigateLeft: onNavigateLeft,
            onNavigateUp: onNavigateUp,
            onBack: onBack,
            child: WantedHover(
              onTap: view.onOpen,
              child: AnimeCover(anime: view.airing.anime, faded: view.isOut && !view.onServer),
            ),
          ),
        ),
        const SizedBox(height: 10),
        ExcludeSemantics(child: _Facts(view: view)),
      ],
    );
  }
}

/// The same as a row, for narrow windows.
class AiringRow extends StatelessWidget {
  const AiringRow({super.key, required this.view, this.onNavigateLeft, this.onBack});

  final AiringView view;
  final VoidCallback? onNavigateLeft;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return FocusableWrapper(
      semanticLabel: view.semantics(context),
      borderRadius: tk.radiusMd,
      disableScale: true,
      onSelect: view.onOpen,
      onNavigateLeft: onNavigateLeft,
      onBack: onBack,
      child: WantedHover(
        onTap: view.onOpen,
        fill: true,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(
            children: [
              SizedBox(
                width: 68,
                height: 102,
                child: AnimeCover(anime: view.airing.anime, faded: view.isOut && !view.onServer),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: ExcludeSemantics(child: _Facts(view: view)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A cover with two lines under it and the button that puts the anime on the
/// calendar.
class FollowCard extends StatelessWidget {
  const FollowCard({
    super.key,
    required this.anime,
    required this.note,
    required this.semantics,
    required this.followed,
    required this.onOpen,
    required this.onFollow,
    this.onServer = false,
    this.onNavigateLeft,
    this.onNavigateUp,
    this.onBack,
  });

  final CalendarAnime anime;
  final String note;
  final String semantics;
  final bool followed;

  /// Null hides the button.
  final VoidCallback? onFollow;
  final VoidCallback onOpen;
  final bool onServer;
  final VoidCallback? onNavigateLeft;
  final VoidCallback? onNavigateUp;
  final VoidCallback? onBack;

  static double heightFor(BuildContext context, double width, {bool button = true}) =>
      width * 1.5 + 10 + MediaQuery.textScalerOf(context).scale(56) + (button ? 8 + 36 : 0);

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        Expanded(
          child: FocusableWrapper(
            semanticLabel: semantics,
            borderRadius: tk.radiusSm,
            onSelect: onOpen,
            onNavigateLeft: onNavigateLeft,
            onNavigateUp: onNavigateUp,
            onBack: onBack,
            child: WantedHover(
              onTap: onOpen,
              child: AnimeCover(anime: anime),
            ),
          ),
        ),
        const SizedBox(height: 10),
        ExcludeSemantics(
          child: SizedBox(
            height: MediaQuery.textScalerOf(context).scale(56),
            child: Column(
              crossAxisAlignment: .start,
              children: [
                Row(
                  children: [
                    if (onServer) ...[
                      Tooltip(
                        message: t.calendar.onServer,
                        child: AppIcon(
                          Symbols.check_circle_rounded,
                          fill: 1,
                          size: 14,
                          color: tk.auroraLine.colors.last,
                        ),
                      ),
                      const SizedBox(width: 4),
                    ],
                    Flexible(
                      child: Text(
                        note,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: tk.textMuted, fontSize: 12.5, height: 1.4, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
                Text(
                  anime.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: tk.text, fontSize: 13.5, height: 1.3, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ),
        if (onFollow case final follow?) ...[
          const SizedBox(height: 8),
          FocusableButton(
            onPressed: follow,
            onNavigateLeft: onNavigateLeft,
            onBack: onBack,
            child: Semantics(
              toggled: followed,
              child: TitlePill(
                expand: true,
                filled: !followed,
                icon: followed ? Symbols.check_rounded : Symbols.add_rounded,
                label: followed ? t.calendar.following : t.calendar.follow,
                onTap: follow,
              ),
            ),
          ),
        ],
      ],
    );
  }
}
