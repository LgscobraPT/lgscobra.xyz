import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:openwatchparty/openwatchparty.dart' as owp;
import 'package:provider/provider.dart';

import '../../focus/focusable_wrapper.dart';
import '../../i18n/strings.g.dart';
import '../../media/ids.dart';
import '../../media/media_item.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/initials_palette.dart';
import '../../utils/media_image_helper.dart';
import '../../utils/provider_extensions.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/optimized_media_image.dart';
import '../providers/watch_together_provider.dart';
import '../services/movie_night.dart';
import '../services/tonight_titles.dart';
import 'cinema_screen.dart';

/// The vote while it runs: how far it is, what can be done, and the ballot.
class VoteBoard extends StatelessWidget {
  const VoteBoard({super.key, required this.progress, required this.share, required this.actions, this.note});

  final String progress;

  /// Of the room, how many have voted, from 0 to 1.
  final double share;
  final String? note;
  final Widget actions;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final inset = stageInset(width);
        final radius = BorderRadius.circular(width < 560 ? 20 : 26);
        return Container(
          padding: EdgeInsets.all(inset),
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(color: tk.text.withValues(alpha: 0.12)),
            gradient: LinearGradient(
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
              colors: [Color.lerp(tk.auroraColors[0], tk.surface, 0.25)!, tk.surface],
              stops: const [0, 0.6],
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Flexible(
                    child: StageLabel(
                      text: t.watchTogether.vote.label,
                      icon: const AppIcon(Symbols.how_to_vote_rounded, fill: 1, size: 16),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    progress,
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: tk.textMuted),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(t.watchTogether.vote.title, style: stageTitleStyle(tk, width * 0.8)),
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: share.clamp(0.0, 1.0)),
                  duration: tk.slow,
                  curve: Curves.easeOut,
                  builder: (context, value, _) => SizedBox(
                    height: 5,
                    child: ColoredBox(
                      color: tk.text.withValues(alpha: 0.10),
                      child: FractionallySizedBox(
                        alignment: Alignment.centerLeft,
                        widthFactor: value,
                        child: DecoratedBox(decoration: BoxDecoration(gradient: tk.auroraLine)),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              if (note case final note?) ...[
                Text(note, style: TextStyle(fontSize: 13.5, height: 1.4, color: tk.textMuted)),
                const SizedBox(height: 12),
              ],
              actions,
              const SizedBox(height: 20),
              const VoteBallot(),
            ],
          ),
        );
      },
    );
  }
}

/// The titles the room votes on, as posters. Pressing one gives or takes back
/// this user's vote; the faces on it are the people who voted for it.
class VoteBallot extends StatelessWidget {
  const VoteBallot({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<WatchTogetherProvider>();
    final vote = provider.movieNight;
    final ballot = vote.ballot;
    if (ballot.isEmpty) return const SizedBox.shrink();
    final leaders = {for (final title in MovieNight.leadersOf(ballot)) title.itemId};
    final winner = vote.winner?.itemId;
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 560;
        final spacing = compact ? 12.0 : 16.0;
        final fits = ((constraints.maxWidth + spacing) / (compact ? 100 : 132)).floor().clamp(2, 8);
        // A row of posters leaves the window room for what is around it.
        final widest = (MediaQuery.sizeOf(context).height * 0.26).clamp(96.0, 260.0);
        final fewest = ((constraints.maxWidth + spacing) / (widest + spacing)).ceil();
        final perRow = math.max(fewest, math.min(fits, ballot.length));
        final width = math.min(widest, (constraints.maxWidth - spacing * (perRow - 1)) / perRow);
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final title in ballot)
              SizedBox(
                key: ValueKey(title.itemId),
                width: width,
                child: _Candidate(
                  title: title,
                  people: provider.participants,
                  mine: vote.votedFor(title),
                  leads: winner == null ? leaders.contains(title.itemId) : winner == title.itemId,
                  narrow: width < 115,
                  dimmed: winner != null && winner != title.itemId,
                  onVote: vote.isOpen ? () => vote.toggleVote(title) : null,
                  onWithdraw: vote.isOpen && vote.suggested(title) ? () => vote.withdraw(title) : null,
                ),
              ),
          ],
        );
      },
    );
  }
}

class _Candidate extends StatefulWidget {
  const _Candidate({
    required this.title,
    required this.people,
    required this.mine,
    required this.leads,
    required this.dimmed,
    required this.narrow,
    required this.onVote,
    required this.onWithdraw,
  });

  final VoteTitle title;
  final List<owp.Participant> people;

  /// This user voted for it.
  final bool mine;
  final bool leads;
  final bool dimmed;

  /// Too narrow for more than the name of who suggested it.
  final bool narrow;
  final VoidCallback? onVote;
  final VoidCallback? onWithdraw;

  @override
  State<_Candidate> createState() => _CandidateState();
}

