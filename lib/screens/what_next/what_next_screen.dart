import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../focus/focusable_button.dart';
import '../../focus/key_event_utils.dart';
import '../../i18n/server_names.dart';
import '../../i18n/strings.g.dart';
import '../../media/ids.dart';
import '../../media/media_item.dart';
import '../../media/media_server_client.dart';
import '../../providers/watch_state_store.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/formatters.dart';
import '../../utils/media_image_helper.dart';
import '../../utils/media_navigation_helper.dart';
import '../../utils/provider_extensions.dart';
import '../../utils/video_player_navigation.dart';
import '../../watch_together/widgets/cinema_screen.dart' show StageLabel;
import '../../what_next/what_next.dart';
import '../../widgets/app_bar_back_button.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/home_stage.dart';
import '../../widgets/optimized_media_image.dart';
import 'film_case.dart';
import 'film_ticket.dart';
import 'watchlist_button.dart';

/// The page a film ends on. Its picture shrinks into a ticket, and the films
/// that go well after it light up, each for its own reason.
class WhatNextScreen extends StatefulWidget {
  const WhatNextScreen({super.key, required this.next});

  final WhatNext next;

  /// Starts black, as the film ended, so it needs no way in of its own.
  static Route<void> route(WhatNext next) => PageRouteBuilder<void>(
    pageBuilder: (context, _, _) => WhatNextScreen(next: next),
    transitionsBuilder: (context, animation, _, child) => FadeTransition(opacity: animation, child: child),
    transitionDuration: Duration.zero,
    reverseTransitionDuration: const Duration(milliseconds: 220),
  );

  /// Fetches what the page shows first, while the credits still roll.
  static void precache(BuildContext context, WhatNext next) {
    final window = MediaQuery.sizeOf(context);
    unawaited(_fetchPicture(context, next.film, window));
    unawaited(_fetchPicture(context, next.picks.first.film, _pictureSize(window)));
  }

  static Future<void> _fetchPicture(BuildContext context, MediaItem film, Size size) => OptimizedMediaImage.precache(
    context,
    client: context.tryGetMediaClientForServer(serverIdOrNull(film.serverId)),
    imagePath: _artOf(film),
    width: size.width,
    height: size.height,
    imageType: ImageType.art,
  );

  static String? _artOf(MediaItem film) => film.heroArtCandidates(containerAspectRatio: 16 / 9).firstOrNull;

  static bool _isTall(Size window) => window.width < 720;

  /// The picture of the chosen film: in its own shape at the right of a wide
  /// window, across the top of a tall one.
  static Size _pictureSize(Size window) => _isTall(window)
      ? Size(window.width, math.min(window.width * 1.15, window.height * 0.54))
      : Size(math.min(window.width, math.max(window.height * 16 / 9, window.width * 0.74)), window.height);

  @override
  State<WhatNextScreen> createState() => _WhatNextScreenState();
}

class _WhatNextScreenState extends State<WhatNextScreen> with SingleTickerProviderStateMixin {
  static const _posterGap = 14.0;

  late final _entrance = AnimationController(vsync: this, duration: const Duration(milliseconds: 2100));
  late final _glow = _part(0, 0.14);
  late final _flight = _part(0.24, 0.58, Easing.emphasizedDecelerate);
  late final _printed = _part(0.5, 0.68);
  late final _picture = _part(0.42, 0.8);
  late final _words = _part(0.56, 0.86);
  final _ticketPicture = GlobalKey();
  final _playFocus = FocusNode(debugLabel: 'what_next_play');

  /// Where the film's picture lands; null until the first frame is laid out.
  Rect? _landing;
  int _chosen = 0;
  bool _leaving = false;
  Timer? _clock;

  List<NextPick> get _picks => widget.next.picks;

  CurvedAnimation _part(double begin, double end, [Curve curve = Curves.easeOutCubic]) => CurvedAnimation(
    parent: _entrance,
    curve: Interval(begin, end, curve: curve),
  );

  @override
  void initState() {
    super.initState();
    // Films end a minute later with every minute spent on the page.
    _clock = Timer.periodic(const Duration(seconds: 20), (_) {
      // ignore: no-empty-block - the time is read while building
      setState(() {});
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _enter());
  }

  /// The window can still turn: a phone leaves the film's landscape here.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    WidgetsBinding.instance.addPostFrameCallback((_) => _findLanding());
  }

