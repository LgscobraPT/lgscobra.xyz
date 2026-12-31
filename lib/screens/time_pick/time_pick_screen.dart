import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../focus/focusable_button.dart';
import '../../focus/focusable_wrapper.dart';
import '../../focus/key_event_utils.dart';
import '../../i18n/strings.g.dart';
import '../../media/media_item.dart';
import '../../media/media_item_types.dart';
import '../../media/media_kind.dart';
import '../../media/media_server_client.dart';
import '../../media/time_pick.dart';
import '../../mixins/mounted_set_state_mixin.dart';
import '../../profiles/active_profile_provider.dart';
import '../../providers/discover_provider.dart';
import '../../providers/hidden_libraries_provider.dart';
import '../../providers/libraries_provider.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/app_logger.dart';
import '../../utils/formatters.dart';
import '../../utils/media_image_helper.dart';
import '../../utils/media_navigation_helper.dart';
import '../../utils/platform_detector.dart';
import '../../utils/tone_mapped_logo_image.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/fitting_title_text.dart';
import '../../widgets/home_stage.dart';
import '../../widgets/optimized_media_image.dart';
import '../../widgets/spoiler_veil.dart';
import '../profile/viewer_accounts.dart';
import 'evening_line.dart';
import 'mood_labels.dart';

/// Opens the page that picks something to watch in [available], [first] being
/// what it was opened from.
Future<void> openTimePick(
  BuildContext context, {
  Duration available = kUsualTime,
  MediaItem? first,
  MediaServerClient? client,
}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => TimePickScreen(available: available, first: first, client: client),
  ),
);

const Duration kUsualTime = Duration(minutes: 90);

/// Says what to watch from how much time there is and what one feels like:
/// always something that ends before the time is up.
class TimePickScreen extends StatefulWidget {
  const TimePickScreen({
    super.key,
    this.available = kUsualTime,
    this.first,
    this.client,
    this.load,
    this.now,
    this.seed,
  });

  final Duration available;

  /// The first answer, there before the server has said what else there is.
  final MediaItem? first;

  /// Draws the picture of [first].
  final MediaServerClient? client;

  /// Replaces the server, the clock and chance in tests.
  final Future<TimePicker> Function()? load;
  final DateTime Function()? now;
  final int? seed;

  @override
  State<TimePickScreen> createState() => _TimePickScreenState();
}

class _TimePickScreenState extends State<TimePickScreen> with MountedSetStateMixin {
  /// A drag passes many times on its way to the one that is meant.
  static const _settle = Duration(milliseconds: 260);
  static const _wideFrom = 900.0;

  final _playFocus = FocusNode(debugLabel: 'TimePick:Play');
  final _lineFocus = FocusNode(debugLabel: 'TimePick:Line');

  late Duration _available = snapTime(widget.available);
  Mood _mood = Mood.anything;
  late int _seed = widget.seed ?? math.Random().nextInt(1 << 30);

  late MediaServerClient? _client = widget.client;
  TimePicker? _picker;
  late List<TimePick>? _picks = _first == null ? null : [_first!];
  int _index = 0;
  bool _failed = false;

  /// Tells the answer that is wanted from earlier ones still on their way.
  int _turn = 0;
  Timer? _choosing;
  Timer? _minute;
  late DateTime _now = _clock();

  DateTime _clock() => widget.now?.call() ?? DateTime.now();

  /// The title the page was opened from, for as long as nothing else was asked.
  TimePick? get _first {
    final first = widget.first;
    return first == null || _asked ? null : TimePick.of(first, _available);
  }

  bool _asked = false;

  @override
  void initState() {
    super.initState();
    _tick();
    unawaited(_load());
  }

  @override
  void dispose() {
    _choosing?.cancel();
    _minute?.cancel();
    _playFocus.dispose();
    _lineFocus.dispose();
    super.dispose();
  }

