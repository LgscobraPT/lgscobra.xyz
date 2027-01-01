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
import '../../i18n/strings.g.dart';
import '../../media/media_hub.dart';
import '../../media/media_item.dart';
import '../../media/media_item_types.dart';
import '../../media/media_server_client.dart';
import '../../people/people.dart';
import '../../people/people_board.dart';
import '../../people/person_look.dart';
import '../../people/scene_film.dart';
import '../../people/scenes.dart';
import '../../profiles/active_profile_provider.dart';
import '../../services/settings_service.dart';
import '../../swipe/film_light.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/app_logger.dart';
import '../../utils/formatters.dart';
import '../../utils/media_image_helper.dart';
import '../../utils/media_navigation_helper.dart';
import '../../utils/navigation_transitions.dart';
import '../../utils/snackbar_helper.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/hub_section.dart';
import '../profile/profile_editor_screen.dart';
import 'page/look_panel.dart';
import 'page/person_clock.dart';
import 'page/person_light.dart';
import 'page/person_now.dart';
import 'page/person_pair.dart';
import 'page/person_picks.dart';
import 'page/person_ring.dart';
import 'page/person_stage.dart';
import 'page/person_tastes.dart';
import 'page/person_year.dart';
import 'page/reveal.dart';
import 'page/rolling_number.dart';
import 'page/scene_picker.dart';
import 'page/series_track.dart';
import 'people_screen.dart';
import 'owner_tag.dart';
import 'people_set_up.dart';
import 'person_face.dart';
import 'person_status.dart';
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

class _PersonScreenState extends State<PersonScreen> with SingleTickerProviderStateMixin {
  static const _refreshEvery = Duration(seconds: 20);

  /// Below this the page is one column.
  static const _narrow = 860.0;

  /// Series before "Show all".
  static const _fewSeries = 5;

