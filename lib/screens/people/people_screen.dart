import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../focus/covered_route_focus_boundary.dart';
import '../../focus/focusable_button.dart';
import '../../focus/key_event_utils.dart';
import '../../i18n/strings.g.dart';
import '../../media/media_server_client.dart';
import '../../people/people.dart';
import '../../people/people_board.dart';
import '../../providers/multi_server_provider.dart';
import '../../services/jellyfin_client.dart';
import '../../services/settings_service.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/platform_detector.dart';
import '../../widgets/app_icon.dart';
import 'people_set_up.dart';
import 'person_screen.dart';
import 'person_tiles.dart';
import 'public_profile_switch.dart';

Future<void> openPeople(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PeopleScreen()));

/// The client whose pictures people's titles are drawn with.
MediaServerClient? peopleClientOf(BuildContext context) => context
    .read<MultiServerProvider?>()
    ?.serverManager
    .visibleOnlineClients
    .values
    .whereType<JellyfinClient>()
    .firstOrNull;

/// Side margin of the pages about people.
double peopleEdge(BuildContext context) {
  if (PlatformDetector.usesTopNavigation(context)) return PlatformDetector.desktopPageGutter;
  final width = MediaQuery.sizeOf(context).width;
  return width < 600
      ? 16
      : width < 900
      ? 28
      : 48;
}

/// Everyone with an account on the server: who is watching what, and what the
/// others did last.
class PeopleScreen extends StatefulWidget {
  const PeopleScreen({super.key});

  @override
  State<PeopleScreen> createState() => _PeopleScreenState();
}

class _PeopleScreenState extends State<PeopleScreen> {
  static const _refreshEvery = Duration(seconds: 15);
  static const _gap = 18.0;
  static const _noticed = SettingsService.publicProfileNoticed;

  VoidCallback? _stop;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Not while another page covers this one.
    if (TickerMode.valuesOf(context).enabled) {
      _stop ??= context.read<PeopleBoard>().watch(_refreshEvery);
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

  void _open(Person person) => unawaited(openPerson(context, person));

  bool _needsNotice(PeopleBoard board) =>
      !(SettingsService.instanceOrNull?.read(_noticed).contains(board.profileId) ?? true);

  void _closeNotice(PeopleBoard board) {
    final settings = SettingsService.instance;
    unawaited(settings.write(_noticed, {...settings.read(_noticed), board.profileId}.toList()));
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final board = context.watch<PeopleBoard>();
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (_, event) => handleBackKeyNavigation(context, event),
      // Under someone's page the list goes on changing, as they start or stop
      // watching. What is new in it must not take the focus from that page.
      child: CoveredRouteFocusBoundary(
        child: Scaffold(body: AuroraBackground(child: _buildBody(context, board))),
      ),
    );
  }

