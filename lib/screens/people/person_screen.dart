import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../badges/badge_shelf.dart';
import '../../badges/earned_badges.dart';
import '../../focus/focusable_button.dart';
import '../../focus/key_event_utils.dart';
import '../../focus/locked_hub_controller.dart';
import '../../i18n/app_locale_utils.dart';
import '../../i18n/server_names.dart';
import '../../i18n/strings.g.dart';
import '../../media/media_hub.dart';
import '../../media/media_item.dart';
import '../../media/media_server_client.dart';
import '../../people/people.dart';
import '../../people/people_board.dart';
import '../../profiles/active_profile_provider.dart';
import '../../services/settings_service.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/app_logger.dart';
import '../../utils/formatters.dart';
import '../../utils/media_navigation_helper.dart';
import '../../utils/navigation_transitions.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/fitting_title_text.dart';
import '../../widgets/home_stage.dart';
import '../../widgets/hub_section.dart';
import '../profile/profile_editor_screen.dart';
import 'people_screen.dart';
import 'person_face.dart';
import 'person_months.dart';
import 'person_status.dart';
import 'person_tiles.dart';
import 'public_profile_switch.dart';

Future<void> openPerson(BuildContext context, Person person) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PersonScreen(person: person)));

/// Opens the profile page of whoever is watching; the page with everyone while
/// the server has no profiles or has not answered.
Future<void> openOwnPage(BuildContext context) {
  final me = context.read<PeopleBoard>().me;
  return me == null ? openPeople(context) : openPerson(context, me);
}

/// Someone's public profile.
class PersonScreen extends StatefulWidget {
  const PersonScreen({super.key, required this.person});

  /// As they were when the page was opened.
  final Person person;

  @override
  State<PersonScreen> createState() => _PersonScreenState();
}

class _PersonScreenState extends State<PersonScreen> {
  static const _refreshEvery = Duration(seconds: 20);

  final _hubFocus = HubFocusMemory();
  VoidCallback? _stop;
  PersonProfile? _profile;
  bool _failed = false;
  bool _gone = false;
  int _turn = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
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

  Future<void> _load() async {
    final turn = ++_turn;
    if (_failed) setState(() => _failed = false);
    try {
      final profile = await context.read<PeopleBoard>().profileOf(widget.person.id);
      if (!mounted || turn != _turn) return;
      setState(() {
        _profile = profile;
        _gone = profile == null;
      });
    } catch (error, stackTrace) {
      appLogger.w('Profile could not be loaded', error: error, stackTrace: stackTrace);
      if (mounted && turn == _turn) setState(() => _failed = true);
    }
  }

  void _openTitle(MediaItem title) => unawaited(navigateToMediaItemDetails(context, title));

  Future<void> _edit() async {
    final active = context.read<ActiveProfileProvider>().active;
    if (active == null) return;
    await Navigator.of(context, rootNavigator: true).push(fadeRoute<void>(ProfileEditorScreen(profile: active)));
    if (!mounted) return;
    // The new name and picture reach the server a moment later.
    await Future<void>.delayed(const Duration(seconds: 1));
    if (mounted) await context.read<PeopleBoard>().refresh();
  }