  final _hubFocus = HubFocusMemory();
  late final AnimationController _arrival = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );
  VoidCallback? _stop;
  PersonProfile? _profile;
  bool _failed = false;
  bool _gone = false;
  int _turn = 0;
  bool _allSeries = false;

  /// While the page is being made over.
  PersonLook? _preview;

  // What the posters on the ring shine with.
  final ValueNotifier<double> _ringAt = ValueNotifier(0);
  final ValueNotifier<int> _lit = ValueNotifier(0);
  SceneFilm? _film;
  final List<SceneFilm> _leaving = [];
  Timer? _leave;

  /// Whether the top is a scene, and the ring further down.
  bool _hasStage = false;
  final Map<String, LightField?> _lights = {};
  List<RingTitle> _ring = const [];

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
    if (!canMove(context)) {
      _arrival.value = 1;
    } else if (!_arrival.isAnimating && !_arrival.isCompleted) {
      unawaited(_arrival.forward());
    }
  }

  void _rest() {
    _stop?.call();
    _stop = null;
  }

  @override
  void dispose() {
    _rest();
    _arrival.dispose();
    _ringAt.dispose();
    _lit.dispose();
    _film?.dispose();
    _leave?.cancel();
    _dropLeaving();
    super.dispose();
  }

  void _dropLeaving() {
    for (final film in _leaving) {
      film.dispose();
    }
    _leaving.clear();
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

  /// Opens the panel with which the page is made over.
  Future<void> _makeOver() async {
    final board = context.read<PeopleBoard>();
    final PersonLook look;
    try {
      look = await board.look();
    } catch (error, stackTrace) {
      appLogger.w('The page could not be read', error: error, stackTrace: stackTrace);
      if (mounted) showErrorSnackBar(context, t.people.failed);
      return;
    }
    if (!mounted) return;
    final wanted = await showLookPanel(
      context,
      look: look,
      client: peopleClientOf(context),
      titleOf: board.titleOf,
      suggestions: _suggestions(board),
      scenes: board.scenes,
      onChooseScene: _chooseScene,
      onPreview: (look) => setState(() => _preview = look),
    );
    if (!mounted) return;
    if (wanted == null) {
      setState(() => _preview = null);
      return;
    }
    try {
      await board.changeLook(
        (now) => now.copyWith(
          line: wanted.line,
          light: () => wanted.light,
          banner: () => wanted.banner,
          picks: wanted.picks,
          removed: wanted.removed.isEmpty && look.removed.isNotEmpty ? const {} : now.removed,
        ),
      );
      await _load();
    } catch (error, stackTrace) {
      appLogger.w('The page could not be saved', error: error, stackTrace: stackTrace);
      if (mounted) showErrorSnackBar(context, t.people.look.failed);
    } finally {
      if (mounted) setState(() => _preview = null);
    }
  }

  /// What they may want to put up: what they like, then what they watched.
  List<MediaItem> _suggestions(PeopleBoard board) {
    final profile = _profile;
    final seen = <String>{};
    return [
      for (final title in [
        for (final id in profile?.picks ?? const <String>[]) board.titleOf(id),
        for (final id in profile?.favorites ?? const <String>[]) board.titleOf(id),
        for (final title in profile?.recent ?? const <LastWatched>[]) board.wholeTitleOf(title.itemId),
      ])
        if (title != null && seen.add(title.id)) title,
    ];
  }

  Future<Scene?> _chooseScene(Scene? now) async {
    final board = context.read<PeopleBoard>();
    final (scenes, me) = (board.scenes, board.me);
    if (scenes == null || me == null) return null;
    return pickScene(
      context,
      source: scenes,
      client: peopleClientOf(context),
      person: me,
      suggestions: _suggestions(board),
      onMeet: board.meet,
      now: now,
      title: board.titleOf(now?.itemId),
    );
  }

  /// Straight to the scene, without the panel.
  Future<void> _addBanner() async {
    final board = context.read<PeopleBoard>();
    final scene = await _chooseScene(null);
    if (scene == null || !mounted) return;
    try {
      // There at once, while the server is told.
      setState(() => _preview = PersonLook(line: board.me?.line ?? '', light: board.me?.light, banner: scene));
      await board.changeLook((look) => look.copyWith(banner: () => scene));
    } catch (error, stackTrace) {
      appLogger.w('The banner could not be saved', error: error, stackTrace: stackTrace);
      if (mounted) showErrorSnackBar(context, t.people.look.failed);
    } finally {
      if (mounted) setState(() => _preview = null);
    }
  }

  Future<void> _takeOff(RingTitle title) async {
    final board = context.read<PeopleBoard>();
    final id = title.item.id;
    Future<void> change(Future<void> Function() change) async {
      try {
        await change();
        if (mounted) await _load();
      } catch (error, stackTrace) {
        appLogger.w('A title could not be taken off the page', error: error, stackTrace: stackTrace);
        if (mounted) showErrorSnackBar(context, t.people.notTakenOff);
        rethrow;
      }
    }

    try {
      await change(() => board.takeOff(id));
    } catch (_) {
      return;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        width: math.min(480, MediaQuery.sizeOf(context).width - 32),
        content: Text(t.people.takenOff(title: title.name)),
        action: SnackBarAction(
          label: t.people.putBack,
          onPressed: () => unawaited(change(() => board.putBack([id])).catchError((_) {})),
        ),
      ),
    );
  }

  // The ring and its light.

  List<RingTitle> _ringOf(PeopleBoard board, Person person, PersonProfile profile) {
    final titles = <RingTitle>[];
    final seen = <String>{};
    if (person.now case final now? when !now.isMusic) {
      final title = board.titleOf(now.itemId);
      final whole = board.wholeTitleOf(now.itemId);
      if (title != null && whole != null && seen.add(whole.id)) {
        titles.add(
          RingTitle(
            item: whole,
            name: whole.displayTitle,
            note: toBulletedString([
              ?formatSeasonEpisodeLabel(title.parentIndex, title.index),
              now.isPaused ? t.people.paused : t.people.watchingNow,
            ]),
            progress: progressOf(person, board),
            isLive: true,
          ),
        );
      }
    }
    for (final last in profile.recent) {
      if (titles.length >= PersonRing.most) break;
      final title = board.titleOf(last.itemId);
      final whole = board.wholeTitleOf(last.itemId);
      if (title == null || whole == null || !seen.add(whole.id)) continue;
      final place = title.isEpisode ? profile.series.where((place) => place.seriesId == whole.id).firstOrNull : null;
      titles.add(
        RingTitle(
          item: whole,
          name: whole.displayTitle,
          note: toBulletedString([
            if (title.isEpisode) ?formatSeasonEpisodeLabel(title.parentIndex, title.index),
            if (!last.finished) t.people.unfinished,
            formatAgo(last.at),
          ]),
          progress: place != null && !place.finished && place.progress > 0 ? place.progress : null,
        ),
      );
    }
    return titles;
  }

  LightField? _lightAt(int place) {
    if (_ring.isEmpty) return null;
    final title = _ring[place % _ring.length].item;
    final key = title.globalKey;
    if (!_lights.containsKey(key)) {
      _lights[key] = null;
      unawaited(_readLight(key, title));
    }
    return _lights[key];
  }

  Future<void> _readLight(String key, MediaItem title) async {
    final url = MediaImageHelper.getOptimizedImageUrl(
      client: peopleClientOf(context),
      thumbPath: title.thumbPath,
      maxWidth: 160,
      maxHeight: 240,
      pixelRatio: 1,
      imageType: ImageType.poster,
    );
    if (url.isEmpty) return;
    final light = await lightOf(MediaImageHelper.serverArtworkProvider(imageUrl: url, memWidth: 160, memHeight: 240));
    if (!mounted || light == null) return;
    _lights[key] = light;
    _lit.value++;
  }

  @override
  Widget build(BuildContext context) {
    final board = context.watch<PeopleBoard>();
    // The board is asked again and again; the page itself only once.
    final person =
        board.people?.where((person) => person.id == widget.person.id).firstOrNull ?? _profile?.person ?? widget.person;
    final client = peopleClientOf(context);
    final tone = LightTone.of(context, _preview == null ? person.light : _preview!.light);
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (_, event) => handleBackKeyNavigation(context, event),
      child: Scaffold(
        backgroundColor: tokens(context).bg,
        // Built whole: a remote control can only go to what is there.
        body: SingleChildScrollView(
          padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 56),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildTop(context, board, person, client, tone),
              ..._buildRest(context, board, person, client, tone),
            ],
          ),
        ),
      ),
    );
  }

  // The scene at the top.

  /// The scene as it runs, for as long as the page has the same one.
  SceneFilm? _filmFor(BuildContext context, PeopleBoard board, Scene? scene) {
    final source = board.scenes;
    if (_film?.scene != scene || source == null) {
      final old = _film;
      _film = scene == null || source == null ? null : SceneFilm(scene: scene, source: source, moves: canMove(context));
      if (old != null) {
        // It is still seen while the new one comes in.
        _leaving.add(old);
        _leave?.cancel();
        _leave = Timer(const Duration(seconds: 1), _dropLeaving);
      }
    }
    return _film;
  }

  /// Whether the scene would give an episode away to someone who hides those.
  static bool _isSpoiler(MediaItem? title) =>
      (title?.shouldHideSpoiler ?? false) &&
      (SettingsService.instanceOrNull?.read(SettingsService.hideSpoilers) ?? false);

  // The top: who it is, what they are at, and what they watched last.

  Widget _buildTop(BuildContext context, PeopleBoard board, Person person, MediaServerClient? client, LightTone tone) {
    final size = MediaQuery.sizeOf(context);
    final tk = tokens(context);
    final compact = size.width < _narrow;
    final edge = peopleEdge(context);
    final profile = _profile;
    final hidden = person.isPrivate && !person.isMe;
    _ring = hidden || profile == null ? const [] : _ringOf(board, person, profile);
    final who = _buildWho(context, board, person, tone, compact: compact);
    final top = MediaQuery.paddingOf(context).top;
    final scene = hidden
        ? null
        : _preview == null
        ? person.banner
        : _preview!.banner;
    final title = board.titleOf(scene?.itemId);
    final secret = !person.isMe && _isSpoiler(title);
    final film = _filmFor(context, board, secret ? null : scene);
    _hasStage = film != null || (secret && scene != null);
    final back = Positioned(left: edge, top: top + 20, child: _buildBack(context));
    if (_hasStage) {
      return PersonStage(
        film: film,
        title: title,
        client: client,
        isCompact: compact,
        edge: edge,
        back: back,
        who: who,
        whoWidth: compact ? null : size.width * 0.46 - edge,
        shown: _arrival,
        onOpen: title == null ? null : () => _openTitle(title),
      );
    }
    final hasRing = _ring.isNotEmpty;
    // Its place is kept while it is on its way.
    final awaits = profile == null && !hidden && !_gone && !_failed;
    final ring = !hasRing ? null : _buildRing(context, person, client, tone);
    // Into the page below, so that the light has no edge.
    final fade = Positioned(
      left: 0,
      right: 0,
      bottom: -1,
      height: 220,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [tk.bg.withValues(alpha: 0), tk.bg.withValues(alpha: 0.6), tk.bg],
              stops: const [0, 0.6, 1],
            ),
          ),
        ),
      ),
    );
    final glow = Positioned.fill(
      child: IgnorePointer(
        child: FadeTransition(
          opacity: _arrival,
          child: AnimatedContainer(
            duration: tk.slow,
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: compact ? const Alignment(-0.7, -0.9) : const Alignment(-0.95, 0.35),
                radius: compact ? 1.1 : 0.85,
                colors: [tone.glow.withValues(alpha: 0.34), tone.glow.withValues(alpha: 0)],
              ),
            ),
          ),
        ),
      ),
    );
    Widget light(Rect picture) => _buildRingLight(picture, isOn: hasRing);

    if (compact) {
      final ringHeight = hasRing ? 400.0 : 0.0;
      return Stack(
        children: [
          light(Rect.fromLTWH(0, 330, size.width, 200)),
          glow,
          fade,
          Padding(
            padding: EdgeInsets.only(top: top + 84),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: edge),
                  child: who,
                ),
                if (ring != null) SizedBox(height: ringHeight, child: ring),
              ],
            ),
          ),
          back,
        ],
      );
    }
    if (!hasRing && !awaits) {
      return Stack(
        children: [
          glow,
          fade,
          Padding(
            padding: EdgeInsets.fromLTRB(edge, top + 100, edge, 20),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 720), child: who),
            ),
          ),
          back,
        ],
      );
    }
    // All of it is on screen, with a little of what follows where that fits.
    final double least = math.min(620, math.max(440, size.height - 10));
    final height = (size.height * 0.88).clamp(least, 1200.0);
    final isLow = _isLow(size);
    final split = size.width * 0.385;
    return SizedBox(
      height: height,
      child: Stack(
        children: [
          light(Rect.fromLTWH(0, height * 0.32, size.width, height * 0.36)),
          glow,
          fade,
          if (ring != null) Positioned(left: split, right: 0, top: top + 24, bottom: 18, child: ring),
          Positioned(
            left: edge,
            width: split - edge,
            top: top + (isLow ? 72 : 84),
            bottom: isLow ? 24 : height * 0.1,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: SizedBox(width: split - edge, child: who),
            ),
          ),
          back,
        ],
      ),
    );
  }

  Widget _buildRing(BuildContext context, Person person, MediaServerClient? client, LightTone tone) {
    final size = MediaQuery.sizeOf(context);
    return PersonRing(
      titles: _ring,
      client: client,
      tone: tone,
      posterHeight: size.width < _narrow ? 230 : (size.height * 0.44).clamp(240.0, 560.0),
      onOpen: (title) => _openTitle(title.item),
      onTurn: (at) => _ringAt.value = at,
      onTakeOff: person.isMe ? (title) => unawaited(_takeOff(title)) : null,
    );
  }

  Widget _buildRingLight(Rect picture, {bool isOn = true}) => Positioned.fill(
    child: IgnorePointer(
      child: AnimatedOpacity(
        opacity: isOn ? 0.8 : 0,
        duration: const Duration(milliseconds: 900),
        child: FilmLight(picture: picture, page: _ringAt, lightAt: _lightAt, changes: _lit),
      ),
    ),
  );

  /// What they watched last, further down: the scene has its place at the top.
  Widget _buildRingBelow(BuildContext context, Person person, MediaServerClient? client, LightTone tone) {
    final size = MediaQuery.sizeOf(context);
    final height = size.width < _narrow ? 400.0 : (size.height * 0.64).clamp(400.0, 760.0);
    // Room around it for its light to go out.
    const above = 90.0, below = 60.0;
    return SizedBox(
      height: above + height + below,
      child: Stack(
        children: [
          // The light covers whatever it is let to, so no more than this.
          Positioned.fill(
            child: ClipRect(
              child: Stack(
                children: [_buildRingLight(Rect.fromLTWH(0, above + height * 0.4, size.width, height * 0.25))],
              ),
            ),
          ),
          Positioned(left: peopleEdge(context), top: 56, child: PeopleHeading(t.people.recent)),
          Positioned(left: 0, right: 0, top: above, height: height, child: _buildRing(context, person, client, tone)),
        ],
      ),
    );
  }

  /// Such as a television, whose pages are drawn large.
  static bool _isLow(Size size) => size.height < 640;

  Widget _buildBack(BuildContext context) {
    void leave() => Navigator.of(context).maybePop();
    return FocusableButton(
      useBackgroundFocus: true,
      autofocus: true,
      onPressed: leave,
      child: DecoratedBox(
        // Glass alone would be lost in a bright sky.
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: tokens(context).bg.withValues(alpha: _hasStage ? 0.5 : 0),
        ),
        child: GlassButton(
          onPressed: leave,
          size: 44,
          round: true,
          tooltip: t.common.back,
          child: const AppIcon(Symbols.arrow_back_rounded, fill: 1),
        ),
      ),
    );
  }

  Widget _buildWho(BuildContext context, PeopleBoard board, Person person, LightTone tone, {required bool compact}) {
    final tk = tokens(context);
    final hidden = person.isPrivate && !person.isMe;
    final since = _profile?.since;
    final line = _preview?.line ?? person.line;
    final about = [
      if (person.account case final account?) t.people.onAccount(name: account),
      if (since != null)
        t.people.since(date: DateFormat.yMMMM(LocaleSettings.currentLocale.intlLocaleName).format(since)),
    ];
    final title = hidden || person.now == null ? null : board.wholeTitleOf(person.now!.itemId);
    final isLow = _isLow(MediaQuery.sizeOf(context));
    final face = AnimatedBuilder(
      animation: _arrival,
      builder: (context, child) {
        final come = part(_arrival.value, 0, 0.7, Curves.easeOutBack);
        return Opacity(
          opacity: part(_arrival.value, 0, 0.3),
          child: Transform.scale(scale: 0.6 + 0.4 * come, child: child),
        );
      },
      child: PersonFace(
        person: person,
        size: compact || isLow ? 104 : 148,
        progress: progressOf(person, board),
        line: tone.line,
        flush: true,
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        face,
        SizedBox(height: compact || isLow ? 14 : 22),
        Rise(
          shown: _arrival,
          from: 0.12,
          child: Wrap(
            spacing: compact ? 12 : 18,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                person.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: tk.text,
                  fontSize: compact
                      ? 42
                      : isLow
                      ? 52
                      : 72,
                  height: 1.04,
                  fontWeight: FontWeight.w800,
                  letterSpacing: compact ? -1.2 : -2.4,
                ),
              ),
              if (person.isOwner) const OwnerTag(large: true),
            ],
          ),
        ),
        if (line != null && line.trim().isNotEmpty && !hidden) ...[
          const SizedBox(height: 10),
          Rise(
            shown: _arrival,
            from: 0.22,
            child: Text(
              line.trim(),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: tone.mark,
                fontSize: compact || isLow ? 17 : 21,
                height: 1.35,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
        SizedBox(height: compact || isLow ? 12 : 18),
        Rise(
          shown: _arrival,
          from: 0.32,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (person.now != null && !hidden)
                PersonNow(person: person, board: board, tone: tone)
              else
                Text(
                  person.isPrivate && person.isMe && person.latest == null
                      ? t.people.publicOff
                      : statusOf(person, board),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: tk.text.withValues(alpha: 0.9), fontSize: compact ? 15 : 17, height: 1.35),
                ),
              if (about.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  toBulletedString(about),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: tk.text.withValues(alpha: 0.64), fontSize: 14, height: 1.35),
                ),
              ],
              if (person.isMe) ...[
                const SizedBox(height: 20),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    if (board.keepsLooks && _profile != null)
                      _button(t.people.look.open, Symbols.palette_rounded, () => unawaited(_makeOver())),
                    _button(t.profiles.editProfile, Symbols.edit_rounded, () => unawaited(_edit())),
                    if (board.scenes != null && _profile != null && person.banner == null && _preview?.banner == null)
                      _button(t.people.banner.add, Symbols.animated_images_rounded, () => unawaited(_addBanner())),
                  ],
                ),
              ] else if (person.now != null && !person.now!.isMusic && title != null) ...[
                const SizedBox(height: 18),
                _button(
                  t.people.seeTitle(title: title.displayTitle),
                  Symbols.arrow_forward_rounded,
                  () => _openTitle(title),
                ),
              ],
            ],
          ),
        ),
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

  // Below it: everything they have watched, told.

  List<Widget> _buildRest(
    BuildContext context,
    PeopleBoard board,
    Person person,
    MediaServerClient? client,
    LightTone tone,
  ) {
    final edge = peopleEdge(context);
    Widget inset(Widget child, {double top = 64}) =>
        Padding(padding: EdgeInsets.fromLTRB(edge, top, edge, 0), child: child);
    if (person.isPrivate && !person.isMe) {
      return [
        inset(
          PeopleNote(
            icon: Symbols.lock_rounded,
            title: t.people.privateHint(name: person.name),
          ),
        ),
      ];
    }
    if (_gone) return [inset(PeopleNote(title: t.people.gone))];
    if (_failed && _profile == null) {
      return [inset(PeopleNote(title: t.people.failed, action: t.common.retry, onAction: () => unawaited(_load())))];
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
    final update = board.isOutdated ? inset(const PeopleUpdate(), top: 40) : null;
    if (profile.isEmpty) {
      return [
        ?update,
        inset(
          PeopleNote(
            icon: Symbols.movie_rounded,
            title: t.people.emptyProfile,
            hint: t.people.emptyProfileHint(name: person.name),
          ),
        ),
        ?switcher,
      ];
    }
    final me = person.isMe ? null : board.me;
    final hasClock = profile.hours.any((hour) => hour > Duration.zero);
    return [
      inset(_Numbers(profile: profile), top: 36),
      ?update,
      if (_hasStage && _ring.isNotEmpty) _buildRingBelow(context, person, client, tone),
      ?_buildShown(context, board, person, profile, client, tone, inset),
      ..._buildSeries(context, board, person, me, profile, client, tone, inset),
      if (me != null && (profile.alike != null || profile.shared.isNotEmpty))
        inset(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PeopleHeading(t.people.pair(name: person.name)),
              const SizedBox(height: 24),
              PersonPair(person: person, me: me, profile: profile, tone: tone),
            ],
          ),
          top: 72,
        ),
      _row('both', t.people.both, [for (final id in profile.shared) board.titleOf(id)], edge),
      _row('tips', t.people.tips(name: person.name), [for (final id in profile.tips) board.titleOf(id)], edge),
      if (hasClock || profile.genres.isNotEmpty || profile.days.isNotEmpty)
        inset(_buildHabits(profile, tone, hasClock: hasClock), top: 72),
      _row('favorites', t.people.favorites, [for (final id in profile.favorites) board.titleOf(id)], edge),
      ?switcher,
    ];
  }

  /// What they put up and what they have earned, beside each other where there
  /// is room.
  Widget? _buildShown(
    BuildContext context,
    PeopleBoard board,
    Person person,
    PersonProfile profile,
    MediaServerClient? client,
    LightTone tone,
    Widget Function(Widget child, {double top}) inset,
  ) {
    final picks = [for (final id in _preview?.picks ?? profile.picks) ?board.titleOf(id)];
    final badges = EarnedBadges.decode(profile.badges);
    final left = picks.isNotEmpty
        ? _section(
            person.isMe ? t.people.myPicks : t.people.picksOf(name: person.name),
            PersonPicks(titles: picks, client: client, tone: tone, onOpen: _openTitle),
            gap: 4,
          )
        : person.isMe && board.keepsLooks
        ? _section(
            t.people.myPicks,
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(t.people.addPicks, style: TextStyle(color: tokens(context).textMuted, fontSize: 15, height: 1.45)),
                const SizedBox(height: 16),
                _button(t.people.look.choose, Symbols.add_rounded, () => unawaited(_makeOver())),
              ],
            ),
          )
        : null;
    final right = badges.isEmpty
        ? null
        : _section(t.badges.title, _Shelf(badges: badges, isBeside: left != null), gap: 22);
    if (left == null && right == null) return null;
    return inset(
      LayoutBuilder(
        builder: (context, constraints) {
          if (left == null || right == null) return left ?? right!;
          if (constraints.maxWidth < 1000) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [left, const SizedBox(height: 44), right],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 13, child: left),
              const SizedBox(width: 40),
              Expanded(flex: 10, child: right),
            ],
          );
        },
      ),
      top: 72,
    );
  }

  static Widget _section(String title, Widget child, {double gap = 14}) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      PeopleHeading(title),
      SizedBox(height: gap),
      child,
    ],
  );

  List<Widget> _buildSeries(
    BuildContext context,
    PeopleBoard board,
    Person person,
    Person? me,
    PersonProfile profile,
    MediaServerClient? client,
    LightTone tone,
    Widget Function(Widget child, {double top}) inset,
  ) {
    final places = [
      for (final place in profile.series)
        if (board.titleOf(place.seriesId) case final series?) (place: place, series: series),
    ];
    if (places.isEmpty) return const [];
    final edge = peopleEdge(context);
    return [
      inset(PeopleHeading(t.people.series), top: 72),
      for (final (:place, :series) in _allSeries ? places : places.take(_fewSeries))
        Padding(
          padding: EdgeInsets.symmetric(horizontal: edge - SeriesTrack.outside),
          child: SeriesTrack(
            key: ValueKey(place.seriesId),
            place: place,
            series: series,
            client: client,
            person: person,
            me: me,
            tone: tone,
            onTap: () => _openTitle(series),
          ),
        ),
      if (places.length > _fewSeries && !_allSeries)
        inset(
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: _button(t.people.showAll, Symbols.expand_more_rounded, () => setState(() => _allSeries = true)),
          ),
          top: 18,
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
      padding: EdgeInsets.only(left: edge, right: edge, top: 44),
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

  /// When, what and on which days: side by side as far as there is room.
  Widget _buildHabits(PersonProfile profile, LightTone tone, {required bool hasClock}) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      final size = width >= 900 ? 340.0 : math.min(320.0, width);
      final clock = !hasClock
          ? null
          : _section(t.people.clock, PersonClock(hours: profile.hours, tone: tone, size: size), gap: 22);
      final tastes = profile.genres.isEmpty
          ? null
          : _section(t.people.genres, PersonTastes(genres: profile.genres, tone: tone, height: size + 22), gap: 0);
      final year = profile.days.isEmpty
          ? null
          : _section(t.people.year, PersonYear(days: profile.days, tone: tone), gap: 6);

      // Nothing to press, but a remote control has to get down here.
      Widget row(List<Widget> parts) => Focus(
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 72, children: parts),
      );
      if (width >= 1900 && clock != null && tastes != null && year != null) {
        return row([clock, Expanded(flex: 9, child: tastes), Expanded(flex: 10, child: year)]);
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 72,
        children: [
          if (width >= 900 && clock != null && tastes != null)
            row([clock, Expanded(child: tastes)])
          else ...[
            if (clock != null) Focus(child: clock),
            if (tastes != null) Focus(child: tastes),
          ],
          if (year != null) Focus(child: year),
        ],
      );
    },
  );
}