  void _tick() {
    _minute = Timer(Duration(seconds: 60 - _clock().second), () {
      setStateIfMounted(() => _now = _clock());
      if (mounted) _tick();
    });
  }

  Future<void> _load() async {
    setStateIfMounted(() => _failed = false);
    try {
      final picker = await (widget.load ?? _ask)();
      if (!mounted) return;
      _picker = picker;
      await _choose();
    } catch (error, stackTrace) {
      _fail(error, stackTrace);
    }
  }

  Future<TimePicker> _ask() async {
    final profiles = context.read<ActiveProfileProvider>();
    final libraries = context.read<LibrariesProvider>().libraries;
    final hidden = context.read<HiddenLibrariesProvider>().hiddenLibraryKeys;
    final underWay = context.read<DiscoverProvider?>()?.onDeck ?? const <MediaItem>[];
    final account = accountOf(profiles, profiles.active);
    final client = account == null ? null : await clientFor(context, account);
    if (client == null) throw StateError('No server to pick from');
    _client = client;
    final titles = await client.fetchTimedTitles([
      for (final library in libraries)
        if (library.kind == MediaKind.movie || library.kind == MediaKind.show)
          if (!library.hidden && !hidden.contains(library.globalKey)) library.id,
    ]);
    return TimePicker(source: client, titles: titles, underWay: underWay);
  }

  void _fail(Object error, StackTrace stackTrace) {
    appLogger.w('Nothing to pick from', error: error, stackTrace: stackTrace);
    setStateIfMounted(() {
      _failed = true;
      _picks = null;
    });
  }

  Future<void> _choose() async {
    final picker = _picker;
    if (picker == null) return;
    _choosing?.cancel();
    final turn = ++_turn;
    try {
      final picks = await picker.pick(available: _available, mood: _mood, seed: _seed);
      if (turn != _turn) return;
      final first = _first;
      setStateIfMounted(() {
        _failed = false;
        _picks = first == null
            ? picks
            : [
                first,
                for (final pick in picks)
                  if (pick.item.id != first.item.id) pick,
              ];
        _index = 0;
      });
    } catch (error, stackTrace) {
      if (turn == _turn) _fail(error, stackTrace);
    }
  }

  void _setTime(Duration time) {
    _asked = true;
    setState(() => _available = time);
    _choosing?.cancel();
    _choosing = Timer(_settle, () => unawaited(_choose()));
  }

  void _setMood(Mood mood) {
    if (mood == _mood) return;
    _asked = true;
    setState(() => _mood = mood);
    unawaited(_choose());
  }

  void _another() {
    final picks = _picks;
    if (picks == null) return;
    if (_index + 1 < picks.length) {
      setState(() => _index++);
    } else {
      // All of them were turned down: from the top, in another order.
      _seed++;
      _asked = true;
      unawaited(_choose());
    }
  }

  Future<void> _play(TimePick pick) async {
    _asked = true;
    await navigateToMediaItem(context, pick.item, playDirectly: true);
    // What was just watched is no longer an answer.
    if (mounted) await _load();
  }

  String _clockAfter(Duration time) =>
      formatClockTime(_now.add(time), is24Hour: MediaQuery.alwaysUse24HourFormatOf(context));

  static String _long(Duration time) => formatDurationTextual(time.inMinutes * Duration.millisecondsPerMinute);