  void _findLanding() {
    if (!mounted) return;
    final box = _ticketPicture.currentContext?.findRenderObject() as RenderBox?;
    final page = context.findRenderObject() as RenderBox?;
    if (box == null || page == null) return;
    final landing = box.localToGlobal(Offset.zero, ancestor: page) & box.size;
    if (landing != _landing) setState(() => _landing = landing);
  }

  void _enter() {
    if (!mounted) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _entrance.value = 1;
    } else {
      unawaited(_entrance.forward().orCancel.catchError((Object _) {}));
    }
    unawaited(_fetchPictures());
  }

  /// One by one: the first must not wait for those that may never be chosen.
  Future<void> _fetchPictures() async {
    final size = WhatNextScreen._pictureSize(MediaQuery.sizeOf(context));
    for (final pick in _picks) {
      if (!mounted) return;
      await WhatNextScreen._fetchPicture(context, pick.film, size);
    }
  }

  @override
  void dispose() {
    _clock?.cancel();
    for (final part in [_glow, _flight, _printed, _picture, _words]) {
      part.dispose();
    }
    _entrance.dispose();
    _playFocus.dispose();
    super.dispose();
  }

  MediaServerClient? _clientOf(MediaItem film) => context.tryGetMediaClientForServer(serverIdOrNull(film.serverId));

  void _choose(int index) {
    if (index != _chosen) setState(() => _chosen = index);
  }

  Future<void> _play(MediaItem film) async {
    if (_leaving) return;
    _leaving = true;
    try {
      // In the place of this page, or the way back would lead through every
      // film of the evening.
      await navigateToVideoPlayer(context, metadata: film, usePushReplacement: true);
    } finally {
      _leaving = false;
    }
  }

  void _open(MediaItem film) => unawaited(navigateToMediaItem(context, film));

  @override
  Widget build(BuildContext context) {
    final window = MediaQuery.sizeOf(context);
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (_, event) => handleBackKeyNavigation(context, event),
      child: Scaffold(
        backgroundColor: tokens(context).bg,
        body: Stack(
          fit: StackFit.expand,
          children: [
            FadeTransition(
              opacity: _picture,
              child: _Artwork(film: _picks[_chosen].film, client: _clientOf(_picks[_chosen].film), window: window),
            ),
            WhatNextScreen._isTall(window) ? _buildTall(context, window) : _buildWide(context, window),
            _buildFlight(window),
          ],
        ),
      ),
    );
  }

  Widget _buildTop(BuildContext context, {required double height, required double maxWidth}) => Row(
    children: [
      FadeTransition(
        opacity: _printed,
        child: const AppBarBackButton(style: BackButtonStyle.plain),
      ),
      const SizedBox(width: 4),
      Flexible(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: AnimatedBuilder(
            animation: _flight,
            builder: (context, _) => FilmTicket(
              film: widget.next.film,
              client: _clientOf(widget.next.film),
              pictureKey: _ticketPicture,
              printed: _printed,
              hasPicture: _flight.isCompleted,
              height: height,
            ),
          ),
        ),
      ),
    ],
  );

  /// The film's picture on its way from the screen into the ticket.
  Widget _buildFlight(Size window) => IgnorePointer(
    child: AnimatedBuilder(
      animation: _entrance,
      builder: (context, child) {
        final landing = _landing;
        if (landing == null || _flight.isCompleted) return const SizedBox.shrink();
        final way = _flight.value;
        return Stack(
          children: [
            Positioned.fromRect(
              rect: Rect.lerp(Offset.zero & window, landing, way)!,
              child: Opacity(
                // A screen that still glows after the film.
                opacity: _glow.value * (0.62 + 0.38 * way),
                child: ClipRRect(borderRadius: BorderRadius.circular(FilmTicket.pictureRadius * way), child: child),
              ),
            ),
          ],
        );
      },
      child: FittedBox(
        fit: BoxFit.cover,
        alignment: kBackdropFocus,
        clipBehavior: Clip.hardEdge,
        child: OptimizedMediaImage(
          client: _clientOf(widget.next.film),
          imagePath: WhatNextScreen._artOf(widget.next.film),
          width: window.width,
          height: window.height,
          imageType: ImageType.art,
          alignment: kBackdropFocus,
          fadeInDuration: Duration.zero,
          placeholder: (_, _) => const SizedBox.shrink(),
          errorWidget: (_, _, _) => const SizedBox.shrink(),
        ),
      ),
    ),
  );

  Widget _buildWide(BuildContext context, Size window) {
    final padding = MediaQuery.paddingOf(context);
    final low = window.height < 480;
    final gutter = low ? 24.0 : kHomeGutter;
    final width = window.width - padding.horizontal - 2 * gutter;
    final gap = low ? 16.0 : 40.0;
    final detailsWidth = math.min(560.0, width * (low ? 0.53 : 0.46));
    final count = _picks.length;
    // The chosen case is a little larger than the others.
    final each =
        (width - detailsWidth - gap - _posterGap * (count - 1)) /
        (FilmCase.widthOf(1, chosen: true) + FilmCase.widthOf(1, chosen: false) * (count - 1));
    final poster = math.min(each, low ? window.height * 0.30 : math.min(172.0, window.height * 0.23));
    final details = SizedBox(
      width: detailsWidth,
      child: _buildDetails(context, centered: false, low: low, summaryLines: window.height < 640 ? 2 : 3),
    );
    return SingleChildScrollView(
      padding: EdgeInsets.only(left: padding.left, right: padding.right),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: window.height),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(gutter - 16, math.max(padding.top, low ? 0 : 14) + 8, gutter, 24),
              child: _buildTop(context, height: low ? 54 : 68, maxWidth: 440),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(gutter, 0, gutter, math.max(padding.bottom, low ? 14 : 34)),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Padding(padding: const EdgeInsets.only(bottom: 4), child: details),
                  SizedBox(width: gap),
                  Flexible(child: _buildCases(context, poster)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTall(BuildContext context, Size window) {
    final padding = MediaQuery.paddingOf(context);
    return SingleChildScrollView(
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: window.height),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(4, math.max(padding.top, 10) + 4, 16, 48),
              child: _buildTop(context, height: 60, maxWidth: 440),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: _buildDetails(context, centered: true, low: false, summaryLines: 2),
                ),
                const SizedBox(height: 26),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  clipBehavior: Clip.none,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: _buildCases(context, (window.width * 0.29).clamp(108, 150)),
                ),
                SizedBox(height: math.max(padding.bottom, 8) + 10),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCases(BuildContext context, double width) => Row(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      for (final (i, pick) in _picks.indexed)
        Padding(
          key: ValueKey(pick.film.globalKey),
          padding: EdgeInsets.only(left: i == 0 ? 0 : _posterGap),
          child: _Rising(
            entrance: _entrance,
            from: 0.52 + 0.08 * i,
            child: FilmCase(
              film: pick.film,
              client: _clientOf(pick.film),
              reason: _reasonOf(pick),
              width: width,
              chosen: i == _chosen,
              onFocused: () => _choose(i),
              onPressed: () => i == _chosen ? _open(pick.film) : _choose(i),
            ),
          ),
        ),
    ],
  );

  Widget _buildDetails(BuildContext context, {required bool centered, required bool low, required int summaryLines}) {
    final pick = _picks[_chosen];
    final film = context.withFreshWatchState(pick.film);
    final buttonHeight = low
        ? 42.0
        : centered
        ? 50.0
        : 52.0;
    final play = FocusableButton(
      focusNode: _playFocus,
      autofocus: true,
      useBackgroundFocus: true,
      onPressed: () => unawaited(_play(film)),
      child: AuroraButton(
        height: buttonHeight,
        expand: centered,
        onPressed: () => unawaited(_play(film)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const AppIcon(Symbols.play_arrow_rounded, fill: 1, size: 28),
            const SizedBox(width: 8),
            Flexible(child: Text(playLabelOf(film), maxLines: 1, overflow: TextOverflow.ellipsis)),
          ],
        ),
      ),
    );
    final more = FocusableButton(
      useBackgroundFocus: true,
      onPressed: () => _open(film),
      child: GlassButton(
        size: buttonHeight,
        expand: centered,
        onPressed: () => _open(film),
        child: Text(t.cinema.moreInfo, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    );
    final want = WatchlistButton(film: film, size: buttonHeight);
    return FadeTransition(
      opacity: _words,
      child: SlideTransition(
        position: Tween(begin: const Offset(0, 0.06), end: Offset.zero).animate(_words),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: centered ? CrossAxisAlignment.stretch : CrossAxisAlignment.start,
          children: [
            // They stay where they are while the text above them changes.
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 520),
              reverseDuration: const Duration(milliseconds: 140),
              // Once the old ones are gone: two titles over each other read as
              // neither.
              switchInCurve: const Interval(0.27, 1, curve: Curves.easeOut),
              switchOutCurve: Curves.easeIn,
              layoutBuilder: (current, previous) => Stack(
                alignment: centered ? Alignment.bottomCenter : Alignment.bottomLeft,
                children: [...previous, ?current],
              ),
              child: _Words(
                key: ValueKey(film.globalKey),
                film: film,
                client: _clientOf(film),
                reason: _reasonOf(pick),
                icon: _iconOf(pick.reason),
                centered: centered,
                low: low,
                summaryLines: summaryLines,
              ),
            ),
            SizedBox(height: low ? 14 : 22),
            if (centered) ...[
              play,
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(child: more),
                  want,
                ],
              ),
            ] else
              Wrap(runSpacing: 10, children: [play, const SizedBox(width: 12), more, want]),
          ],
        ),
      ),
    );
  }

  static String _reasonOf(NextPick pick) {
    final name = pick.name ?? '';
    return switch (pick.reason) {
      NextReason.sequel => t.whatNext.sequel,
      NextReason.saga => t.whatNext.saga,
      NextReason.alike => t.whatNext.alike(title: name),
      NextReason.genre => t.whatNext.genre(genre: serverNameInAppLanguage(name)),
      NextReason.watchlist => t.whatNext.watchlist,
      NextReason.director => t.whatNext.director(name: name),
      NextReason.cast => t.whatNext.cast(name: name),
    };
  }

  static IconData _iconOf(NextReason reason) => switch (reason) {
    NextReason.sequel || NextReason.saga => Symbols.auto_stories_rounded,
    NextReason.alike || NextReason.genre => Symbols.auto_awesome_rounded,
    NextReason.watchlist => Symbols.bookmark_rounded,
    NextReason.director => Symbols.movie_rounded,
    NextReason.cast => Symbols.person_rounded,
  };
}

