import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../focus/focusable_wrapper.dart';
import '../../i18n/strings.g.dart';
import '../../media/finish_line.dart';
import '../../media/viewing_pace.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../widgets/app_icon.dart';
import 'finish_line_labels.dart';
import 'season_line.dart';

/// Says on the page of a series when it will be finished, and lets whoever
/// wants to set the pace.
class FinishLinePanel extends StatefulWidget {
  const FinishLinePanel({
    super.key,
    required this.line,
    required this.onPace,
    this.focusNode,
    this.onNavigateUp,
    this.onNavigateDown,
  });

  final FinishLine line;

  /// Null takes the chosen pace back.
  final ValueChanged<ViewingPace?> onPace;

  /// Of the button that opens the choice.
  final FocusNode? focusNode;
  final VoidCallback? onNavigateUp;
  final VoidCallback? onNavigateDown;

  /// Whether [line] has anything to tell.
  static bool hasSomethingToSay(FinishLine line) => line.headline(clock.now()).isNotEmpty;

  @override
  State<FinishLinePanel> createState() => _FinishLinePanelState();
}

class _FinishLinePanelState extends State<FinishLinePanel> {
  static const _wideFrom = 760.0;
  static const _dayGap = 6.0;

  bool _choosing = false;
  final _moreFocus = FocusNode(debugLabel: 'finish_line_more');

  @override
  void dispose() {
    _moreFocus.dispose();
    super.dispose();
  }

  /// What the choice starts from: the pace they have by themselves.
  ViewingPace get _pace => widget.line.pace ?? ViewingPace(episodes: (widget.line.perDay ?? 1).round());

  void _set({int? episodes, Set<int>? weekdays}) =>
      widget.onPace(ViewingPace(episodes: episodes ?? _pace.episodes, weekdays: weekdays ?? _pace.weekdays));

  void _toggle() {
    setState(() => _choosing = !_choosing);
    // Without a pace of their own, what the choice starts from holds at once:
    // it is what they see, and it gives them the date they came for.
    if (_choosing && widget.line.origin == PaceOrigin.unknown) _set();
  }

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final line = widget.line;
    final now = clock.now();
    final still = MediaQuery.disableAnimationsOf(context);
    final choosing = _choosing && !line.isFinished;
    final showsLine = !line.isFinished && (choosing || line.pace != null || line.progress.isStarted);
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= _wideFrom;
        final muted = TextStyle(color: tk.textMuted, fontSize: 14, height: 1.4);
        final headline = line.headline(now);
        final left = line.left;
        final note = line.paceNote(now);
        final words = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Changing(
              text: headline,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
            ),
            if (headline != left) ...[const SizedBox(height: 3), Text(left, style: muted)],
          ],
        );
        final paceNote = note == null ? null : Text(note, style: muted, textAlign: wide ? TextAlign.end : null);
        final button = line.isFinished
            ? null
            : _PaceButton(
                label: line.pace == null ? t.finishLine.setPace : paceLabel(line.pace!),
                isOpen: choosing,
                focusNode: widget.focusNode,
                onNavigateUp: widget.onNavigateUp,
                onNavigateDown: choosing ? _moreFocus.requestFocus : widget.onNavigateDown,
                onPressed: _toggle,
              );
        return AnimatedSize(
          duration: still ? Duration.zero : tk.expressive,
          curve: Easing.emphasizedDecelerate,
          alignment: Alignment.topCenter,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (wide)
                Row(
                  children: [
                    Expanded(child: words),
                    const SizedBox(width: 24),
                    if (paceNote != null)
                      ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: constraints.maxWidth * 0.36),
                        child: paceNote,
                      ),
                    if (button != null) ...[const SizedBox(width: 16), button],
                  ],
                )
              else ...[
                words,
                if (button != null) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 12,
                    runSpacing: 8,
                    children: [?paceNote, button],
                  ),
                ],
              ],
              if (showsLine) ...[const SizedBox(height: 16), SeasonLine(line: line, today: viewingDay(now))],
              if (choosing) ...[const SizedBox(height: 20), _buildChoice(tk, constraints.maxWidth)],
            ],
          ),
        );
      },
    );
  }

  Widget _buildChoice(MonoTokens tk, double width) {
    final pace = _pace;
    // Larger where fingers use them, but the week stays in one row.
    final key = width >= _wideFrom ? 38.0 : ((width - 6 * _dayGap) / 7).floorToDouble().clamp(32.0, 42.0);
    final label = TextStyle(color: tk.textMuted, fontSize: 13, height: 1.3, fontWeight: FontWeight.w600);
    Widget group(String title, Widget child) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: label),
        const SizedBox(height: 8),
        child,
      ],
    );
    return Wrap(
      spacing: 44,
      runSpacing: 18,
      crossAxisAlignment: WrapCrossAlignment.end,
      children: [
        group(
          t.finishLine.episodesPerDay,
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _RoundKey(
                size: key,
                label: t.finishLine.fewer,
                onPressed: pace.episodes > 1 ? () => _set(episodes: pace.episodes - 1) : null,
                child: const AppIcon(Symbols.remove_rounded, size: 20),
              ),
              SizedBox(
                width: 48,
                child: Center(
                  child: _Changing(
                    text: '${pace.episodes}',
                    style: TextStyle(color: tk.text, fontSize: 18, height: 1.2, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              _RoundKey(
                size: key,
                focusNode: _moreFocus,
                label: t.finishLine.more,
                onPressed: pace.episodes < ViewingPace.mostEpisodes ? () => _set(episodes: pace.episodes + 1) : null,
                child: const AppIcon(Symbols.add_rounded, size: 20),
              ),
            ],
          ),
        ),
        group(
          t.finishLine.days,
          Wrap(
            spacing: _dayGap,
            children: [
              for (final (:weekday, :letter, :name) in weekdaysInOrder())
                _RoundKey(
                  size: key,
                  label: name,
                  isChosen: pace.weekdays.contains(weekday),
                  onPressed: () {
                    final days = {...pace.weekdays};
                    if (!days.remove(weekday)) days.add(weekday);
                    // The last one stays: no day at all is no pace.
                    if (days.isNotEmpty) _set(weekdays: days);
                  },
                  child: Text(letter),
                ),
            ],
          ),
        ),
        if (widget.line.pace != null)
          _TextKey(
            label: t.finishLine.usualPace,
            onPressed: () {
              widget.onPace(null);
              setState(() => _choosing = false);
              widget.focusNode?.requestFocus();
            },
          ),
      ],
    );
  }
}

