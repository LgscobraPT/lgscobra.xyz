import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../focus/focusable_wrapper.dart';
import '../../focus/input_mode_tracker.dart';
import '../../i18n/strings.g.dart';
import '../../media/media_item.dart';
import '../../media/media_server_client.dart';
import '../../people/people.dart';
import '../../people/people_board.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/home_stage.dart';
import '../../widgets/optimized_media_image.dart';
import '../../utils/media_image_helper.dart';
import 'person_face.dart';
import 'person_status.dart';

/// A wide picture of [title]: for an episode one of its series, which gives
/// nothing away.
String? stillFor(MediaItem title) =>
    title.heroArtCandidates(containerAspectRatio: 16 / 9).firstOrNull ?? title.grandparentThumbPath ?? title.thumbPath;

/// Something to press that lights up under the mouse and in focus.
class LitTile extends StatefulWidget {
  const LitTile({
    super.key,
    required this.label,
    required this.onTap,
    required this.builder,
    this.radius = 14,
    this.focusNode,
    this.autofocus = false,
    this.drawsFocus = false,
  });

  final String label;
  final VoidCallback onTap;
  final Widget Function(BuildContext context, bool lit) builder;
  final double radius;
  final FocusNode? focusNode;
  final bool autofocus;

  /// The child shows by itself that the keyboard is on it.
  final bool drawsFocus;

  @override
  State<LitTile> createState() => _LitTileState();
}

class _LitTileState extends State<LitTile> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) => FocusableWrapper(
    focusNode: widget.focusNode,
    autofocus: widget.autofocus,
    onSelect: widget.onTap,
    onFocusChange: (focused) => setState(() => _focused = focused),
    borderRadius: widget.radius,
    semanticLabel: widget.label,
    descendantsAreFocusable: false,
    disableScale: true,
    delegateFocusBorder: widget.drawsFocus,
    child: MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: widget.builder(context, _hovered || (_focused && InputModeTracker.isKeyboardMode(context))),
      ),
    ),
  );
}

/// A still with a line along its lower edge that says how far someone is.
class StillWithProgress extends StatelessWidget {
  const StillWithProgress({
    super.key,
    required this.title,
    required this.client,
    required this.width,
    this.progress,
    this.muted = false,
    this.lit = false,
    this.radius = 14,
  });

  final MediaItem? title;
  final MediaServerClient? client;
  final double width;
  final double? progress;
  final bool muted;
  final bool lit;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final height = width * 9 / 16;
    final path = title == null ? null : stillFor(title!);
    return AnimatedContainer(
      duration: tk.normal,
      width: width,
      height: height,
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: tk.text.withValues(alpha: lit ? 0.6 : 0.10), width: 1.5),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (path == null)
              ColoredBox(
                color: tk.text.withValues(alpha: 0.06),
                child: Center(
                  child: AppIcon(Symbols.movie_rounded, size: height * 0.3, color: tk.text.withValues(alpha: 0.35)),
                ),
              )
            else
              OptimizedMediaImage(
                client: client,
                imagePath: path,
                width: width,
                height: height,
                alignment: kBackdropFocus,
                imageType: ImageType.art,
              ),
            if (progress case final progress?)
              Align(
                alignment: Alignment.bottomCenter,
                child: ProgressLine(value: progress, muted: muted, height: 4, square: true),
              ),
          ],
        ),
      ),
    );
  }
}

class ProgressLine extends StatelessWidget {
  const ProgressLine({super.key, required this.value, this.muted = false, this.height = 3, this.square = false});