  /// The pick on the page. One picked for more time than there is now is only
  /// there until the next one has been found.
  TimePick? get _pick {
    final picks = _picks;
    return picks == null || picks.isEmpty ? null : picks[_index.clamp(0, picks.length - 1)];
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final wide = size.width >= _wideFrom;
    final pick = _pick;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (_, event) => handleBackKeyNavigation(context, event),
      child: Scaffold(
        body: AuroraBackground(
          strength: pick == null ? 1 : 0,
          child: wide ? _buildWide(context, size, pick) : _buildNarrow(context, size, pick),
        ),
      ),
    );
  }

  Widget _buildWide(BuildContext context, Size size, TimePick? pick) {
    final padding = MediaQuery.paddingOf(context);
    const edge = PlatformDetector.desktopPageGutter;
    final column = math.min(700.0, size.width * 0.52);
    final short = size.height < 860;
    return Stack(
      fit: StackFit.expand,
      children: [
        _buildPicture(pick, size.width, size.height),
        // Keeps the choices readable over a bright picture.
        IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  tokens(context).bg.withValues(alpha: 0.6),
                  tokens(context).bg.withValues(alpha: 0.5),
                  tokens(context).bg.withValues(alpha: 0),
                ],
                stops: [0, column / size.width * 0.75, math.min(1, column / size.width * 1.35)],
              ),
            ),
          ),
        ),
        SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(edge, padding.top + 20, edge, padding.bottom + (short ? 24 : 40)),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: math.max(0, size.height - padding.vertical - 20 - (short ? 24 : 40)),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: column,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildBack(context),
                      SizedBox(height: short ? 14 : 28),
                      _Wish(available: _available, mood: _mood, fontSize: short ? 36 : 44),
                      SizedBox(height: short ? 8 : 16),
                      _buildLine(pick),
                      SizedBox(height: short ? 10 : 18),
                      _buildMoods(wrap: true),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 28),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      SizedBox(
                        width: column,
                        child: _buildAnswer(
                          pick,
                          compact: false,
                          summary: size.height >= 760,
                          logoHeight: short ? 76 : 110,
                        ),
                      ),
                      const SizedBox(width: 40),
                      Expanded(child: _buildOthers(alignment: Alignment.bottomRight)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildNarrow(BuildContext context, Size size, TimePick? pick) {
    final padding = MediaQuery.paddingOf(context);
    final edge = size.width < 600 ? 20.0 : 32.0;
    final picture = math.min(size.width * 9 / 16, 340.0) + 40;
    return ListView(
      padding: EdgeInsets.only(top: padding.top + 12, bottom: padding.bottom + 24),
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: edge),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildBack(context),
              const SizedBox(height: 14),
              _Wish(available: _available, mood: _mood, fontSize: 28),
              const SizedBox(height: 4),
              _buildLine(pick),
            ],
          ),
        ),
        const SizedBox(height: 6),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.symmetric(horizontal: edge),
          child: _buildMoods(wrap: false),
        ),
        // The name stands on the lower edge of the picture, where it has faded.
        Stack(
          alignment: Alignment.topCenter,
          children: [
            SizedBox(height: picture, width: size.width, child: _buildPicture(pick, size.width, picture)),
            // It begins as softly as it ends.
            IgnorePointer(
              child: Container(
                height: 72,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [tokens(context).bg, tokens(context).bg.withValues(alpha: 0)],
                  ),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(edge, picture * 0.62, edge, 0),
              child: _buildAnswer(pick, compact: true, logoHeight: 84),
            ),
          ],
        ),
        const SizedBox(height: 26),
        _buildOthers(alignment: Alignment.topLeft, edge: edge),
      ],
    );
  }

  Widget _buildBack(BuildContext context) {
    void leave() => Navigator.of(context).maybePop();
    return FocusableButton(
      useBackgroundFocus: true,
      onPressed: leave,
      onNavigateDown: _lineFocus.requestFocus,
      child: GlassButton(
        onPressed: leave,
        size: 44,
        round: true,
        tooltip: t.common.back,
        child: const AppIcon(Symbols.arrow_back_rounded, fill: 1),
      ),
    );
  }

  Widget _buildLine(TimePick? pick) => EveningLine(
    now: _now,
    available: _available,
    filled: pick?.left,
    focusNode: _lineFocus,
    autofocus: true,
    onChanged: _setTime,
  );

  Widget _buildMoods({required bool wrap}) {
    final chips = [
      for (final mood in _picker?.moods ?? Mood.values)
        _MoodChip(
          key: ValueKey(mood),
          mood: mood,
          selected: mood == _mood,
          onSelected: () => _setMood(mood),
          compact: !wrap,
        ),
    ];
    return wrap
        ? Wrap(spacing: 8, runSpacing: 8, children: chips)
        : Row(
            children: [
              for (final (i, chip) in chips.indexed)
                Padding(
                  padding: EdgeInsets.only(left: i == 0 ? 0 : 8),
                  child: chip,
                ),
            ],
          );
  }

  Widget _buildPicture(TimePick? pick, double width, double height) => AnimatedOpacity(
    opacity: pick == null ? 0 : 1,
    duration: const Duration(milliseconds: 400),
    child: pick == null
        ? const SizedBox.expand()
        : IgnorePointer(
            child: StageArtwork(
              item: pick.item,
              client: _client,
              width: width,
              height: height,
              blurArtwork: blurArtwork,
            ),
          ),
  );

  Widget _buildAnswer(TimePick? pick, {required bool compact, required double logoHeight, bool summary = false}) {
    final Widget answer;
    if (_failed) {
      answer = _Note(
        key: const ValueKey('failed'),
        title: t.timePick.failed,
        action: t.common.retry,
        onAction: () => unawaited(_load()),
      );
    } else if (_picks == null) {
      answer = const SizedBox(
        key: ValueKey('loading'),
        height: 160,
        child: Align(alignment: Alignment.centerLeft, child: CircularProgressIndicator()),
      );
    } else if (pick == null) {
      final shortest = shortestFilm(_picker!.titles, _mood);
      final enough = shortest == null ? null : _roundUp(shortest);
      answer = _Note(
        key: ValueKey(('nothing', _mood)),
        title: t.timePick.nothing(time: _clockAfter(_available)),
        hint: shortest == null ? null : t.timePick.shortest(time: _long(shortest)),
        action: enough == null || enough > kMostTime ? null : t.timePick.giveTime(time: _long(enough)),
        onAction: enough == null ? null : () => _setTime(enough),
      );
    } else {
      answer = _Answer(
        key: ValueKey(pick.item.globalKey),
        pick: pick,
        client: _client,
        compact: compact,
        showSummary: summary,
        logoHeight: logoHeight,
        ends: t.videoControls.endsAt(time: _clockAfter(pick.left)),
        spare: _available - pick.left < const Duration(minutes: 1)
            ? null
            : t.timePick.toSpare(time: _long(_available - pick.left)),
        left: pick.started ? _long(pick.left) : null,
        playFocus: _playFocus,
        onPlay: () => unawaited(_play(pick)),
        onAnother: _picks!.length < 2 ? null : _another,
        onDetails: () => unawaited(navigateToMediaItemDetails(context, pick.item)),
      );
    }
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 550),
      reverseDuration: const Duration(milliseconds: 160),
      switchInCurve: Easing.emphasizedDecelerate,
      switchOutCurve: Curves.easeIn,
      layoutBuilder: (current, previous) =>
          Stack(alignment: compact ? Alignment.topLeft : Alignment.bottomLeft, children: [...previous, ?current]),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween(begin: const Offset(0, 0.08), end: Offset.zero).animate(animation),
          child: child,
        ),
      ),
      child: answer,
    );
  }

  static Duration _roundUp(Duration time) {
    final snapped = snapTime(time);
    return snapped < time ? snapped + const Duration(minutes: 5) : snapped;
  }

  Widget _buildOthers({required Alignment alignment, double edge = 0}) {
    final picks = _picks;
    if (picks == null || picks.length < 2) return const SizedBox.shrink();
    return _Others(
      // The next one that "Another one" brings stands first.
      picks: [for (var i = 1; i < picks.length; i++) picks[(_index + i) % picks.length]],
      client: _client,
      alignment: alignment,
      edge: edge,
      endOf: (pick) => _clockAfter(pick.left),
      onSelected: (pick) => setState(() => _index = picks.indexOf(pick)),
    );
  }
}

