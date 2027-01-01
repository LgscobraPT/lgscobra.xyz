import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../theme/aurora.dart';
import '../../../theme/mono_tokens.dart';
import '../../app_icon.dart';
import '../../growing_card.dart';
import '../widgets/media_selector_thumbnail.dart';

/// Space around the content of a card, and between its tiles.
const double playerCardPadding = 16;
const double playerCardGap = 10;

const double _tileRadius = 20;

/// The fill of what is on, or chosen, and its edge.
BoxDecoration _chosen(MonoTokens tk, double radius) =>
    BoxDecoration(borderRadius: BorderRadius.circular(radius), gradient: tk.aurora);

BoxDecoration _chosenEdge(MonoTokens tk, double radius, {required bool lit}) => BoxDecoration(
  borderRadius: BorderRadius.circular(radius),
  color: tk.onAurora.withValues(alpha: lit ? 0.08 : 0),
  border: tk.auroraRim,
);

/// A surface that is lifted off the card, or filled while [chosen].
class _Surface extends StatelessWidget {
  const _Surface({
    required this.chosen,
    required this.lit,
    required this.radius,
    required this.child,
    this.padding = EdgeInsets.zero,
    this.rest = 0.055,
  });

  final bool chosen;
  final bool lit;
  final double radius;
  final EdgeInsets padding;

  /// How much it stands out while nobody touches it.
  final double rest;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return AnimatedContainer(
      duration: tk.normal,
      padding: padding,
      decoration: chosen
          ? _chosen(tk, radius)
          : BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              color: tk.text.withValues(alpha: lit ? rest + 0.065 : rest),
            ),
      foregroundDecoration: chosen
          ? _chosenEdge(tk, radius, lit: lit)
          : BoxDecoration(borderRadius: BorderRadius.circular(radius)),
      child: child,
    );
  }
}

/// A row of choices of which one is taken: the tabs of a card, or a setting
/// with few values.
class PlayerCardChoice<T> extends StatelessWidget {
  const PlayerCardChoice({
    super.key,
    required this.values,
    required this.selected,
    required this.label,
    required this.onChanged,
    this.icon,
    this.meaning,
    this.fill = true,
    this.height = 38,
  });

  final List<T> values;
  final T? selected;
  final String Function(T value) label;

  /// Read aloud where [label] alone would not say enough.
  final String Function(T value)? meaning;
  final IconData Function(T value)? icon;
  final ValueChanged<T> onChanged;

  /// Whether the choices share the whole width, each as wide as the others.
  final bool fill;
  final double height;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    Widget choice(T value) {
      final chosen = value == selected;
      return CardPressable(
        label: meaning?.call(value) ?? label(value),
        checked: chosen,
        radius: height / 2,
        onTap: () => onChanged(value),
        builder: (context, lit) {
          final ink = chosen
              ? tk.onAurora
              : lit
              ? tk.text
              : tk.textMuted;
          return _Surface(
            chosen: chosen,
            lit: lit,
            radius: height / 2,
            rest: 0,
            padding: EdgeInsets.symmetric(horizontal: fill ? 4 : 16),
            child: SizedBox(
              height: height,
              child: Center(
                widthFactor: fill ? null : 1,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (icon case final icon?) ...[
                        AppIcon(icon(value), size: 18, color: ink),
                        const SizedBox(width: 7),
                      ],
                      Text(
                        label(value),
                        maxLines: 1,
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: ink),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      );
    }

    return Row(
      mainAxisSize: fill ? MainAxisSize.max : MainAxisSize.min,
      children: [for (final value in values) fill ? Expanded(child: choice(value)) : Flexible(child: choice(value))],
    );
  }
}

/// One thing on a page of settings.
///
/// With [on] it is a switch that lights up; with [opensPage] it leads further;
/// otherwise it acts on the spot.
class PlayerCardTile extends StatelessWidget {
  const PlayerCardTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.value,
    this.on,
    this.changed = false,
    this.opensPage = false,
    this.turn = 0,
    this.below,
  });

  final IconData icon;
  final String label;
  final String? value;
  final bool? on;

  /// Marks a [value] that is not the usual one.
  final bool changed;
  final bool opensPage;

  /// How far the icon turns when pointed at, see [LivelyIcon].
  final double turn;
  final VoidCallback? onTap;

  /// Under the name and the value, as wide as the tile.
  final Widget? below;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final chosen = on ?? false;
    final value = this.value;
    final below = this.below;
    return CardPressable(
      label: label,
      value: value,
      checked: on,
      radius: _tileRadius,
      onTap: onTap,
      builder: (context, lit) {
        final ink = chosen ? tk.onAurora : tk.text;
        final row = ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 40),
          child: Row(
            children: [
              LivelyIcon(icon, lit: lit, turn: turn, size: 22, color: chosen || changed ? tk.accent : ink),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, height: 1.2, fontWeight: FontWeight.w600, color: ink),
                    ),
                    if (value != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        value,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.2,
                          color: chosen
                              ? tk.onAurora.withValues(alpha: 0.7)
                              : changed
                              ? tk.text
                              : tk.textMuted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (opensPage) AppIcon(Symbols.chevron_right_rounded, size: 20, color: lit ? tk.text : tk.textMuted),
            ],
          ),
        );
        return _Surface(
          chosen: chosen,
          lit: lit,
          radius: _tileRadius,
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          child: below == null ? row : Column(mainAxisSize: MainAxisSize.min, children: [row, below]),
        );
      },
    );
  }
}