/// Hours, films and episodes, in figures that roll into place.
class _Numbers extends StatelessWidget {
  const _Numbers({required this.profile});

  final PersonProfile profile;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final number = NumberFormat.decimalPattern(LocaleSettings.currentLocale.intlLocaleName);
    (int, String) length(Duration time, String Function(int n) hours, String Function(int n) minutes) {
      final inMinutes = time > Duration.zero && time < const Duration(hours: 1);
      final n = inMinutes ? time.inMinutes : (time.inMinutes / 60).round();
      return (n, inMinutes ? minutes(n) : hours(n));
    }

    final parts = [
      length(profile.watched, (n) => t.people.hoursWatched(n: n), (n) => t.people.minutesWatched(n: n)),
      length(profile.thisWeek, (n) => t.people.hoursThisWeek(n: n), (n) => t.people.minutesThisWeek(n: n)),
      (profile.films, t.people.films(n: profile.films)),
      (profile.episodes, t.people.episodes(n: profile.episodes)),
    ];
    return Reveal(
      duration: const Duration(milliseconds: 1900),
      builder: (context, shown) => LayoutBuilder(
        builder: (context, constraints) {
          final narrow = constraints.maxWidth < 760;
          Widget cell(int i) => Rise(
            shown: shown,
            from: 0.07 * i,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: RollingNumber(
                    number.format(parts[i].$1),
                    shown: shown,
                    style: TextStyle(
                      color: tk.text,
                      fontSize: narrow ? 46 : 76,
                      fontWeight: FontWeight.w800,
                      letterSpacing: narrow ? -1 : -2,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  parts[i].$2,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: tk.text.withValues(alpha: 0.7), fontSize: narrow ? 14 : 16, height: 1.35),
                ),
              ],
            ),
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (narrow)
                for (final row in const [
                  [0, 1],
                  [2, 3],
                ])
                  Padding(
                    padding: const EdgeInsets.only(bottom: 18),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [for (final i in row) Expanded(child: cell(i))],
                    ),
                  )
              else
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [for (var i = 0; i < parts.length; i++) Expanded(child: cell(i))],
                ),
              if (profile.watched >= const Duration(hours: 24))
                Padding(
                  padding: EdgeInsets.only(top: narrow ? 0 : 14),
                  child: Rise(
                    shown: shown,
                    from: 0.5,
                    child: Text(
                      t.people.nonstop(time: formatDays(profile.watched)),
                      style: TextStyle(color: tk.text.withValues(alpha: 0.7), fontSize: narrow ? 14 : 16),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Their badges, dropped onto the page one after another.
class _Shelf extends StatelessWidget {
  const _Shelf({required this.badges, required this.isBeside});

  final EarnedBadges badges;

  /// With a fan of posters next to it, whose height it takes up.
  final bool isBeside;

  double _sizeIn(double width) {
    if (!isBeside || width < 380) return 72;
    // As large as they can be in the height of the fan.
    for (final size in const [116.0, 100.0, 86.0]) {
      final inRow = ((width + _gap) / (size + _gap)).floor();
      if ((badges.length / inRow).ceil() * (size + _gap) - _gap <= 280) return size;
    }
    return 72;
  }

  static const _gap = 22.0;

  @override
  Widget build(BuildContext context) => Reveal(
    duration: Duration(milliseconds: 900 + 90 * math.min(12, badges.length)),
    builder: (context, shown) =>
        LayoutBuilder(builder: (context, constraints) => _buildPins(shown, _sizeIn(constraints.maxWidth))),
  );

  Widget _buildPins(Animation<double> shown, double size) => Wrap(
    spacing: _gap,
    runSpacing: _gap,
    children: [
      for (final (i, badge) in badges.all.indexed)
        AnimatedBuilder(
          animation: shown,
          builder: (context, child) {
            final from = 0.55 * i / badges.length;
            final fall = part(shown.value, from, from + 0.45, Curves.bounceOut);
            return Opacity(
              opacity: part(shown.value, from, from + 0.12),
              child: Transform.translate(
                offset: Offset(0, -90 * (1 - fall)),
                child: Transform.rotate(angle: (i.isEven ? 0.5 : -0.5) * (1 - fall), child: child),
              ),
            );
          },
          child: BadgeSpot(badge.kind, earned: badge, size: size),
        ),
    ],
  );
}