  Widget _buildBody(BuildContext context, PeopleBoard board) {
    final padding = MediaQuery.paddingOf(context);
    final edge = peopleEdge(context);
    final people = board.people;
    final Widget? instead = board.isAvailable == false
        ? const PeopleSetUp()
        : people != null
        ? null
        : board.hasFailed
        ? _Failure(onRetry: () => unawaited(board.refresh()))
        : const Center(child: CircularProgressIndicator());
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(edge, padding.top + 20, edge, 0),
          sliver: SliverToBoxAdapter(child: _buildHeader(context, board, alone: instead != null)),
        ),
        if (instead != null)
          SliverFillRemaining(hasScrollBody: false, child: instead)
        else
          ..._buildPeople(context, board, people!, edge),
        SliverToBoxAdapter(child: SizedBox(height: padding.bottom + 40)),
      ],
    );
  }

  Widget _buildHeader(BuildContext context, PeopleBoard board, {required bool alone}) {
    final tk = tokens(context);
    final compact = MediaQuery.sizeOf(context).width < 600;
    final me = board.me;
    void leave() => Navigator.of(context).maybePop();
    return Row(
      children: [
        FocusableButton(
          useBackgroundFocus: true,
          onPressed: leave,
          child: GlassButton(
            onPressed: leave,
            size: 44,
            round: true,
            tooltip: t.common.back,
            child: const AppIcon(Symbols.arrow_back_rounded, fill: 1),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Text(
            t.people.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: tk.text,
              fontSize: compact ? 26 : 34,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.7,
            ),
          ),
        ),
        if (me != null && !alone)
          FocusableButton(
            useBackgroundFocus: true,
            onPressed: () => _open(me),
            child: GlassButton(size: 42, onPressed: () => _open(me), child: Text(t.people.profile)),
          ),
      ],
    );
  }

  List<Widget> _buildPeople(BuildContext context, PeopleBoard board, List<Person> people, double edge) {
    final client = peopleClientOf(context);
    final watching = board.watching;
    // Those doing something first, then by when they were last here; private
    // people, of whom nothing is known, by name at the end.
    final everyone = [...people]..sort(_byActivity);
    final notice = board.me != null && _needsNotice(board);
    return [
      if (notice)
        SliverPadding(
          padding: EdgeInsets.fromLTRB(edge, 22, edge, 0),
          sliver: SliverToBoxAdapter(child: _Notice(onClose: () => _closeNotice(board))),
        ),
      if (board.isOutdated)
        SliverPadding(
          padding: EdgeInsets.fromLTRB(edge, 22, edge, 0),
          sliver: const SliverToBoxAdapter(child: PeopleUpdate()),
        ),
      _heading(context, t.people.watchingNow, edge),
      if (watching.isEmpty)
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: edge),
          sliver: SliverToBoxAdapter(
            child: Text(
              t.people.nobodyWatching,
              style: TextStyle(color: tokens(context).textMuted, fontSize: 15, height: 1.4),
            ),
          ),
        )
      else
        SliverLayoutBuilder(
          builder: (context, constraints) {
            final room = constraints.crossAxisExtent - 2 * edge;
            // Two beside each other on a phone would be too small to tell, and
            // one below the other would push everyone else off the screen.
            if (room < 560 && watching.length > 1) {
              return _buildStrip(context, board, watching, client, edge, room * 0.8);
            }
            final columns = room < 560 ? 1 : math.max(2, (room + _gap) ~/ (330 + _gap));
            final width = (room - (columns - 1) * _gap) / columns;
            return SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: edge),
              sliver: SliverGrid.builder(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  crossAxisSpacing: _gap,
                  mainAxisSpacing: 22,
                  mainAxisExtent: WatchingCard.heightFor(context, width),
                ),
                itemCount: watching.length,
                findChildIndexCallback: (key) => _placeOf(key, watching),
                itemBuilder: (context, i) => WatchingCard(
                  key: ValueKey(watching[i].id),
                  person: watching[i],
                  board: board,
                  client: client,
                  width: width,
                  autofocus: i == 0,
                  onTap: () => _open(watching[i]),
                ),
              ),
            );
          },
        ),
      _heading(context, t.people.everyone, edge),
      SliverPadding(
        padding: EdgeInsets.symmetric(horizontal: edge),
        sliver: SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 560,
            crossAxisSpacing: 14,
            mainAxisSpacing: 12,
            mainAxisExtent: math.max(PersonRow.height, MediaQuery.textScalerOf(context).scale(66) + 18),
          ),
          itemCount: everyone.length,
          findChildIndexCallback: (key) => _placeOf(key, everyone),
          itemBuilder: (context, i) => PersonRow(
            key: ValueKey(everyone[i].id),
            person: everyone[i],
            board: board,
            client: client,
            autofocus: watching.isEmpty && i == 0,
            onTap: () => _open(everyone[i]),
          ),
        ),
      ),
      if (!notice)
        SliverPadding(
          padding: EdgeInsets.fromLTRB(edge, 28, edge, 0),
          sliver: const SliverToBoxAdapter(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: SizedBox(width: 560, child: PublicProfileSwitch(framed: true)),
            ),
          ),
        ),
    ];
  }

  Widget _buildStrip(
    BuildContext context,
    PeopleBoard board,
    List<Person> watching,
    MediaServerClient? client,
    double edge,
    double width,
  ) => SliverToBoxAdapter(
    child: SizedBox(
      height: WatchingCard.heightFor(context, width),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        padding: EdgeInsets.symmetric(horizontal: edge),
        itemCount: watching.length,
        findItemIndexCallback: (key) => _placeOf(key, watching),
        separatorBuilder: (_, _) => const SizedBox(width: 14),
        itemBuilder: (context, i) => WatchingCard(
          key: ValueKey(watching[i].id),
          person: watching[i],
          board: board,
          client: client,
          width: width,
          autofocus: i == 0,
          onTap: () => _open(watching[i]),
        ),
      ),
    ),
  );

  /// Where someone is by now, so that whoever is on them with the keys or a
  /// remote control stays there when the order changes.
  static int? _placeOf(Key key, List<Person> people) {
    final place = people.indexWhere((person) => key == ValueKey(person.id));
    return place < 0 ? null : place;
  }

  static int _byActivity(Person a, Person b) {
    int rank(Person person) => person.isPrivate && !person.isMe
        ? 3
        : person.now != null
        ? 0
        : person.isOnline
        ? 1
        : 2;
    final byRank = rank(a).compareTo(rank(b));
    if (byRank != 0) return byRank;
    final (seenA, seenB) = (a.lastSeen, b.lastSeen);
    final bySeen = seenA == null
        ? (seenB == null ? 0 : 1)
        : seenB == null
        ? -1
        : seenB.compareTo(seenA);
    // Those who are here are all here: in a fixed order, or they would swap
    // places at every look.
    return rank(a) == 2 && bySeen != 0 ? bySeen : a.name.toLowerCase().compareTo(b.name.toLowerCase());
  }

  static Widget _heading(BuildContext context, String text, double edge) => SliverPadding(
    padding: EdgeInsets.fromLTRB(edge, 30, edge, 14),
    sliver: SliverToBoxAdapter(child: PeopleHeading(text)),
  );
}