/// A setting that is changed right on the page, by the [child] below its name.
class PlayerCardBlock extends StatelessWidget {
  const PlayerCardBlock({super.key, required this.icon, required this.label, required this.child, this.trailing});

  final IconData icon;
  final String label;
  final Widget? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(_tileRadius),
        color: tk.text.withValues(alpha: 0.055),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 46,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 8, 0),
              child: Row(
                children: [
                  AppIcon(icon, size: 22, color: tk.text),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: tk.text),
                    ),
                  ),
                  ?trailing,
                ],
              ),
            ),
          ),
          Padding(padding: const EdgeInsets.fromLTRB(6, 2, 6, 8), child: child),
        ],
      ),
    );
  }
}

/// A small line to press, for what comes second.
class PlayerCardLink extends StatelessWidget {
  const PlayerCardLink({super.key, required this.label, required this.icon, required this.onTap});

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return CardPressable(
      label: label,
      radius: 16,
      onTap: onTap,
      builder: (context, lit) {
        final ink = lit ? tk.text : tk.textMuted;
        return Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: ink),
              ),
              const SizedBox(width: 2),
              AppIcon(icon, size: 18, color: ink),
            ],
          ),
        );
      },
    );
  }
}

/// Less, the value, more. Pressing the value puts the usual one back.
class PlayerCardStepper extends StatelessWidget {
  const PlayerCardStepper({
    super.key,
    required this.label,
    required this.value,
    required this.onLess,
    required this.onMore,
    required this.onReset,
    this.lessIcon = Symbols.remove_rounded,
    this.moreIcon = Symbols.add_rounded,
  });

  /// What is stepped, read aloud with the buttons.
  final String label;
  final String value;

  /// Null at the end of the range.
  final VoidCallback? onLess;
  final VoidCallback? onMore;