  @override
  Widget build(BuildContext context) {
    final board = context.watch<PeopleBoard>();
    // The board is asked again and again; the page itself only once.
    final person =
        board.people?.where((person) => person.id == widget.person.id).firstOrNull ?? _profile?.person ?? widget.person;
    final client = peopleClientOf(context);
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (_, event) => handleBackKeyNavigation(context, event),
      child: Scaffold(
        body: AuroraBackground(
          // Built whole: a remote control can only go to what is there.
          child: SingleChildScrollView(
            padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 40),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [_buildTop(context, board, person, client), ..._buildRest(context, board, person, client)],
            ),
          ),
        ),
      ),
    );
  }

  // The top: who it is, and what they are watching.

  Widget _buildTop(BuildContext context, PeopleBoard board, Person person, MediaServerClient? client) {
    final size = MediaQuery.sizeOf(context);
    final compact = size.width < 720;
    final edge = peopleEdge(context);
    final hidden = person.isPrivate && !person.isMe;
    final title = hidden ? null : board.titleOf(person.now?.itemId ?? person.latest?.itemId);
    final height = compact ? 380.0 : (size.height * 0.56).clamp(400.0, 540.0);
    void leave() => Navigator.of(context).maybePop();
    return SizedBox(
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (title != null)
            IgnorePointer(
              child: StageArtwork(item: title, client: client, width: size.width, height: height),
            ),
          Positioned(
            left: edge,
            top: MediaQuery.paddingOf(context).top + 20,
            child: FocusableButton(
              useBackgroundFocus: true,
              autofocus: true,
              onPressed: leave,
              child: GlassButton(
                onPressed: leave,
                size: 44,
                round: true,
                tooltip: t.common.back,
                child: const AppIcon(Symbols.arrow_back_rounded, fill: 1),
              ),
            ),
          ),
          Positioned(
            left: edge,
            right: edge,
            bottom: compact ? 8 : 20,
            child: compact
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildFace(board, person, 104),
                      const SizedBox(height: 14),
                      _buildWho(context, board, person, title, compact: true),
                    ],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      _buildFace(board, person, 152),
                      const SizedBox(width: 28),
                      Expanded(
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          heightFactor: 1,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 620),
                            child: _buildWho(context, board, person, title, compact: false),
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildFace(PeopleBoard board, Person person, double size) =>
      PersonFace(person: person, size: size, progress: progressOf(person, board));

  Widget _buildWho(BuildContext context, PeopleBoard board, Person person, MediaItem? title, {required bool compact}) {
    final tk = tokens(context);
    final since = _profile?.since;
    final about = [
      if (person.account case final account?) t.people.onAccount(name: account),
      if (since != null)
        t.people.since(date: DateFormat.yMMMM(LocaleSettings.currentLocale.intlLocaleName).format(since)),
    ];
    final series = title?.grandparentTitle ?? title?.displayTitle;
    final buttons = [
      if (person.isMe)
        _button(t.profiles.editProfile, Symbols.edit_rounded, () => unawaited(_edit()))
      else if (person.now != null && !person.now!.isMusic && title != null)
        _button(t.people.seeTitle(title: series ?? ''), Symbols.arrow_forward_rounded, () => _openTitle(title)),
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittingTitleText(
          person.name,
          style: TextStyle(
            color: tk.text,
            fontSize: compact ? 36 : 54,
            height: 1.05,
            fontWeight: FontWeight.w800,
            letterSpacing: compact ? -0.9 : -1.6,
          ),
          alignment: Alignment.bottomLeft,
        ),
        const SizedBox(height: 8),
        Text(
          person.isPrivate && person.isMe && person.now == null && person.latest == null
              ? t.people.publicOff
              : statusOf(person, board),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: tk.text.withValues(alpha: 0.9), fontSize: compact ? 15 : 17, height: 1.35),
        ),
        if (about.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            toBulletedString(about),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: tk.text.withValues(alpha: 0.66), fontSize: 14, height: 1.35),
          ),
        ],
        if (buttons.isNotEmpty) ...[const SizedBox(height: 16), ...buttons],
      ],
    );
  }

  static Widget _button(String label, IconData icon, VoidCallback onPressed) => FocusableButton(
    useBackgroundFocus: true,
    onPressed: onPressed,
    child: GlassButton(
      size: 42,
      onPressed: onPressed,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIcon(icon),
          const SizedBox(width: 9),
          Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis)),
        ],
      ),
    ),
  );

  // Below it: what they have watched.

  List<Widget> _buildRest(BuildContext context, PeopleBoard board, Person person, MediaServerClient? client) {
    final edge = peopleEdge(context);
    Widget inset(Widget child, {double top = 28}) =>
        Padding(padding: EdgeInsets.fromLTRB(edge, top, edge, 0), child: child);
    if (person.isPrivate && !person.isMe) {
      return [
        inset(
          PeopleNote(
            icon: Symbols.lock_rounded,
            title: t.people.private,
            hint: t.people.privateHint(name: person.name),
          ),
          top: 60,
        ),
      ];
    }
    if (_gone) return [inset(PeopleNote(title: t.people.gone), top: 60)];
    if (_failed && _profile == null) {
      return [
        inset(PeopleNote(title: t.people.failed, action: t.common.retry, onAction: () => unawaited(_load())), top: 60),
      ];
    }
    final profile = _profile;
    if (profile == null) {
      return [
        const Padding(
          padding: EdgeInsets.only(top: 90),
          child: Center(child: CircularProgressIndicator()),
        ),
      ];
    }
    final switcher = person.isMe
        ? inset(
            const Align(
              alignment: AlignmentDirectional.centerStart,
              child: SizedBox(width: 620, child: PublicProfileSwitch(framed: true)),
            ),
          )
        : null;
    if (profile.isEmpty) {
      return [
        ?switcher,
        inset(
          PeopleNote(
            icon: Symbols.movie_rounded,
            title: t.people.emptyProfile,
            hint: t.people.emptyProfileHint(name: person.name),
          ),
          top: 60,
        ),
      ];
    }
    final badges = EarnedBadges.decode(profile.badges);
    return [
      inset(_Totals(profile: profile), top: 20),
      if (!badges.isEmpty) ...[
        inset(PeopleHeading(t.badges.title), top: 32),
        inset(BadgeShelf(earned: badges), top: 16),
      ],
      ?switcher,
      ..._buildSeries(context, board, profile, client, edge),
      _row('recent', t.people.recent, [for (final title in profile.recent) board.wholeTitleOf(title.itemId)], edge),
      _row('both', t.people.both, [for (final id in profile.shared) board.titleOf(id)], edge),
      _row('favorites', t.people.favorites, [for (final id in profile.favorites) board.titleOf(id)], edge),
      if (profile.months.any((month) => month.watched > Duration.zero) || profile.genres.isNotEmpty)
        // Nothing to press, but a remote control has to get down here.
        inset(Focus(child: _buildHabits(profile)), top: 32),
    ];
  }

  List<Widget> _buildSeries(
    BuildContext context,
    PeopleBoard board,
    PersonProfile profile,
    MediaServerClient? client,
    double edge,
  ) {
    final places = [
      for (final place in profile.series)
        if (board.titleOf(place.seriesId) case final series?) (place: place, series: series),
    ];
    if (places.isEmpty) return const [];
    final width = MediaQuery.sizeOf(context).width < 600 ? 244.0 : 292.0;
    return [
      Padding(padding: EdgeInsets.fromLTRB(edge, 32, edge, 14), child: PeopleHeading(t.people.series)),
      SizedBox(
        height: _SeriesCard.heightFor(context, width),
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          padding: EdgeInsets.symmetric(horizontal: edge),
          itemCount: places.length,
          separatorBuilder: (_, _) => const SizedBox(width: 18),
          itemBuilder: (context, i) => _SeriesCard(
            key: ValueKey(places[i].place.seriesId),
            place: places[i].place,
            series: places[i].series,
            client: client,
            width: width,
            onTap: () => _openTitle(places[i].series),
          ),
        ),
      ),
    ];
  }

  Widget _row(String id, String title, List<MediaItem?> titles, double edge) {
    final seen = <String>{};
    final items = [
      for (final item in titles)
        if (item != null && seen.add(item.globalKey)) item,
    ];
    if (items.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(left: edge, right: edge, top: 26),
      child: HubSection(
        hub: MediaHub(id: 'people.$id', title: title, type: 'mixed', items: items, size: items.length),
        focusMemory: _hubFocus,
        icon: Symbols.movie_rounded,
        inset: true,
        episodePosterModeOverride: EpisodePosterMode.seriesPoster,
        onItemTap: _openTitle,
        onVerticalNavigation: _leaveRow,
      ),
    );
  }

  /// Rows keep the up and down keys to themselves.
  static bool _leaveRow(bool isUp) =>
      FocusManager.instance.primaryFocus?.focusInDirection(isUp ? TraversalDirection.up : TraversalDirection.down) ??
      false;

  Widget _buildHabits(PersonProfile profile) => LayoutBuilder(
    builder: (context, constraints) {
      final months = PersonMonths(months: profile.months);
      final genres = _Genres(genres: profile.genres);
      if (constraints.maxWidth < 760) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            months,
            if (profile.genres.isNotEmpty) ...[const SizedBox(height: 32), genres],
          ],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 3, child: months),
          if (profile.genres.isNotEmpty) ...[const SizedBox(width: 56), Expanded(flex: 2, child: genres)],
        ],
      );
    },
  );
}