/// The chosen film's picture, sunk into the page where words and posters are.
class _Artwork extends StatelessWidget {
  const _Artwork({required this.film, required this.client, required this.window});

  final MediaItem film;
  final MediaServerClient? client;
  final Size window;

  @override
  Widget build(BuildContext context) {
    final bg = tokens(context).bg;
    final tall = WhatNextScreen._isTall(window);
    final size = WhatNextScreen._pictureSize(window);
    LinearGradient shade(Alignment begin, Alignment end, List<double> depths, List<double> stops) => LinearGradient(
      begin: begin,
      end: end,
      colors: [for (final depth in depths) bg.withValues(alpha: depth)],
      stops: stops,
    );
    return Align(
      alignment: Alignment.topRight,
      child: SizedBox.fromSize(
        size: size,
        child: Stack(
          fit: StackFit.expand,
          children: [
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 700),
              switchInCurve: Curves.easeInOut,
              switchOutCurve: Curves.easeInOut,
              layoutBuilder: (current, previous) => Stack(fit: StackFit.expand, children: [...previous, ?current]),
              child: OptimizedMediaImage(
                key: ValueKey(film.globalKey),
                client: client,
                imagePath: WhatNextScreen._artOf(film),
                width: size.width,
                height: size.height,
                imageType: ImageType.art,
                alignment: kBackdropFocus,
                placeholder: (_, _) => const SizedBox.shrink(),
                errorWidget: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
            for (final gradient in [
              shade(Alignment.topCenter, Alignment.bottomCenter, const [0.7, 0], const [0, 0.3]),
              if (tall)
                shade(Alignment.topCenter, Alignment.bottomCenter, const [0, 0.86, 1], const [0.34, 0.86, 1])
              else ...[
                shade(Alignment.topCenter, Alignment.bottomCenter, const [0, 0.82, 1], const [0.3, 0.78, 1]),
                shade(Alignment.centerLeft, Alignment.centerRight, const [1, 0.72, 0], const [0, 0.3, 0.68]),
              ],
            ])
              // A pixel past the picture, which mostly ends inside one.
              Positioned(
                left: -1,
                top: 0,
                right: 0,
                bottom: -1,
                child: DecoratedBox(decoration: BoxDecoration(gradient: gradient)),
              ),
          ],
        ),
      ),
    );
  }
}

