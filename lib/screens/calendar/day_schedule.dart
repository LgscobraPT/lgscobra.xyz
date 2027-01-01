import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../i18n/strings.g.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_motion.dart';
import '../../theme/mono_tokens.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/fitting_title_text.dart';
import 'airing_cards.dart';
import 'calendar_words.dart';

/// What a day has, by the hour: a line for each, and the one that was picked
/// large, with everything there is to know about it.
///
/// One is always large and they all keep their height, so that what is under
/// the mouse is still there once it has grown.
class DaySchedule extends StatelessWidget {
  const DaySchedule({
    super.key,
    required this.airings,
    required this.picked,
    required this.onPick,
    required this.titleSize,
    this.note,
    this.lit = false,
  });

  final List<AiringView> airings;
  final int picked;
  final ValueChanged<int> onPick;

  /// Of the letters of the one that is large.
  final double titleSize;

  /// Takes the place of what else is known about the one that is large.
  final String? note;

  /// The keys are on it.
  final bool lit;

  static const _line = 40.0;
  static const _inset = 16.0;

  static double _largeHeight(BuildContext context, double titleSize) =>
      titleSize * 1.08 * 2 + 10 + MediaQuery.textScalerOf(context).scale(48) + 14;

  static double heightFor(BuildContext context, int count, double titleSize) =>
      _largeHeight(context, titleSize) + (count - 1) * MediaQuery.textScalerOf(context).scale(_line);

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final line = MediaQuery.textScalerOf(context).scale(_line);
    final large = _largeHeight(context, titleSize);
    return SizedBox(
      height: heightFor(context, airings.length, titleSize),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // Tells where the keys are.
          AnimatedPositioned(
            duration: MonoMotion.shape(context),
            curve: MonoMotion.emphasized,
            left: 0,
            right: 0,
            top: picked * line,
            height: large,
            child: IgnorePointer(
              child: AnimatedOpacity(
                opacity: lit ? 1 : 0,
                duration: MonoMotion.fill(context),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: tk.text.withValues(alpha: 0.10),
                    border: tk.auroraRim,
                    borderRadius: BorderRadius.circular(tk.radiusMd),
                  ),
                ),
              ),
            ),
          ),
          for (final (index, view) in airings.indexed)
            AnimatedPositioned(
              key: ValueKey(view.airing.key),
              duration: MonoMotion.shape(context),
              curve: MonoMotion.emphasized,
              left: 0,
              right: 0,
              top: index * line + (index > picked ? large - line : 0),
              height: index == picked ? large : line,
              child: _Entry(
                view: view,
                large: index == picked,
                largeHeight: large,
                lineHeight: line,
                titleSize: titleSize,
                note: note,
                onPick: () => onPick(index),
              ),
            ),
        ],
      ),
    );
  }
}

class _Entry extends StatefulWidget {
  const _Entry({
    required this.view,
    required this.large,
    required this.largeHeight,
    required this.lineHeight,
    required this.titleSize,
    required this.note,
    required this.onPick,
  });

  final AiringView view;
  final bool large;
  final double largeHeight;
  final double lineHeight;
  final double titleSize;
  final String? note;
  final VoidCallback onPick;

  @override
  State<_Entry> createState() => _EntryState();
}

class _EntryState extends State<_Entry> {
  /// A mouse that only passes by changes nothing.
  static const _stay = Duration(milliseconds: 70);

  Timer? _staying;

  @override
  void dispose() {
    _staying?.cancel();
    super.dispose();
  }

  void _entered(_) {
    if (!widget.large) _staying = Timer(_stay, widget.onPick);
  }