/// Hours, films and episodes, side by side with thin lines between them.
class _Totals extends StatelessWidget {
  const _Totals({required this.profile});

  final PersonProfile profile;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final number = NumberFormat.decimalPattern(LocaleSettings.currentLocale.intlLocaleName);
    final parts = [
      (_time(profile.watched), t.people.inTotal),
      (_time(profile.thisWeek), t.people.thisWeek),
      (number.format(profile.films), t.people.films),
      (number.format(profile.episodes), t.people.episodes),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final narrow = constraints.maxWidth < 620;
        Widget cell(int i) => Padding(
          padding: EdgeInsets.symmetric(horizontal: narrow ? 16 : 22, vertical: narrow ? 13 : 17),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                parts[i].$1,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: tk.text,
                  fontSize: 21,
                  height: 1.25,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                parts[i].$2,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: tk.textMuted, fontSize: 13, height: 1.3),
              ),
            ],
          ),
        );
        final line = BorderSide(color: tk.text.withValues(alpha: 0.08));
        Widget row(List<int> cells) => IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (place, i) in cells.indexed)
                Expanded(
                  child: DecoratedBox(
                    decoration: BoxDecoration(border: BorderDirectional(start: place == 0 ? BorderSide.none : line)),
                    child: cell(i),
                  ),
                ),
            ],
          ),
        );
        return DecoratedBox(
          decoration: BoxDecoration(
            color: tk.text.withValues(alpha: 0.045),
            borderRadius: BorderRadius.circular(18),
            border: Border.fromBorderSide(line),
          ),
          child: narrow
              ? Column(
                  children: [
                    row(const [0, 1]),
                    Divider(height: 1, thickness: 1, color: line.color),
                    row(const [2, 3]),
                  ],
                )
              : row(const [0, 1, 2, 3]),
        );
      },
    );
  }

  static String _time(Duration time) => time < const Duration(hours: 1)
      ? formatDurationTextual(time.inMinutes * Duration.millisecondsPerMinute)
      : formatHours(time);
}