class _CandidateState extends State<_Candidate> {
  bool _hovered = false;

  String? _nameOf(String peerId) => widget.people.where((person) => person.peerId == peerId).firstOrNull?.name;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final title = widget.title;
    final item = title.item;
    final name = item == null ? t.watchTogether.vote.notVisible : item.grandparentTitle ?? item.displayTitle;
    final votes = t.watchTogether.vote.votes(count: title.voters.length);
    final suggestedBy = _nameOf(title.suggestedBy.first);
    final withdraw = widget.onWithdraw;
    return FocusableWrapper(
      borderRadius: 14,
      descendantsAreFocusable: false,
      checked: widget.mine,
      semanticLabel: '$name. $votes',
      onSelect: widget.onVote,
      // Hold Select/OK on TV, where the small button is out of reach.
      enableLongPress: withdraw != null,
      onLongPress: withdraw,
      child: MouseRegion(
        cursor: widget.onVote == null ? MouseCursor.defer : SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onVote,
          child: AnimatedOpacity(
            opacity: widget.dimmed ? 0.4 : 1,
            duration: tk.normal,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AspectRatio(
                  aspectRatio: 2 / 3,
                  child: AnimatedScale(
                    scale: _hovered && widget.onVote != null ? 1.03 : 1,
                    duration: tk.normal,
                    curve: Curves.easeOut,
                    child: _poster(tk, item, withdraw),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13.5, height: 1.3, fontWeight: FontWeight.w700, color: tk.text),
                ),
                Text(
                  suggestedBy == null
                      ? votes
                      : widget.narrow
                      ? suggestedBy
                      : t.watchTogether.vote.suggestedBy(name: suggestedBy),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, height: 1.35, color: tk.textMuted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _poster(MonoTokens tk, MediaItem? item, VoidCallback? withdraw) {
    const radius = BorderRadius.all(Radius.circular(14));
    return AnimatedContainer(
      duration: tk.normal,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: radius,
        color: tk.surface,
        boxShadow: [if (widget.leads) BoxShadow(color: tk.auroraColors.last.withValues(alpha: 0.45), blurRadius: 22)],
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: radius,
        border: Border.all(
          color: widget.mine ? tk.auroraColors.last : tk.text.withValues(alpha: 0.12),
          width: widget.mine ? 3 : 1,
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (item != null)
            LayoutBuilder(
              builder: (context, constraints) => OptimizedMediaImage(
                client: context.tryGetMediaClientForServer(serverIdOrNull(item.serverId)),
                imagePath: tonightPoster(item),
                width: constraints.maxWidth,
                height: constraints.maxHeight,
                imageType: ImageType.poster,
                errorWidget: (_, _, _) => const SizedBox.shrink(),
              ),
            )
          else
            Center(child: AppIcon(Symbols.movie_rounded, size: 34, color: tk.textMuted)),
          if (widget.title.voters.isNotEmpty)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [Color(0xE6000000), Color(0x00000000)],
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 30, 10, 10),
                  child: _Voters(
                    names: [for (final voter in widget.title.voters) _nameOf(voter) ?? '?'],
                    count: widget.title.voters.length,
                  ),
                ),
              ),
            ),
          Positioned(
            top: 8,
            left: 8,
            child: AnimatedScale(
              scale: widget.mine ? 1 : 0,
              duration: tk.normal,
              curve: Curves.easeOutBack,
              child: Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(shape: BoxShape.circle, gradient: tk.aurora),
                child: AppIcon(Symbols.check_rounded, fill: 1, size: 18, color: tk.onAurora),
              ),
            ),
          ),
          if (withdraw != null)
            Positioned(
              top: 4,
              right: 4,
              child: Tooltip(
                message: t.watchTogether.vote.withdraw,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: withdraw,
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xB3000000)),
                      child: const AppIcon(Symbols.close_rounded, size: 17, color: Colors.white),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The first few who voted, one over the other, and how many they are.
class _Voters extends StatelessWidget {
  const _Voters({required this.names, required this.count});

  static const _size = 24.0;
  static const _step = 16.0;

  final List<String> names;
  final int count;

  @override
  Widget build(BuildContext context) {
    final shown = names.take(4).toList();
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Tooltip(
          message: names.join(', '),
          child: SizedBox(
            width: _size + _step * (shown.length - 1),
            height: _size,
            child: Stack(
              children: [
                for (final (i, name) in shown.indexed)
                  Positioned(
                    left: _step * i,
                    child: Container(
                      width: _size,
                      height: _size,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: colorForName(name, Theme.of(context)),
                        border: Border.all(color: Colors.black, width: 1.5),
                      ),
                      child: Text(
                        initialOf(name),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10.5,
                          height: 1,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        Text(
          '$count',
          style: const TextStyle(color: Colors.white, fontSize: 19, height: 1, fontWeight: FontWeight.w800),
        ),
      ],
    );
  }
}