  @override
  Widget build(BuildContext context) {
    final view = widget.view;
    final large = widget.large;
    final change = MonoMotion.fill(context);
    Widget part(bool shown, double height, Alignment alignment, Widget child) => Positioned(
      left: DaySchedule._inset,
      right: DaySchedule._inset,
      top: alignment == Alignment.topLeft ? 0 : null,
      bottom: alignment == Alignment.topLeft ? null : 0,
      height: height,
      child: AnimatedOpacity(opacity: shown ? 1 : 0, duration: change, child: child),
    );
    return Semantics(
      button: true,
      selected: large,
      label: view.semantics(context),
      onTap: view.onOpen,
      excludeSemantics: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: _entered,
        onExit: (_) => _staying?.cancel(),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: large ? view.onOpen : widget.onPick,
          child: ClipRect(
            child: Stack(
              children: [
                part(!large, widget.lineHeight, Alignment.topLeft, _Line(view: view)),
                part(
                  large,
                  widget.largeHeight,
                  Alignment.bottomLeft,
                  _Large(view: view, titleSize: widget.titleSize, note: widget.note),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.view});

  final AiringView view;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final ink = tk.text.withValues(alpha: 0.72);
    final airing = view.airing;
    return Row(
      children: [
        if (airing.hasHour)
          ConstrainedBox(
            constraints: BoxConstraints(minWidth: MediaQuery.textScalerOf(context).scale(56)),
            child: Text(
              view.clock.hour(context, airing.at),
              maxLines: 1,
              style: TextStyle(color: ink, fontSize: 15, fontWeight: FontWeight.w800),
            ),
          ),
        Flexible(
          child: Text(
            airing.anime.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: ink, fontSize: 15, fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(width: 10),
        Text(
          episodesInShort(airing),
          maxLines: 1,
          style: TextStyle(color: tk.textMuted, fontSize: 13.5, fontWeight: FontWeight.w600),
        ),
        if (view.onServer) ...[
          const SizedBox(width: 8),
          AppIcon(Symbols.check_circle_rounded, fill: 1, size: 15, color: tk.auroraLine.colors.last),
        ],
      ],
    );
  }
}

class _Large extends StatelessWidget {
  const _Large({required this.view, required this.titleSize, required this.note});

  final AiringView view;
  final double titleSize;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final airing = view.airing;
    final standing = view.standing;
    final lit = view.onServer || !view.isOut;
    final more = note ?? view.clock.elsewhere(context, airing);
    final soft = TextStyle(color: tk.text.withValues(alpha: 0.7), fontSize: 15, height: 1.45);
    return Column(
      crossAxisAlignment: .start,
      children: [
        Expanded(
          child: FittingTitleText(
            airing.anime.title,
            alignment: Alignment.bottomLeft,
            style: TextStyle(
              color: tk.text,
              fontSize: titleSize,
              height: 1.06,
              fontWeight: FontWeight.w800,
              letterSpacing: -titleSize * 0.026,
            ),
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: MediaQuery.textScalerOf(context).scale(48),
          child: Column(
            crossAxisAlignment: .start,
            children: [
              Row(
                children: [
                  if (airing.hasHour) ...[
                    Text(
                      view.clock.hour(context, airing.at),
                      maxLines: 1,
                      style: soft.copyWith(color: tk.text, fontSize: 16, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Text(
                    episodesOf(airing),
                    maxLines: 1,
                    style: soft.copyWith(color: tk.text, fontWeight: FontWeight.w600),
                  ),
                  if (standing != null) ...[
                    const SizedBox(width: 12),
                    if (view.onServer) ...[
                      AppIcon(Symbols.check_circle_rounded, fill: 1, size: 16, color: tk.auroraLine.colors.last),
                      const SizedBox(width: 5),
                    ],
                    Flexible(
                      child: Text(
                        standing,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: lit
                            ? soft.copyWith(color: tk.auroraLine.colors.last, fontWeight: FontWeight.w700)
                            : soft,
                      ),
                    ),
                  ],
                ],
              ),
              if (more != null)
                Flexible(
                  child: Text(more, maxLines: 1, overflow: TextOverflow.ellipsis, style: soft),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
      ],
    );
  }
}

/// The lines under the picture of a day that is closed.
class DayBrief extends StatelessWidget {
  const DayBrief({super.key, required this.airings, required this.picked, this.note, this.titleLines = 3});

  final List<AiringView> airings;
  final int picked;
  final String? note;
  final int titleLines;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final view = airings[picked];
    final ink = tk.text.withValues(alpha: view.isOut ? 0.72 : 1);
    final muted = TextStyle(
      color: tk.text.withValues(alpha: 0.6),
      fontSize: 13,
      height: 1.4,
      fontWeight: FontWeight.w600,
    );
    final more = note ?? (airings.length > 1 ? t.calendar.more(n: airings.length - 1) : null);
    return Column(
      crossAxisAlignment: .start,
      mainAxisSize: .min,
      children: [
        Text(
          view.airing.hasHour ? view.clock.hour(context, view.airing.at) : episodesInShort(view.airing),
          maxLines: 1,
          style: TextStyle(color: ink, fontSize: 15, height: 1.4, fontWeight: FontWeight.w800),
        ),
        Text(
          view.airing.anime.title,
          maxLines: titleLines,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: ink, fontSize: 14, height: 1.28, fontWeight: FontWeight.w600),
        ),
        if (more != null)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(more, maxLines: 1, overflow: TextOverflow.ellipsis, style: muted),
          ),
      ],
    );
  }
}