  final double value;
  final bool muted;
  final double height;
  final bool square;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(square ? 0 : height / 2),
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: square ? Colors.black.withValues(alpha: 0.55) : tk.text.withValues(alpha: 0.14)),
            AnimatedFractionallySizedBox(
              duration: const Duration(milliseconds: 600),
              curve: Curves.easeOutCubic,
              alignment: AlignmentDirectional.centerStart,
              widthFactor: value.clamp(0, 1),
              child: DecoratedBox(
                decoration: muted
                    ? BoxDecoration(color: tk.text.withValues(alpha: 0.5))
                    : BoxDecoration(gradient: tk.auroraLine),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Someone who is watching right now, under a picture of what.
class WatchingCard extends StatelessWidget {
  const WatchingCard({
    super.key,
    required this.person,
    required this.board,
    required this.client,
    required this.width,
    required this.onTap,
    this.autofocus = false,
  });

  final Person person;
  final PeopleBoard board;
  final MediaServerClient? client;
  final double width;
  final VoidCallback onTap;
  final bool autofocus;

  static const double _face = 46;

  /// Of the whole card, for the rows that have to know.
  static double heightFor(BuildContext context, double width) =>
      width * 9 / 16 + 12 + MediaQuery.textScalerOf(context).scale(62);

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final now = person.now;
    final title = board.titleOf(now?.itemId);
    final what = title == null ? t.people.watchingSomething : titleInShort(title);
    final left = now == null ? null : timeLeftOf(now, board);
    return LitTile(
      label: [person.name, what, ?left].join(', '),
      autofocus: autofocus,
      onTap: onTap,
      builder: (context, lit) => SizedBox(
        width: width,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            StillWithProgress(
              title: title,
              client: client,
              width: width,
              progress: progressOf(person, board),
              muted: now?.isPaused ?? false,
              lit: lit,
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PersonFace(person: person, size: _face),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _line(person.name, TextStyle(color: tk.text, fontSize: 15.5, fontWeight: FontWeight.w700)),
                      _line(what, TextStyle(color: tk.text.withValues(alpha: 0.82), fontSize: 13.5)),
                      if (left != null) _line(left, TextStyle(color: tk.textMuted, fontSize: 13)),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

Widget _line(String text, TextStyle style) =>
    Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: style.copyWith(height: 1.32));

/// Someone in the list of everyone: who they are and what they did last.
class PersonRow extends StatelessWidget {
  const PersonRow({
    super.key,
    required this.person,
    required this.board,
    required this.client,
    required this.onTap,
    this.focusNode,
    this.autofocus = false,
  });

  final Person person;
  final PeopleBoard board;
  final MediaServerClient? client;
  final VoidCallback onTap;
  final FocusNode? focusNode;
  final bool autofocus;

  static const double height = 84;
  static const double _still = 86;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final status = statusOf(person, board);
    final hidden = person.isPrivate && !person.isMe;
    final title = hidden ? null : board.titleOf(person.now?.itemId ?? person.latest?.itemId);
    final beside = person.isMe
        ? t.people.you
        : person.account == null
        ? null
        : t.people.onAccount(name: person.account!);
    return LitTile(
      label: [person.name, ?beside, status].join(', '),
      focusNode: focusNode,
      autofocus: autofocus,
      radius: 18,
      onTap: onTap,
      builder: (context, lit) => AnimatedContainer(
        duration: tk.normal,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: tk.text.withValues(alpha: lit ? 0.10 : 0.045),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: tk.text.withValues(alpha: lit ? 0.20 : 0.06)),
        ),
        child: Row(
          children: [
            PersonFace(person: person, size: 56, progress: progressOf(person, board)),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: person.name),
                        if (beside != null)
                          TextSpan(
                            text: '  $beside',
                            style: TextStyle(color: tk.textMuted, fontSize: 12.5, fontWeight: FontWeight.w500),
                          ),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: tk.text, fontSize: 15.5, height: 1.3, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      if (hidden) ...[
                        AppIcon(Symbols.lock_rounded, fill: 1, size: 14, color: tk.textMuted),
                        const SizedBox(width: 5),
                      ],
                      Expanded(
                        child: Text(
                          status,
                          maxLines: title == null ? 1 : 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: tk.textMuted, fontSize: 13, height: 1.3),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (title != null) ...[
              const SizedBox(width: 12),
              StillWithProgress(title: title, client: client, width: _still, radius: 9),
            ],
          ],
        ),
      ),
    );
  }
}