/// Why, what, and until when.
class _Words extends StatelessWidget {
  const _Words({
    super.key,
    required this.film,
    required this.client,
    required this.reason,
    required this.icon,
    required this.centered,
    required this.low,
    required this.summaryLines,
  });

  final MediaItem film;
  final MediaServerClient? client;
  final String reason;
  final IconData icon;
  final bool centered;
  final bool low;
  final int summaryLines;

  String? _endOf(BuildContext context) {
    final length = film.durationMs;
    if (length == null) return null;
    final left = film.hasActiveProgress ? length - film.viewOffsetMs! : length;
    return t.videoControls.endsAt(
      time: formatClockTime(
        DateTime.now().add(Duration(milliseconds: left)),
        is24Hour: MediaQuery.alwaysUse24HourFormatOf(context),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final logoSize = low
        ? const Size(400, 56)
        : centered
        ? const Size(280, 76)
        : const Size(400, 110);
    final name = film.displayTitle;
    final title = Text(
      name,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      textAlign: centered ? TextAlign.center : TextAlign.start,
      style: TextStyle(
        color: tk.text,
        // Smaller for a long one, so that two lines hold it.
        fontSize:
            (low
                ? 28
                : centered
                ? 34
                : 50) *
            (name.length <= 24
                ? 1
                : name.length <= 42
                ? 0.8
                : 0.62),
        height: 1.06,
        fontWeight: FontWeight.w800,
        letterSpacing: low || centered ? -0.8 : -1.5,
      ),
    );
    final summary = film.summary;
    final end = _endOf(context);
    final fontSize = low || centered ? 13.0 : 14.0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: centered ? CrossAxisAlignment.center : CrossAxisAlignment.start,
      children: [
        StageLabel(text: reason, icon: AppIcon(icon, fill: 1, size: 15)),
        SizedBox(height: low ? 8 : 14),
        if (film.clearLogoPath case final logo?)
          ClearLogoImage(
            client: client,
            logoPath: logo,
            width: logoSize.width,
            height: logoSize.height,
            fallbackWidth: 560,
            alignment: centered ? Alignment.bottomCenter : Alignment.bottomLeft,
            fallbackBuilder: (_) => title,
          )
        else
          title,
        SizedBox(height: low ? 8 : 14),
        Wrap(
          spacing: 12,
          runSpacing: 6,
          alignment: centered ? WrapAlignment.center : WrapAlignment.start,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            MediaFacts(item: film, fontSize: fontSize, maxGenres: centered || low ? 1 : 2, centered: centered),
            if (end != null)
              Text(
                end,
                style: TextStyle(color: tk.text, fontSize: fontSize, fontWeight: FontWeight.w700),
              ),
          ],
        ),
        if (!low && !centered && summary != null && summary.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            summary,
            maxLines: summaryLines,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: tk.text.withValues(alpha: 0.78), fontSize: 15, height: 1.5),
          ),
        ],
      ],
    );
  }
}

/// Comes up out of the dark once [entrance] is at [from].
class _Rising extends StatefulWidget {
  const _Rising({required this.entrance, required this.from, required this.child});

  final Animation<double> entrance;
  final double from;
  final Widget child;

  @override
  State<_Rising> createState() => _RisingState();
}

class _RisingState extends State<_Rising> {
  late final _curve = CurvedAnimation(
    parent: widget.entrance,
    curve: Interval(widget.from, math.min(1, widget.from + 0.24), curve: Curves.easeOutCubic),
  );

  @override
  void dispose() {
    _curve.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _curve,
    child: AnimatedBuilder(
      animation: _curve,
      builder: (context, child) => Transform.translate(offset: Offset(0, 26 * (1 - _curve.value)), child: child),
      child: widget.child,
    ),
  );
}