/// "I have 1h 30m and I feel like a laugh", with what was chosen standing out.
class _Wish extends StatelessWidget {
  const _Wish({required this.available, required this.mood, required this.fontSize});

  final Duration available;
  final Mood mood;
  final double fontSize;

  static const _slot = '\u0001';

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final style = TextStyle(
      fontSize: fontSize,
      height: 1.18,
      fontWeight: FontWeight.w800,
      letterSpacing: fontSize * -0.022,
      color: tk.text.withValues(alpha: 0.46),
    );
    TextSpan line(String words, String chosen) => TextSpan(
      children: [
        for (final (i, part) in words.split(_slot).indexed) ...[
          if (i > 0)
            TextSpan(
              text: chosen,
              style: TextStyle(color: tk.text),
            ),
          TextSpan(text: part),
        ],
      ],
    );
    final time = formatDurationTextual(available.inMilliseconds);
    return Text.rich(
      TextSpan(
        style: style,
        children: [
          line(t.timePick.have(time: _slot), time),
          const TextSpan(text: '\n'),
          line(t.timePick.feelLike(mood: _slot), mood.wish),
        ],
      ),
    );
  }
}

class _MoodChip extends StatefulWidget {
  const _MoodChip({
    super.key,
    required this.mood,
    required this.selected,
    required this.onSelected,
    required this.compact,
  });