/// Text that lets the old one go up and the new one come from below.
class _Changing extends StatelessWidget {
  const _Changing({required this.text, this.style});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: AnimatedSwitcher(
        duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : tokens(context).slow,
        switchInCurve: Easing.emphasizedDecelerate,
        switchOutCurve: Easing.emphasizedAccelerate,
        layoutBuilder: (current, previous) => Stack(
          alignment: Alignment.centerLeft,
          children: [
            // The words on their way out take no room.
            for (final child in previous) Positioned(left: 0, right: 0, child: ExcludeSemantics(child: child)),
            ?current,
          ],
        ),
        transitionBuilder: (child, animation) {
          final isLeaving = (child.key as ValueKey<String>).value != text;
          return FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween(begin: Offset(0, isLeaving ? -0.5 : 0.5), end: Offset.zero).animate(animation),
              child: child,
            ),
          );
        },
        child: Text(text, key: ValueKey(text), style: style),
      ),
    );
  }
}

class _PaceButton extends StatelessWidget {
  const _PaceButton({
    required this.label,
    required this.isOpen,
    required this.onPressed,
    this.focusNode,
    this.onNavigateUp,
    this.onNavigateDown,
  });

  final String label;
  final bool isOpen;
  final VoidCallback onPressed;
  final FocusNode? focusNode;
  final VoidCallback? onNavigateUp;
  final VoidCallback? onNavigateDown;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return FocusableWrapper(
      focusNode: focusNode,
      onSelect: onPressed,
      onNavigateUp: onNavigateUp,
      onNavigateDown: onNavigateDown,
      disableScale: true,
      borderRadius: 19,
      semanticLabel: label,
      child: _Pressable(
        onPressed: onPressed,
        builder: (lit) => AnimatedContainer(
          duration: tk.fast,
          height: 38,
          padding: const EdgeInsetsDirectional.only(start: 16, end: 10),
          decoration: BoxDecoration(
            color: tk.text.withValues(alpha: lit || isOpen ? 0.16 : 0.08),
            borderRadius: BorderRadius.circular(19),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: tk.text, fontSize: 14, height: 1.2, fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(width: 4),
              AnimatedRotation(
                turns: isOpen ? 0.5 : 0,
                duration: tk.normal,
                child: AppIcon(Symbols.keyboard_arrow_down_rounded, size: 20, color: tk.text),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A step of the pace, or a day of the week.
class _RoundKey extends StatelessWidget {
  const _RoundKey({
    required this.size,
    required this.label,
    required this.onPressed,
    required this.child,
    this.isChosen,
    this.focusNode,
  });

  final FocusNode? focusNode;
  final double size;
  final String label;
  final VoidCallback? onPressed;
  final Widget child;

  /// Null for a key that does something rather than being on or off.
  final bool? isChosen;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final chosen = isChosen ?? false;
    final ink = onPressed == null
        ? tk.text.withValues(alpha: 0.3)
        : chosen
        ? tk.onAurora
        : isChosen == null
        ? tk.text
        : tk.textMuted.withValues(alpha: tk.textMuted.a * 0.8);
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: FocusableWrapper(
        focusNode: focusNode,
        onSelect: onPressed,
        disableScale: true,
        borderRadius: size / 2,
        semanticLabel: label,
        checked: isChosen,
        child: _Pressable(
          onPressed: onPressed,
          builder: (lit) => AnimatedContainer(
            duration: tk.fast,
            width: size,
            height: size,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              gradient: chosen ? tk.aurora : null,
              // A day that is off is a letter alone.
              color: chosen
                  ? null
                  : tk.text.withValues(
                      alpha: lit
                          ? 0.16
                          : isChosen == null
                          ? 0.08
                          : 0,
                    ),
              shape: BoxShape.circle,
              border: chosen ? tk.auroraRim : null,
            ),
            child: IconTheme.merge(
              data: IconThemeData(color: ink),
              child: DefaultTextStyle.merge(
                style: TextStyle(color: ink, fontSize: 13.5, height: 1.2, fontWeight: FontWeight.w700),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TextKey extends StatelessWidget {
  const _TextKey({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return FocusableWrapper(
      onSelect: onPressed,
      disableScale: true,
      borderRadius: 19,
      semanticLabel: label,
      child: _Pressable(
        onPressed: onPressed,
        builder: (lit) => SizedBox(
          height: 38,
          child: Center(
            widthFactor: 1,
            child: Text(
              label,
              style: TextStyle(
                color: lit ? tk.text : tk.textMuted,
                fontSize: 14,
                height: 1.2,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Pressable extends StatefulWidget {
  const _Pressable({required this.onPressed, required this.builder});

  final VoidCallback? onPressed;
  final Widget Function(bool lit) builder;

  @override
  State<_Pressable> createState() => _PressableState();
}

class _PressableState extends State<_Pressable> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onPressed,
        child: widget.builder(_hovered && enabled),
      ),
    );
  }
}