class PeopleHeading extends StatelessWidget {
  const PeopleHeading(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: Theme.of(
      context,
    ).textTheme.titleLarge?.copyWith(fontSize: 21, fontWeight: FontWeight.w700, letterSpacing: -0.4),
  );
}

/// Says once to each profile that others can see it, with the switch at hand.
class _Notice extends StatelessWidget {
  const _Notice({required this.onClose});

  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final close = FocusableButton(
      useBackgroundFocus: true,
      onPressed: onClose,
      child: GlassButton(size: 38, onPressed: onClose, child: Text(t.common.ok)),
    );
    final switcher = PublicProfileSwitch(whenPublic: t.people.notice);
    return Material(
      color: tk.text.withValues(alpha: 0.045),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: tk.text.withValues(alpha: 0.10)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: LayoutBuilder(
          builder: (context, constraints) => constraints.maxWidth < 620
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    switcher,
                    Padding(padding: const EdgeInsets.fromLTRB(16, 2, 16, 8), child: close),
                  ],
                )
              : Row(
                  children: [
                    Expanded(child: switcher),
                    Padding(padding: const EdgeInsetsDirectional.only(start: 4, end: 18), child: close),
                  ],
                ),
        ),
      ),
    );
  }
}

class _Failure extends StatelessWidget {
  const _Failure({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => PeopleNote(title: t.people.failed, action: t.common.retry, onAction: onRetry);
}

/// Said in place of what a page would show.
class PeopleNote extends StatelessWidget {
  const PeopleNote({super.key, required this.title, this.hint, this.icon, this.action, this.onAction});

  final String title;
  final String? hint;
  final IconData? icon;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon case final icon?) ...[
              AppIcon(icon, fill: 1, size: 44, color: tk.text.withValues(alpha: 0.7)),
              const SizedBox(height: 16),
            ],
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(color: tk.text, fontSize: 21, height: 1.3, fontWeight: FontWeight.w700),
            ),
            if (hint case final hint?) ...[
              const SizedBox(height: 6),
              Text(
                hint,
                textAlign: TextAlign.center,
                style: TextStyle(color: tk.textMuted, fontSize: 15, height: 1.45),
              ),
            ],
            if (action case final action?) ...[
              const SizedBox(height: 18),
              FocusableButton(
                autofocus: true,
                onPressed: onAction,
                child: AuroraButton(onPressed: onAction, child: Text(action)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
