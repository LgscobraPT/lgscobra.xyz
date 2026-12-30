import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../i18n/strings.g.dart';
import '../../people/people.dart';
import '../../people/people_board.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/platform_detector.dart';
import 'people_screen.dart';
import 'owner_tag.dart';
import 'person_face.dart';
import 'person_screen.dart';
import 'person_status.dart';
import 'person_tiles.dart';

/// Who else is watching right now, on the home page. Draws nothing while
/// nobody is.
class WatchingRow extends StatefulWidget {
  const WatchingRow({super.key});

  @override
  State<WatchingRow> createState() => _WatchingRowState();
}

class _WatchingRowState extends State<WatchingRow> {
  static const _refreshEvery = Duration(seconds: 60);
  static const double _face = 54;

  VoidCallback? _stop;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (TickerMode.valuesOf(context).enabled) {
      _stop ??= context.read<PeopleBoard?>()?.watch(_refreshEvery);
    } else {
      _rest();
    }
  }

  void _rest() {
    _stop?.call();
    _stop = null;
  }

  @override
  void dispose() {
    _rest();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final board = context.watch<PeopleBoard?>();
    final watching = board?.watching ?? const <Person>[];
    final desktop = PlatformDetector.usesTopNavigation(context);
    final edge = desktop ? PlatformDetector.desktopPageGutter : 16.0;
    return AnimatedSize(
      duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: board == null || watching.isEmpty
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: EdgeInsets.fromLTRB(0, desktop ? 2 : 10, 0, desktop ? 34 : 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(edge, 2, edge, 12),
                    child: Row(
                      children: [
                        Expanded(child: PeopleHeading(t.people.watchingNow)),
                        _ToEveryone(onTap: () => unawaited(openPeople(context))),
                      ],
                    ),
                  ),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: EdgeInsets.symmetric(horizontal: edge),
                    child: Row(
                      children: [
                        for (final (i, person) in watching.indexed)
                          Padding(
                            padding: EdgeInsets.only(left: i == 0 ? 0 : 12),
                            child: _tile(context, board, person),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _tile(BuildContext context, PeopleBoard board, Person person) {
    final tk = tokens(context);
    final now = person.now!;
    final title = board.titleOf(now.itemId);
    final what = title == null ? t.people.watchingSomething : titleInShort(title);
    final left = timeLeftOf(now, board);
    return LitTile(
      label: [person.name, if (person.isOwner) t.people.owner, what, ?left].join(', '),
      radius: tk.radiusMd,
      onTap: () => unawaited(openPerson(context, person)),
      builder: (context, lit) => AnimatedContainer(
        duration: tk.normal,
        width: 292,
        padding: const EdgeInsets.fromLTRB(12, 11, 16, 11),
        decoration: BoxDecoration(
          color: tk.text.withValues(alpha: lit ? 0.11 : 0.055),
          borderRadius: BorderRadius.circular(tk.radiusMd),
          border: Border.all(color: tk.text.withValues(alpha: lit ? 0.22 : 0.07)),
        ),
        child: Row(
          children: [
            PersonFace(person: person, size: _face, progress: progressOf(person, board)),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  PersonName(
                    person,
                    style: TextStyle(color: tk.text, fontSize: 15, height: 1.32, fontWeight: FontWeight.w700),
                  ),
                  _line(what, TextStyle(color: tk.text.withValues(alpha: 0.82), fontSize: 13.5)),
                  if (left != null) _line(left, TextStyle(color: tk.textMuted, fontSize: 12.5)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static Widget _line(String text, TextStyle style) =>
      Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: style.copyWith(height: 1.32));
}

class _ToEveryone extends StatelessWidget {
  const _ToEveryone({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return LitTile(
      label: t.people.everyone,
      onTap: onTap,
      radius: 12,
      builder: (context, lit) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: Text(
          t.people.everyone,
          style: TextStyle(color: lit ? tk.text : tk.textMuted, fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}
