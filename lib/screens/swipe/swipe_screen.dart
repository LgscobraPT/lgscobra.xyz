import 'dart:async';
import 'dart:math' as math;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../i18n/server_names.dart';
import '../../i18n/strings.g.dart';
import '../../media/media_item.dart';
import '../../media/media_item_types.dart';
import '../../media/media_kind.dart';
import '../../media/media_server_client.dart';
import '../../media/time_pick.dart';
import '../../navigation/profile_navigation_scope.dart';
import '../../profiles/active_profile_provider.dart';
import '../../providers/hidden_libraries_provider.dart';
import '../../providers/libraries_provider.dart';
import '../../services/connectivity_probe.dart';
import '../../services/jellyfin_client.dart';
import '../../services/settings_service.dart';
import '../../swipe/clip_player.dart';
import '../../swipe/clip_reel.dart';
import '../../swipe/film_light.dart';
import '../../swipe/title_feed.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/app_logger.dart';
import '../../utils/connectivity_link_type.dart';
import '../../utils/media_image_helper.dart';
import '../../utils/media_navigation_helper.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/optimized_media_image.dart';
import '../profile/viewer_accounts.dart';
import '../video_player/wakelock_controller.dart';
import 'swipe_layout.dart';
import 'swipe_page.dart';

/// Opens the page where every swipe shows a piece of another title.
Future<void> openSwipe(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SwipeScreen()));

/// Where the titles come from, and the libraries one can keep to.
typedef SwipeSource = ({
  TimedTitlesSource source,
  MediaServerClient? client,
  List<({String id, String name})> libraries,
  Future<List<PreviewStream>> Function(MediaItem title, {required int smallKbps}) streamsOf,
});

/// One title fills the page, with a piece of it playing in a room it lights;
/// a swipe brings the next.
class SwipeScreen extends StatefulWidget {
  const SwipeScreen({super.key, this.load, this.createPlayer, this.random});

  /// Replaces the server, the player and chance in tests.
  final Future<SwipeSource> Function()? load;
  final Future<ClipPlayer> Function()? createPlayer;
  final math.Random? random;

  @override
  State<SwipeScreen> createState() => _SwipeScreenState();
}

class _SwipeScreenState extends State<SwipeScreen> with RouteAware, WidgetsBindingObserver {
  /// How many titles are remembered as shown, so that another day starts with
  /// others.
  static const _memory = 400;

  final ValueNotifier<double> _page = ValueNotifier(0);
  final ValueNotifier<int> _lit = ValueNotifier(0);

  /// What the stills shine with, and the films while they play.
  final Map<String, LightField?> _stillLights = {};
  final Map<String, LightField> _filmLights = {};
  final WakelockController _wakelock = WakelockController();
  late final List<String> _shown = [...?SettingsService.instanceOrNull?.read(SettingsService.swipeShown)];
  late PageController _pages = _newPages();

  SwipeSource? _source;
  TitleFeed? _feed;
  ClipReel? _reel;
  ReelClip? _watched;
  String? _library;
  int _index = 0;
  bool _failed = false;
  bool _sound = false;

  /// Whether the phone is on mobile data; null until it has said.
  bool? _metered;
  bool _covered = false;
  bool _away = false;
  StreamSubscription<List<ConnectivityResult>>? _links;
  RouteObserver<PageRoute<dynamic>>? _routes;

  bool get _hasClips => widget.createPlayer != null || TextureClipPlayer.isSupported;

  static bool get _allowsMobileData => SettingsService.instanceOrNull?.read(SettingsService.swipeOnMobileData) ?? false;