  /// Null while the usual value stands.
  final VoidCallback? onReset;
  final IconData lessIcon;
  final IconData moreIcon;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    Widget step(IconData icon, String sign, VoidCallback? onTap) => CardPressable(
      label: '$label $sign',
      radius: 18,
      onTap: onTap,
      builder: (context, lit) => AnimatedContainer(
        duration: tk.fast,
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: tk.text.withValues(alpha: lit ? 0.18 : 0.09),
        ),
        child: AppIcon(icon, size: 20, color: tk.text.withValues(alpha: onTap == null ? 0.3 : 1)),
      ),
    );
    return Row(
      children: [
        step(lessIcon, '-', onLess),
        Expanded(
          child: CardPressable(
            label: label,
            value: value,
            radius: 18,
            onTap: onReset,
            builder: (context, lit) => SizedBox(
              height: 36,
              child: Center(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        value,
                        maxLines: 1,
                        overflow: TextOverflow.fade,
                        softWrap: false,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: tk.text,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    if (onReset != null) ...[
                      const SizedBox(width: 4),
                      AppIcon(Symbols.restart_alt_rounded, size: 16, color: lit ? tk.text : tk.textMuted),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
        step(moreIcon, '+', onMore),
      ],
    );
  }
}

/// Lays tiles out two by two. One that stands alone takes the whole width.
class PlayerCardGrid extends StatelessWidget {
  const PlayerCardGrid({super.key, required this.children});

  /// Wrap a child in [PlayerCardWide] to give it a line of its own.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final lines = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      final first = children[i];
      final next = i + 1 < children.length ? children[i + 1] : null;
      if (lines.isNotEmpty) lines.add(const SizedBox(height: playerCardGap));
      if (first is PlayerCardWide || next == null || next is PlayerCardWide) {
        lines.add(first);
        continue;
      }
      i++;
      lines.add(
        // As tall as each other when a name takes a second line.
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: first),
              const SizedBox(width: playerCardGap),
              Expanded(child: next),
            ],
          ),
        ),
      );
    }
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: lines);
  }
}

class PlayerCardWide extends StatelessWidget {
  const PlayerCardWide({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// One of a list of which one is taken.
class PlayerCardOption extends StatelessWidget {
  const PlayerCardOption({
    super.key,
    required this.label,
    required this.onTap,
    this.detail,
    this.note,
    this.icon,
    this.leading,
    this.trailing,
    this.selected = false,
    this.badge,
    this.onHold,
  });

  final String label;

  /// A second line under [label], in small.
  final String? detail;

  /// A few words at the end of the line.
  final String? note;
  final IconData? icon;
  final Widget? leading;
  final Widget? trailing;
  final bool selected;

  /// Takes the place of the tick, where more than one can be taken.
  final String? badge;
  final VoidCallback? onTap;
  final VoidCallback? onHold;

  static const double _radius = 16;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final detail = this.detail;
    final note = this.note;
    final badge = this.badge;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: CardPressable(
        label: label,
        value: [?detail, ?note].join(', '),
        checked: selected || badge != null,
        radius: _radius,
        onTap: onTap,
        onHold: onHold,
        builder: (context, lit) {
          final ink = (selected ? tk.onAurora : tk.text).withValues(alpha: onTap == null ? 0.4 : 1);
          final small = selected ? tk.onAurora.withValues(alpha: 0.7) : tk.textMuted;
          return _Surface(
            chosen: selected,
            lit: lit,
            radius: _radius,
            rest: 0,
            padding: leading == null ? const EdgeInsets.fromLTRB(14, 9, 12, 9) : const EdgeInsets.fromLTRB(8, 8, 12, 8),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 26),
              child: Row(
                children: [
                  if (leading case final leading?) ...[
                    leading,
                    const SizedBox(width: 14),
                  ] else if (icon case final icon?) ...[
                    AppIcon(icon, size: 20, color: selected ? tk.accent : tk.textMuted),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          maxLines: leading == null ? 1 : 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 14.5, height: 1.25, fontWeight: FontWeight.w600, color: ink),
                        ),
                        if (detail != null && detail.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            detail,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12.5, height: 1.25, color: small),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (note != null && note.isNotEmpty) ...[
                    const SizedBox(width: 10),
                    Text(note, style: TextStyle(fontSize: 12.5, color: small)),
                  ],
                  if (badge != null || selected) ...[const SizedBox(width: 10), _Tick(badge: badge)],
                  ?trailing,
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// A still from a film, at the start of a [PlayerCardOption].
class PlayerCardPicture extends StatelessWidget {
  const PlayerCardPicture({super.key, required this.thumbnail, this.progress});

  static const double width = 128;
  static const double height = 72;

  final Widget thumbnail;

  /// How much of it has been watched, from 0 to 1, drawn along its foot.
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final progress = this.progress;
    final picture = MediaSelectorThumbnail(
      width: width,
      height: height,
      radius: 10,
      thumbnail: thumbnail,
      // The row it stands in shows which one is taken.
      isCurrent: false,
      borderColor: tk.accent,
    );
    if (progress == null) return picture;
    return Stack(
      children: [
        picture,
        PositionedDirectional(
          start: 8,
          end: 8,
          bottom: 7,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              value: progress.clamp(0, 1),
              minHeight: 3,
              color: tk.accent,
              backgroundColor: Colors.white30,
            ),
          ),
        ),
      ],
    );
  }
}

/// Stands in for a picture that could not be loaded.
class PlayerCardPictureMissing extends StatelessWidget {
  const PlayerCardPictureMissing({super.key});

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return ColoredBox(
      color: tk.text.withValues(alpha: 0.06),
      child: Center(child: AppIcon(Symbols.movie_rounded, size: 26, color: tk.textMuted)),
    );
  }
}

/// The small mark of the colour of the theme on what is taken.
class _Tick extends StatelessWidget {
  const _Tick({this.badge});

  final String? badge;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return Container(
      width: 20,
      height: 20,
      alignment: Alignment.center,
      decoration: BoxDecoration(shape: BoxShape.circle, color: tk.auroraMark),
      child: badge == null
          ? AppIcon(Symbols.check_rounded, size: 14, color: tk.onAurora)
          : Text(
              badge!,
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: tk.onAurora),
            ),
    );
  }
}

/// The name of a part of a card.
class PlayerCardLabel extends StatelessWidget {
  const PlayerCardLabel(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        heightFactor: 1,
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: tokens(context).textMuted),
        ),
      ),
    );
  }
}