  final Mood mood;
  final bool selected;
  final VoidCallback onSelected;
  final bool compact;

  @override
  State<_MoodChip> createState() => _MoodChipState();
}

class _MoodChipState extends State<_MoodChip> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final selected = widget.selected;
    final lit = selected || _hovered;
    final ink = selected ? tk.onAurora : tk.text.withValues(alpha: _hovered ? 1 : 0.72);
    return FocusableWrapper(
      onSelect: widget.onSelected,
      disableScale: true,
      borderRadius: 20,
      semanticLabel: widget.mood.label,
      checked: selected,
      descendantsAreFocusable: false,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onSelected,
          child: AnimatedContainer(
            duration: tk.normal,
            height: 40,
            padding: const EdgeInsets.fromLTRB(11, 0, 14, 0),
            decoration: BoxDecoration(
              gradient: selected ? tk.aurora : null,
              color: selected ? null : tk.text.withValues(alpha: lit ? 0.12 : 0.07),
              border: selected
                  ? tk.auroraRim ?? Border.all(color: Colors.transparent)
                  : Border.all(color: Colors.transparent),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppIcon(widget.mood.icon, fill: selected ? 1 : 0, size: 18, color: ink),
                const SizedBox(width: 8),
                Text(
                  widget.mood.label,
                  maxLines: 1,
                  style: TextStyle(color: ink, fontSize: 14, fontWeight: selected ? FontWeight.w700 : FontWeight.w600),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The title that was picked, when it ends, and what to do with it.
class _Answer extends StatelessWidget {
  const _Answer({
    super.key,
    required this.pick,
    required this.client,
    required this.compact,
    required this.showSummary,
    required this.logoHeight,
    required this.ends,
    required this.spare,
    required this.left,
    required this.playFocus,
    required this.onPlay,
    required this.onAnother,
    required this.onDetails,
  });

  final TimePick pick;
  final MediaServerClient? client;
  final bool compact;
  final bool showSummary;
  final double logoHeight;
  final String ends;
  final String? spare;

  /// What is left of a title that was started.
  final String? left;
  final FocusNode playFocus;
  final VoidCallback onPlay;
  final VoidCallback? onAnother;
  final VoidCallback onDetails;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final item = pick.item;
    final summary = item.summary;
    final muted = TextStyle(color: tk.text.withValues(alpha: 0.82), fontSize: 14, fontWeight: FontWeight.w600);
    final episode = item.isEpisode && item.parentIndex != null && item.index != null
        ? 'S${item.parentIndex} E${item.index} · ${item.title ?? ''}'
        : null;
    final hideSummary = !showSummary || summary == null || summary.isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        ClearLogoImage(
          client: client,
          logoPath: item.clearLogoPath,
          width: compact ? 280 : 400,
          height: logoHeight,
          fallbackWidth: compact ? 340 : 580,
          alignment: Alignment.bottomLeft,
          logoToneTarget: logoToneTargetFor(surface: tk.bg, foreground: tk.text),
          fallbackBuilder: (context) => FittingTitleText(
            item.grandparentTitle ?? item.displayTitle,
            style: TextStyle(
              color: tk.text,
              fontSize: compact ? 34 : 50,
              height: 1.04,
              fontWeight: FontWeight.w800,
              letterSpacing: compact ? -0.8 : -1.5,
            ),
            alignment: Alignment.bottomLeft,
          ),
        ),
        const SizedBox(height: 12),
        if (episode != null)
          Text(
            episode,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: muted.copyWith(color: tk.text),
          )
        else
          MediaFacts(item: item, fontSize: compact ? 13 : 14),
        if (!hideSummary) ...[
          const SizedBox(height: 10),
          SpoilerArea(
            item: item,
            child: SpoilerStory(
              tapToSee: PlatformDetector.isMobile(context),
              child: Text(
                summary,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: tk.text.withValues(alpha: 0.78), fontSize: 15, height: 1.5),
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ShaderMask(
                  blendMode: BlendMode.srcIn,
                  shaderCallback: (bounds) => tk.auroraLine.createShader(bounds),
                  child: const AppIcon(Symbols.schedule_rounded, fill: 1, size: 20),
                ),
                const SizedBox(width: 8),
                Text(
                  ends,
                  style: TextStyle(color: tk.text, fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ],
            ),
            if (pick.episodes > 1) Text(t.yearReview.episodes(n: pick.episodes), style: muted),
            if (left case final left?) Text(t.timePick.left(time: left), style: muted),
            if (spare case final spare?) Text(spare, style: muted),
          ],
        ),
        SizedBox(height: compact ? 18 : 20),
        _buildActions(),
      ],
    );
  }

  Widget _buildActions() {
    final height = compact ? 48.0 : 52.0;
    Widget words(IconData icon, String text) => Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        AppIcon(icon, fill: 1, size: 24),
        const SizedBox(width: 8),
        Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis)),
      ],
    );
    final play = FocusableButton(
      focusNode: playFocus,
      onPressed: onPlay,
      child: AuroraButton(
        height: height,
        expand: compact,
        onPressed: onPlay,
        child: words(Symbols.play_arrow_rounded, left == null ? t.common.play : t.common.resume),
      ),
    );
    final another = onAnother == null
        ? null
        : FocusableButton(
            onPressed: onAnother,
            child: GlassButton(
              size: height,
              expand: compact,
              onPressed: onAnother,
              child: words(Symbols.autorenew_rounded, t.timePick.another),
            ),
          );
    final details = FocusableButton(
      onPressed: onDetails,
      child: GlassButton(
        size: height,
        round: true,
        tooltip: t.cinema.moreInfo,
        onPressed: onDetails,
        child: const AppIcon(Symbols.info_rounded),
      ),
    );
    if (!compact) return Wrap(spacing: 12, runSpacing: 10, children: [play, ?another, details]);
    return Row(
      children: [
        Expanded(child: play),
        if (another != null) ...[const SizedBox(width: 10), Expanded(child: another)],
        const SizedBox(width: 10),
        details,
      ],
    );
  }
}