  static bool get _isKnown => SettingsService.instanceOrNull?.read(SettingsService.swipeKnown) ?? true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_hasClips) {
      _links = ConnectivityProbe.changes.listen(_onLink);
      unawaited(ConnectivityProbe.check().then(_onLink));
    }
    unawaited(_load());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final routes = ProfileNavigationScope.maybeOf(context)?.routeObserver;
    final route = ModalRoute.of(context);
    if (routes == _routes || route is! PageRoute) return;
    _routes?.unsubscribe(this);
    _routes = routes?..subscribe(this, route);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _routes?.unsubscribe(this);
    unawaited(_links?.cancel());
    _watch(null);
    _remember();
    _feed?.dispose();
    _reel?.dispose();
    _pages.dispose();
    _page.dispose();
    _lit.dispose();
    super.dispose();
  }

  PageController _newPages() {
    final pages = PageController();
    pages.addListener(() => _page.value = pages.page ?? 0);
    return pages;
  }

  void _onLink(List<ConnectivityResult> links) {
    if (!mounted) return;
    setState(() => _metered = links.isCellularOnly);
    _applyLink();
  }

  void _applyLink() => _reel?.enabled = _metered != null && (!_metered! || _allowsMobileData);

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final source = _source ??= await (widget.load ?? _ask)();
      if (!mounted) return;
      _start(source);
    } catch (error, stackTrace) {
      appLogger.w('Nothing to swipe through', error: error, stackTrace: stackTrace);
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<SwipeSource> _ask() async {
    final profiles = context.read<ActiveProfileProvider>();
    final libraries = context.read<LibrariesProvider>().libraries;
    final hidden = context.read<HiddenLibrariesProvider>().hiddenLibraryKeys;
    final account = accountOf(profiles, profiles.active);
    final client = account == null ? null : await clientFor(context, account);
    if (client == null) throw StateError('No server to ask');
    return (
      source: client,
      client: client,
      libraries: [
        for (final library in libraries)
          if (library.kind == MediaKind.movie || library.kind == MediaKind.show)
            if (!library.hidden && !hidden.contains(library.globalKey)) (id: library.id, name: library.title),
      ],
      streamsOf: (MediaItem title, {required int smallKbps}) => client.resolvePreviewStreams(
        title,
        smallWidth: smallKbps < 1000 ? 640 : 854,
        smallKbps: smallKbps,
        // Past the opening song of an episode, and into the story of a film.
        into: title.isShow ? 0.35 : 0.2,
      ),
    );
  }

  /// Begins anew with the chosen library, or all of them.
  void _start(SwipeSource source) {
    _watch(null);
    _feed?.dispose();
    _reel?.dispose();
    if (_pages.hasClients) {
      final old = _pages;
      _pages = _newPages();
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
    _page.value = 0;
    _index = 0;
    final feed = _feed = TitleFeed(
      source: source.source,
      libraries: [if (_library case final library?) library else ...source.libraries.map((library) => library.id)],
      shown: _shown.toSet(),
      random: widget.random,
    );
    final reel = _reel = !_hasClips
        ? null
        : (ClipReel(
            createPlayer: widget.createPlayer ?? TextureClipPlayer.create,
            streamsOf: source.streamsOf,
            onLight: _light,
            onTooHeavy: feed.putOff,
          )..sound = _sound);
    _applyLink();
    if (_covered || _away) reel?.close();
    var started = false;
    feed.addListener(() {
      if (!mounted || feed != _feed) return;
      reel?.titles = feed.titles;
      if (!started && feed.titles.isNotEmpty) {
        started = true;
        _arrive(0);
      }
      setState(() {});
    });
    unawaited(feed.load());
    setState(() {});
  }

  /// The page at [index] is in front.
  void _arrive(int index) {
    final titles = _feed!.titles;
    _index = index;
    _feed!.reach(index);
    _reel?.show(titles, index);
    _watch(_reel?.clipOf(titles[index]));
    final id = titles[index].id;
    _shown
      ..remove(id)
      ..add(id);
    if (_shown.length > _memory) _shown.removeRange(0, _shown.length - _memory);
    if (index % 8 == 7) _remember();
    // The stills that come next, before anyone sees a page without one.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      for (final title in _feed!.titles.skip(_index).take(3)) {
        unawaited(_prepare(title));
      }
    });
  }

  void _onPageChanged(int index) {
    unawaited(HapticFeedback.selectionClick());
    if (!_isKnown) unawaited(SettingsService.instance.write(SettingsService.swipeKnown, true));
    setState(() => _arrive(index));
  }

  void _remember() =>
      unawaited(SettingsService.instanceOrNull?.write(SettingsService.swipeShown, List.of(_shown)) ?? Future.value());

  void _watch(ReelClip? clip) {
    if (clip == _watched) return;
    _watched?.removeListener(_follow);
    _watched = clip?..addListener(_follow);
    _follow();
  }

  void _follow() {
    // The screen stays on for as long as something plays, which is never
    // longer than one piece without a swipe.
    unawaited(_wakelock.setEnabled(_watched?.state == ClipState.playing));
    _lit.value++;
  }

  void _light(MediaItem title, LightField light) {
    if (!mounted) return;
    _filmLights[title.globalKey] = light;
    _lit.value++;
  }

  LightField? _lightAt(int page) {
    final titles = _feed?.titles ?? const [];
    if (page < 0 || page >= titles.length) return null;
    final title = titles[page];
    final film = _reel?.clipOf(title).showsFilm ?? false ? _filmLights[title.globalKey] : null;
    return film ?? _stillLights[title.globalKey];
  }

  Future<void> _prepare(MediaItem title) async {
    final client = _source?.client;
    final layout = SwipeLayout.of(context);
    final still = stillOf(title);
    await OptimizedMediaImage.precache(
      context,
      client: client,
      imagePath: still,
      width: layout.picture.width,
      height: layout.picture.height,
      imageType: ImageType.art,
    );
    if (!mounted || _stillLights.containsKey(title.globalKey)) return;
    final url = MediaImageHelper.getOptimizedImageUrl(
      client: client,
      thumbPath: still,
      maxWidth: layout.picture.width,
      maxHeight: layout.picture.height,
      pixelRatio: MediaImageHelper.artworkPixelRatio(context, imageType: ImageType.art),
      imageType: ImageType.art,
    );
    if (url.isEmpty) return;
    _stillLights[title.globalKey] = null;
    // Small, but the same file as the still.
    final light = await lightOf(MediaImageHelper.serverArtworkProvider(imageUrl: url, memWidth: 64, memHeight: 36));
    if (!mounted) return;
    _stillLights[title.globalKey] = light;
    _lit.value++;
  }

  /// Another page takes over, such as the film itself: it needs the decoders.
  @override
  void didPushNext() {
    _covered = true;
    _reel?.close();
  }

  @override
  void didPopNext() {
    _covered = false;
    if (!_away) _reel?.reopen();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Inactive is the notification shade, with the page still in sight.
    if (state == AppLifecycleState.inactive) return;
    _away = state != AppLifecycleState.resumed;
    if (_away) {
      _reel?.close();
      _remember();
    } else if (!_covered) {
      _reel?.reopen();
    }
  }

  void _keepTo(String? library) {
    if (library == _library) return;
    _library = library;
    _start(_source!);
  }

  void _toggleSound() => setState(() {
    _sound = !_sound;
    _reel?.sound = _sound;
  });

  Future<void> _playOnMobileData() async {
    await SettingsService.instance.write(SettingsService.swipeOnMobileData, true);
    if (!mounted) return;
    setState(_applyLink);
  }

  @override
  Widget build(BuildContext context) {
    final layout = SwipeLayout.of(context);
    final titles = _feed?.titles ?? const <MediaItem>[];
    return Scaffold(
      backgroundColor: tokens(context).bg,
      body: Stack(
        fit: StackFit.expand,
        children: [
          FilmLight(picture: layout.picture, page: _page, lightAt: _lightAt, changes: _lit),
          if (titles.isEmpty)
            _buildEmpty(context)
          else
            PageView.builder(
              key: ObjectKey(_feed),
              controller: _pages,
              scrollDirection: Axis.vertical,
              itemCount: titles.length,
              onPageChanged: _onPageChanged,
              itemBuilder: (context, index) => _buildPage(layout, titles[index], index),
            ),
          Positioned(
            left: layout.gutter,
            right: 0,
            top: layout.bar.top,
            height: layout.bar.height,
            child: _buildBar(context, layout),
          ),
          if (titles.length > 1 && !layout.wide)
            Positioned(
              left: 0,
              right: 0,
              bottom: MediaQuery.paddingOf(context).bottom + 8,
              child: SwipeHint(visible: _index == 0 && !_isKnown),
            ),
        ],
      ),
    );
  }

  Widget _buildPage(SwipeLayout layout, MediaItem title, int index) => SwipePage(
    key: ValueKey(title.globalKey),
    title: title,
    client: _source?.client,
    layout: layout,
    page: _page,
    index: index,
    clip: _reel?.clipOf(title),
    onTapPicture: _reel == null || index != _index ? null : _reel!.toggle,
    sound: _reel?.enabled ?? false ? _sound : null,
    onSound: _toggleSound,
    onPlayAnyway: _reel == null || !(_metered ?? false) || _allowsMobileData
        ? null
        : () => unawaited(_playOnMobileData()),
    onPlay: () => unawaited(navigateToMediaItem(context, title, playDirectly: true)),
    onDetails: () => unawaited(navigateToMediaItemDetails(context, title)),
  );

  Widget _buildBar(BuildContext context, SwipeLayout layout) {
    void leave() => Navigator.of(context).maybePop();
    final libraries = _source?.libraries ?? const [];
    return Row(
      children: [
        GlassButton(
          onPressed: leave,
          size: layout.bar.height,
          round: true,
          tooltip: t.common.back,
          child: const AppIcon(Symbols.arrow_back_rounded, fill: 1),
        ),
        const SizedBox(width: 12),
        if (libraries.length > 1)
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.only(right: layout.gutter),
              child: Row(
                children: [
                  _LibraryChip(label: t.swipe.everything, selected: _library == null, onSelected: () => _keepTo(null)),
                  for (final (:id, :name) in libraries)
                    _LibraryChip(
                      label: serverNameInAppLanguage(name),
                      selected: _library == id,
                      onSelected: () => _keepTo(id),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildEmpty(BuildContext context) {
    final failed = _failed || (_feed?.failed ?? false);
    if (!failed && !(_feed?.isEmpty ?? false)) return const Center(child: CircularProgressIndicator());
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              failed ? t.timePick.failed : t.swipe.nothing,
              textAlign: TextAlign.center,
              style: TextStyle(color: tokens(context).text, fontSize: 20, height: 1.3, fontWeight: FontWeight.w700),
            ),
            if (failed) ...[
              const SizedBox(height: 18),
              AuroraButton(onPressed: () => unawaited(_load()), child: Text(t.common.retry)),
            ],
          ],
        ),
      ),
    );
  }
}

class _LibraryChip extends StatelessWidget {
  const _LibraryChip({required this.label, required this.selected, required this.onSelected});

  final String label;
  final bool selected;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onSelected,
        child: AnimatedContainer(
          duration: tk.normal,
          height: 36,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            gradient: selected ? tk.aurora : null,
            border: selected ? tk.auroraRim : null,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Text(
            label,
            maxLines: 1,
            style: TextStyle(
              color: selected ? tk.onAurora : tk.text.withValues(alpha: 0.72),
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}