/// Words in place of a list with nothing on it.
class PlayerCardNotice extends StatelessWidget {
  const PlayerCardNotice(this.text, {super.key}) : waiting = false;
  const PlayerCardNotice.waiting({super.key}) : text = null, waiting = true;

  final String? text;
  final bool waiting;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 28, 24, 40),
      child: Center(
        heightFactor: 1,
        child: waiting
            ? const CircularProgressIndicator()
            : Text(
                text!,
                textAlign: TextAlign.center,
                style: TextStyle(color: tokens(context).textMuted),
              ),
      ),
    );
  }
}

/// Two lists that belong together: side by side where the card is wide, else
/// one at a time behind tabs.
class PlayerCardPair extends StatefulWidget {
  const PlayerCardPair({
    super.key,
    required this.startLabel,
    required this.endLabel,
    required this.start,
    required this.end,
    this.endFirst = false,
  });

  final String startLabel;
  final String endLabel;
  final Widget start;
  final Widget end;

  /// Whether [end] is the one that shows first where only one fits.
  final bool endFirst;

  static const double _sideBySide = 520;

  @override
  State<PlayerCardPair> createState() => _PlayerCardPairState();
}

class _PlayerCardPairState extends State<PlayerCardPair> {
  late bool _atEnd = widget.endFirst;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < PlayerCardPair._sideBySide) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(playerCardPadding, 0, playerCardPadding, 8),
                child: PlayerCardChoice<bool>(
                  values: widget.endFirst ? const [true, false] : const [false, true],
                  selected: _atEnd,
                  label: (atEnd) => atEnd ? widget.endLabel : widget.startLabel,
                  onChanged: (atEnd) => setState(() => _atEnd = atEnd),
                ),
              ),
              Flexible(
                child: KeyedSubtree(key: ValueKey(_atEnd), child: _atEnd ? widget.end : widget.start),
              ),
            ],
          );
        }
        Widget column(String label, Widget list) => Expanded(
          child: FocusTraversalGroup(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: PlayerCardLabel(label)),
                Flexible(child: list),
              ],
            ),
          ),
        );
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [column(widget.startLabel, widget.start), column(widget.endLabel, widget.end)],
        );
      },
    );
  }
}

/// Lets a page come in from the side it lies on.
class PlayerCardTurn extends StatelessWidget {
  const PlayerCardTurn({super.key, required this.from, required this.child});

  /// 1 for a page further in, -1 for the one gone back to, 0 for none.
  final double from;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (from == 0 || MediaQuery.disableAnimationsOf(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 1, end: 0),
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      child: child,
      builder: (context, away, child) => Opacity(
        opacity: 1 - away,
        child: Transform.translate(offset: Offset(28 * from * away, 0), child: child),
      ),
    );
  }
}