/// Said in place of a title.
class _Note extends StatelessWidget {
  const _Note({super.key, required this.title, this.hint, this.action, this.onAction});

  final String title;
  final String? hint;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          style: TextStyle(color: tk.text, fontSize: 22, height: 1.3, fontWeight: FontWeight.w700),
        ),
        if (hint case final hint?) ...[
          const SizedBox(height: 6),
          Text(hint, style: TextStyle(color: tk.textMuted, fontSize: 15, height: 1.4)),
        ],
        if (action case final action?) ...[
          const SizedBox(height: 18),
          FocusableButton(
            onPressed: onAction,
            child: AuroraButton(onPressed: onAction, child: Text(action)),
          ),
        ],
      ],
    );
  }
}

/// What else ends on time, the next answer first.
class _Others extends StatelessWidget {
  const _Others({
    required this.picks,
    required this.client,
    required this.alignment,
    required this.edge,
    required this.endOf,
    required this.onSelected,
  });

  final List<TimePick> picks;
  final MediaServerClient? client;
  final Alignment alignment;
  final double edge;
  final String Function(TimePick pick) endOf;
  final ValueChanged<TimePick> onSelected;

  static const _cardWidth = 168.0;
  static const _gap = 14.0;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final scaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final all = picks.length * (_cardWidth + _gap) - _gap + 2 * edge;
        // Whole cards beside the answer; a card cut off at the edge of a
        // phone says that there are more.
        final fit = ((constraints.maxWidth + _gap) / (_cardWidth + _gap)).floor();
        final width = edge > 0 ? constraints.maxWidth : math.min(all, fit * (_cardWidth + _gap) - _gap);
        if (width < _cardWidth) return const SizedBox.shrink();
        return Align(
          alignment: alignment,
          heightFactor: 1,
          child: SizedBox(
            width: width,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: edge),
                  child: Text(
                    t.timePick.alsoOnTime,
                    style: TextStyle(color: tk.text, fontSize: 16, fontWeight: FontWeight.w700, letterSpacing: -0.2),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: _cardWidth * 9 / 16 + 14 + scaler.scale(40),
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: EdgeInsets.symmetric(horizontal: edge),
                    itemCount: picks.length,
                    separatorBuilder: (_, _) => const SizedBox(width: _gap),
                    itemBuilder: (context, i) => _OtherCard(
                      key: ValueKey(picks[i].item.globalKey),
                      pick: picks[i],
                      client: client,
                      width: _cardWidth,
                      end: endOf(picks[i]),
                      onTap: () => onSelected(picks[i]),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _OtherCard extends StatefulWidget {
  const _OtherCard({
    super.key,
    required this.pick,
    required this.client,
    required this.width,
    required this.end,
    required this.onTap,
  });

  final TimePick pick;
  final MediaServerClient? client;
  final double width;
  final String end;
  final VoidCallback onTap;

  @override
  State<_OtherCard> createState() => _OtherCardState();
}

class _OtherCardState extends State<_OtherCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final item = widget.pick.item;
    final name = item.grandparentTitle ?? item.displayTitle;
    final ends = t.timePick.until(time: widget.end);
    final height = widget.width * 9 / 16;
    return FocusableWrapper(
      onSelect: widget.onTap,
      borderRadius: 14,
      semanticLabel: '$name, $ends',
      descendantsAreFocusable: false,
      disableScale: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: SizedBox(
            width: widget.width,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedContainer(
                  duration: tk.normal,
                  height: height,
                  width: widget.width,
                  padding: const EdgeInsets.all(1.5),
                  decoration: BoxDecoration(
                    color: tk.text.withValues(alpha: _hovered ? 0.7 : 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10.5),
                    child: OptimizedMediaImage(
                      client: widget.client,
                      imagePath:
                          item.heroArtCandidates(containerAspectRatio: 16 / 9).firstOrNull ??
                          item.grandparentThumbPath ??
                          item.thumbPath,
                      width: widget.width,
                      height: height,
                      imageType: ImageType.art,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: tk.text, fontSize: 13.5, height: 1.25, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  ends,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: tk.text.withValues(alpha: 0.6), fontSize: 12.5, height: 1.25),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
