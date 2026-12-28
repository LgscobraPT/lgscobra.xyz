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
        final perRow = (constraints.maxWidth / (compact ? 118 : 158)).floor().clamp(2, 7);
        final width = (constraints.maxWidth - spacing * (perRow - 1)) / perRow;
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
    required this.onVote,
    required this.onWithdraw,
  });

  final VoteTitle title;
  final List<owp.Participant> people;

  /// This user voted for it.
  final bool mine;
  final bool leads;
  final bool dimmed;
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
                  suggestedBy == null ? votes : t.watchTogether.vote.suggestedBy(name: suggestedBy),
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