/// A series someone watches: the episode they are at, and how much of it all
/// they have seen.
class _SeriesCard extends StatelessWidget {
  const _SeriesCard({
    super.key,
    required this.place,
    required this.series,
    required this.client,
    required this.width,
    required this.onTap,
  });

  final SeriesPlace place;
  final MediaItem series;
  final MediaServerClient? client;
  final double width;
  final VoidCallback onTap;

  static double heightFor(BuildContext context, double width) =>
      width * 9 / 16 + 34 + MediaQuery.textScalerOf(context).scale(58);

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final at = formatSeasonEpisodeLabel(place.season, place.number);
    final count = place.isComplete
        ? t.people.allSeen(total: place.episodes)
        : t.people.episodesSeen(seen: place.seen, total: place.episodes);
    return LitTile(
      label: [series.displayTitle, ?at, count].join(', '),
      onTap: onTap,
      builder: (context, lit) => SizedBox(
        width: width,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            StillWithProgress(title: series, client: client, width: width, lit: lit),
            const SizedBox(height: 11),
            Row(
              children: [
                Expanded(
                  child: Text(
                    series.displayTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: tk.text, fontSize: 15, height: 1.3, fontWeight: FontWeight.w700),
                  ),
                ),
                if (at != null && !place.isComplete) ...[
                  const SizedBox(width: 10),
                  Text(
                    at,
                    style: TextStyle(color: tk.text, fontSize: 14, height: 1.3, fontWeight: FontWeight.w600),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            ProgressLine(value: place.share),
            const SizedBox(height: 7),
            Text(
              count,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: tk.textMuted, fontSize: 13, height: 1.3),
            ),
          ],
        ),
      ),
    );
  }
}

class _Genres extends StatelessWidget {
  const _Genres({required this.genres});

  final List<({String name, Duration watched})> genres;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final most = genres.fold(1, (most, genre) => math.max(most, genre.watched.inSeconds));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PeopleHeading(t.people.genres),
        const SizedBox(height: 16),
        for (final genre in genres)
          Padding(
            padding: const EdgeInsets.only(bottom: 15),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        serverNameInAppLanguage(genre.name),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: tk.text, fontSize: 14.5, fontWeight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(_Totals._time(genre.watched), style: TextStyle(color: tk.textMuted, fontSize: 13)),
                  ],
                ),
                const SizedBox(height: 7),
                ProgressLine(value: genre.watched.inSeconds / most, height: 4),
              ],
            ),
          ),
      ],
    );
  }
}
