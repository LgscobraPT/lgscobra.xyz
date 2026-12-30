import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../focus/dpad_navigator.dart';
import '../../focus/focusable_button.dart';
import '../../focus/focusable_wrapper.dart';
import '../../i18n/strings.g.dart';
import '../../media/media_kind.dart';
import '../../models/catalog/catalog_item.dart';
import '../../services/catalog/seerr_catalog_source.dart';
import '../../services/device_performance.dart';
import '../../services/settings_service.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/app_logger.dart';
import '../../utils/formatters.dart';
import '../../utils/media_image_helper.dart';
import '../../utils/snackbar_helper.dart';
import '../../watchlist/pile_choice.dart';
import '../../watchlist/request_dealer.dart';
import '../../watchlist/request_desk.dart';
import '../../watchlist/watchlist_entry.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/focusable_tab_chip.dart';
import '../../widgets/optimized_media_image.dart';
import 'request_flow.dart';
import 'wanted_title.dart';

/// A pile of titles to go through one card at a time: to the right asks for
/// it, to the left leaves it.
///
/// Asking waits for [patience] and can be taken back until then, because a
/// card is thrown much faster than a button is pressed.
class RequestPile extends StatefulWidget {
  const RequestPile({
    super.key,
    required this.dealer,
    this.genres = const {},
    required this.ask,
    required this.onAnswered,
    required this.onForget,
    this.onNavigateUp,
  });

  /// Makes the one who puts what was chosen at the bottom of the pile.
  final RequestDealer Function(PileChoice choice) dealer;

  /// The genres of films and series, once they are known.
  final Map<MediaKind, List<CatalogGenre>> genres;
  final Future<void> Function(WatchlistEntry entry) ask;

  /// Told of every title that was skipped or asked for, and of those that were
  /// brought back.
  final void Function(CatalogItem item, {required bool answered}) onAnswered;

  /// Brings the skipped titles back into play.
  final Future<void> Function() onForget;
  final VoidCallback? onNavigateUp;

  static const patience = Duration(seconds: 5);

  @override
  State<RequestPile> createState() => _RequestPileState();
}

/// A title that was asked for, from the throw to the answer.
class _Pick {
  _Pick(this.item, this.clock);

  final CatalogItem item;

  /// Runs while it can still be taken back.
  final AnimationController clock;
  Timer? timer;
  bool landed = false;
  bool sent = false;
}

/// A card on its way out.
class _Flight {
  _Flight(this.item, this.motion, {required this.asked, required this.start, required this.pick});

  final CatalogItem item;
  final AnimationController motion;
  final bool asked;

  /// How far it had been dragged when it was let go.
  final double start;
  final _Pick? pick;
}

class _RequestPileState extends State<RequestPile> with TickerProviderStateMixin, AutomaticKeepAliveClientMixin {
  static const _low = 5;
  static const _picksShown = 5;
  static const _undoAtMost = 20;

  final _area = GlobalKey();
  final _cardSpot = GlobalKey();
  final _pickSpot = GlobalKey();
  final _cardFocus = FocusNode(debugLabel: 'RequestPile:Card');

  /// How far the top card is from its place, in pixels.
  late final _drag = AnimationController.unbounded(vsync: this);

  /// 0 shows the poster, 1 what the title is about.
  late final _turned = AnimationController(vsync: this, duration: const Duration(milliseconds: 520));
  late final _spark = AnimationController(vsync: this, duration: const Duration(milliseconds: 700), value: 1);
  final _tilt = ValueNotifier(Offset.zero);
  late final AppLifecycleListener _lifecycle;

  final List<CatalogItem> _cards = [];
  static const _kinds = [BrowseKind.all, ...PileChoice.kinds];
  final _kindFocus = {for (final kind in _kinds) kind: FocusNode(debugLabel: 'RequestPile:${kind.name}')};
  final _genresFocus = FocusNode(debugLabel: 'RequestPile:Genres');
  late PileChoice _choice = PileChoice.fromList(SettingsService.instance.read(SettingsService.pileChoice));
  late RequestDealer _dealer = widget.dealer(_choice);
  bool _choosing = false;
  final List<_Flight> _flights = [];
  final List<_Pick> _picks = [];

  /// What was thrown last, with its pick when it was asked for.
  final List<({CatalogItem item, _Pick? pick})> _thrown = [];
  bool _loading = false;

  /// There are no more cards anywhere.
  bool _done = false;

  /// Nobody answered the last time; there may well be more.
  bool _failed = false;
  bool _past = false;
  bool _leaving = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _drag.addListener(_feelEdge);
    // Whoever closes the app right after a throw still meant it.
    _lifecycle = AppLifecycleListener(onHide: _sendAll, onDetach: _sendAll);
    unawaited(_fill());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _leaving = true;
    _sendAll();
    for (final flight in _flights) {
      flight.motion.dispose();
    }
    for (final pick in _picks) {
      pick.clock.dispose();
    }
    _drag.dispose();
    _turned.dispose();
    _spark.dispose();
    _tilt.dispose();
    _cardFocus.dispose();
    _genresFocus.dispose();
    for (final node in _kindFocus.values) {
      node.dispose();
    }
    super.dispose();
  }

  bool get _still => MediaQuery.disableAnimationsOf(context);

  Future<void> _fill() async {
    if (_loading || _done) return;
    _loading = true;
    final dealer = _dealer;
    try {
      final found = await dealer.deal();
      if (!mounted) return;
      // Something else was chosen in the meantime.
      if (!identical(dealer, _dealer)) return;
      setState(() {
        final here = {for (final pick in _picks) pick.item.identityKey, for (final card in _cards) card.identityKey};
        _cards.addAll(found.where((item) => !here.contains(item.identityKey)));
        _done = found.isEmpty;
        _failed = false;
      });
    } catch (error) {
      appLogger.w('Requests: no cards for the pile', error: error);
      if (mounted && identical(dealer, _dealer)) setState(() => _failed = true);
    } finally {
      _loading = false;
      if (mounted && !identical(dealer, _dealer)) unawaited(_fill());
    }
    if (mounted && _cards.length < _low && !_failed) unawaited(_fill());
  }

  void _tryAgain() {
    setState(() => _failed = false);
    unawaited(_fill());
  }

  void _choose(PileChoice choice) {
    if (choice == _choice) return;
    unawaited(SettingsService.instance.write(SettingsService.pileChoice, choice.toList()));
    _turned.value = 0;
    _settle();
    setState(() {
      // What fits stays on the pile; the new dealer brings the rest back later.
      final sameGenres = _choice.genres.isEmpty && choice.genres.isEmpty;
      _cards.removeWhere((card) => !sameGenres || !choice.fits(card));
      _choice = choice;
      _dealer = widget.dealer(choice);
      _done = false;
      _failed = false;
    });
    if (_cards.length < _low) unawaited(_fill());
  }

  Future<void> _startOver() async {
    await widget.onForget();
    if (!mounted) return;
    setState(() {
      _thrown.clear();
      _dealer = widget.dealer(_choice);
      _done = false;
    });
    unawaited(_fill());
  }

  // ---------- Moving the card ----------

  double _cardWidth = 300;

  double get _edge => _cardWidth * 0.32;

  void _feelEdge() {
    final past = _drag.value.abs() > _edge;
    if (past && !_past) unawaited(HapticFeedback.selectionClick());
    _past = past;
  }

  void _settle([double velocity = 0]) {
    if (_still) {
      _drag.value = 0;
      return;
    }
    unawaited(
      _drag.animateWith(
        SpringSimulation(
          SpringDescription.withDampingRatio(mass: 1, stiffness: 240, ratio: 0.62),
          _drag.value,
          0,
          velocity,
          snapToEnd: true,
        ),
      ),
    );
  }

  void _letGo(DragEndDetails details) {
    final speed = details.velocity.pixelsPerSecond.dx;
    final heading = _drag.value + speed * 0.16;
    final far = _drag.value.abs() > _edge || (speed.abs() > 600 && heading.abs() > _edge);
    // Pulled back at the last moment: the hand has changed its mind.
    if (!far || heading.sign != _drag.value.sign || heading.abs() < _edge * 0.7) return _settle(speed);
    _throw(asked: _drag.value > 0);
  }

  void _throw({required bool asked}) {
    if (_cards.isEmpty) return;
    unawaited(asked ? HapticFeedback.mediumImpact() : HapticFeedback.lightImpact());
    final item = _cards.first;
    final start = _drag.value;
    _drag.value = 0;
    _turned.value = 0;
    _Pick? pick;
    if (asked) {
      // Keeps its pace where animations are turned off: it says how long is left.
      final clock = AnimationController(
        vsync: this,
        duration: RequestPile.patience,
        animationBehavior: AnimationBehavior.preserve,
      );
      final made = pick = _Pick(item, clock);
      unawaited(clock.forward());
      made.timer = Timer(RequestPile.patience, () => unawaited(_send(made)));
    } else {
      widget.onAnswered(item, answered: true);
    }
    final motion = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: asked ? 620 : 520),
    );
    final flight = _Flight(item, motion, asked: asked, start: start, pick: pick);
    setState(() {
      _cards.removeAt(0);
      if (pick != null) _picks.insert(0, pick);
      _flights.add(flight);
      _thrown.add((item: item, pick: pick));
      if (_thrown.length > _undoAtMost) _thrown.removeAt(0);
    });
    if (_still) motion.duration = Duration.zero;
    unawaited(motion.forward().whenComplete(() => _landed(flight)));
    if (_cards.length < _low) unawaited(_fill());
  }

  void _landed(_Flight flight) {
    if (!mounted || !_flights.contains(flight)) return;
    setState(() {
      _flights.remove(flight);
      flight.pick?.landed = true;
    });
    flight.motion.dispose();
    if (flight.asked && !_still) unawaited(_spark.forward(from: 0));
  }

  // ---------- Asking, and taking it back ----------

  void _sendAll() {
    for (final pick in [..._picks]) {
      if (pick.timer?.isActive ?? false) unawaited(_send(pick));
    }
  }

  Future<void> _send(_Pick pick) async {
    final RequestPile(:ask, :onAnswered) = widget;
    pick.timer?.cancel();
    pick.timer = null;
    pick.sent = true;
    if (!_leaving) setState(() {});
    try {
      await ask(WatchlistEntry.fromCatalogItem(pick.item));
      // Even if it is turned down later, it has had its answer.
      onAnswered(pick.item, answered: true);
    } catch (error, stackTrace) {
      appLogger.w('Requests: a title from the pile was turned down', error: error, stackTrace: stackTrace);
      if (!mounted) return;
      showErrorSnackBar(context, t.requests.askFailed(title: pick.item.title));
      _drop(pick);
    }
  }

  void _drop(_Pick pick) {
    setState(() {
      _picks.remove(pick);
      _thrown.removeWhere((thrown) => identical(thrown.pick, pick));
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => pick.clock.dispose());
  }

  ({CatalogItem item, _Pick? pick})? get _lastThrown {
    final last = _thrown.lastOrNull;
    return last == null || (last.pick?.sent ?? false) ? null : last;
  }

  void _takeBack(({CatalogItem item, _Pick? pick}) thrown) {
    final pick = thrown.pick;
    if (pick != null) {
      if (pick.sent) return;
      pick.timer?.cancel();
      pick.timer = null;
      _drop(pick);
    } else {
      widget.onAnswered(thrown.item, answered: false);
    }
    final flying = _flights.where((flight) => identical(flight.item, thrown.item)).toList();
    setState(() {
      _thrown.remove(thrown);
      _flights.removeWhere(flying.contains);
      _cards.insert(0, thrown.item);
    });
    for (final flight in flying) {
      flight.motion.dispose();
    }
    _turned.value = 0;
    // Comes back from the side it left on.
    _drag.value = _cardWidth * (pick != null ? 1.5 : -1.5);
    _settle();
  }

  void _turn() => unawaited(_turned.value < 0.5 ? _turned.forward() : _turned.reverse());

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final right = event.logicalKey.isRightKey;
    if (_cards.isEmpty || (!right && !event.logicalKey.isLeftKey)) return KeyEventResult.ignored;
    // One card a press: holding the key would ask for one after the other.
    if (event is KeyDownEvent) _throw(asked: right);
    return KeyEventResult.handled;
  }

  // ---------- Drawing ----------

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final tk = tokens(context);
    if (_cards.isEmpty && _flights.isEmpty && _picks.isEmpty && _thrown.isEmpty && !_done && !_failed) {
      return const SizedBox.shrink();
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final wide = width >= 900;
        _cardWidth = wide ? 312 : math.min(width - 72, 290);
        final card = Size(_cardWidth, _cardWidth * 1.5);
        final pile = Column(
          mainAxisSize: .min,
          children: [
            SizedBox(height: wide ? 72 : 56),
            _pile(context, card),
            const SizedBox(height: 26),
            _controls(context),
          ],
        );
        final heading = Column(
          crossAxisAlignment: .start,
          mainAxisSize: .min,
          children: [
            Text(
              t.requests.pile,
              style: TextStyle(
                color: tk.text,
                fontSize: wide ? 40 : 28,
                height: 1.1,
                fontWeight: FontWeight.w800,
                letterSpacing: -1,
              ),
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: wide ? 380 : double.infinity),
              child: Text(t.requests.pileHint, style: TextStyle(color: tk.textMuted, fontSize: 14, height: 1.45)),
            ),
            const SizedBox(height: 18),
            _chooser(context),
          ],
        );
        return Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: Color.lerp(tk.bg, tk.surface, 0.55),
            borderRadius: BorderRadius.circular(tk.radiusLg),
          ),
          child: Stack(
            key: _area,
            children: [
              Positioned.fill(child: _light(context, wide: wide)),
              if (wide)
                Padding(
                  padding: const EdgeInsets.fromLTRB(48, 0, 48, 40),
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: .stretch,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: .start,
                            children: [
                              const SizedBox(height: 46),
                              ConstrainedBox(constraints: const BoxConstraints(maxWidth: 520), child: heading),
                              const Spacer(),
                              // The genres need the room.
                              if (!_choosing) _about(context),
                              SizedBox(height: _choosing ? 24 : 96),
                            ],
                          ),
                        ),
                        const SizedBox(width: 40),
                        pile,
                        const SizedBox(width: 40),
                        Expanded(
                          child: Align(alignment: Alignment.centerRight, child: _tray(context, wide: true)),
                        ),
                      ],
                    ),
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
                  child: Column(
                    children: [
                      Align(alignment: Alignment.centerLeft, child: heading),
                      pile,
                      const SizedBox(height: 22),
                      _tray(context, wide: false),
                    ],
                  ),
                ),
              // Above everything: they cross from the pile to the picks.
              for (final flight in _flights)
                Positioned.fill(
                  key: ObjectKey(flight),
                  child: IgnorePointer(child: _flying(context, flight, card)),
                ),
              Positioned.fill(child: IgnorePointer(child: _sparks(context))),
            ],
          ),
        );
      },
    );
  }

  /// Everything, or only films, series or anime, and which genres of those.
  Widget _chooser(BuildContext context) {
    final tk = tokens(context);
    final options = _choice.options(widget.genres);
    final chosen = [
      for (final option in options)
        if (_choice.genres.contains(option.genre)) option.name,
    ];
    void toggle() => setState(() => _choosing = !_choosing);
    return Column(
      crossAxisAlignment: .start,
      mainAxisSize: .min,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 10,
          crossAxisAlignment: .center,
          children: [
            for (final (index, kind) in _kinds.indexed)
              FocusableTabChip(
                label: switch (kind) {
                  BrowseKind.movies => t.libraries.groupings.movies,
                  BrowseKind.shows => t.libraries.groupings.shows,
                  BrowseKind.anime => t.watchlist.anime,
                  _ => t.libraries.groupings.all,
                },
                isSelected: kind == _choice.only,
                focusNode: _kindFocus[kind],
                onSelect: () => _choose(_choice.of(kind)),
                onNavigateLeft: index == 0 ? null : _kindFocus[_kinds[index - 1]]!.requestFocus,
                onNavigateRight: index + 1 < _kinds.length ? _kindFocus[_kinds[index + 1]]!.requestFocus : null,
                onNavigateDown: options.isEmpty ? _cardFocus.requestFocus : _genresFocus.requestFocus,
                onNavigateUp: widget.onNavigateUp,
              ),
            if (options.isNotEmpty)
              FocusableButton(
                focusNode: _genresFocus,
                onPressed: toggle,
                onNavigateUp: _kindFocus[_choice.only]!.requestFocus,
                onNavigateDown: _choosing || _cards.isEmpty ? null : _cardFocus.requestFocus,
                child: GlassButton(
                  size: 38,
                  onPressed: toggle,
                  child: Row(
                    mainAxisSize: .min,
                    children: [
                      Flexible(
                        child: Text(
                          chosen.isNotEmpty
                              ? chosen.join(', ')
                              : _choosing
                              ? t.libraries.tabs.genres
                              : t.requests.allGenres,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 6),
                      AnimatedRotation(
                        turns: _choosing ? 0.5 : 0,
                        duration: Duration(milliseconds: _still ? 0 : 220),
                        child: AppIcon(Symbols.keyboard_arrow_down_rounded, size: 20, color: tk.text),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        if (options.isNotEmpty)
          AnimatedSize(
            duration: Duration(milliseconds: _still ? 0 : 260),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topLeft,
            child: !_choosing
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FocusableTabChip(
                          label: t.requests.allGenres,
                          isSelected: _choice.genres.isEmpty,
                          onSelect: () => _choose(PileChoice(only: _choice.only)),
                        ),
                        for (final option in options)
                          FocusableTabChip(
                            key: ValueKey(option.genre.key),
                            label: option.name,
                            isSelected: _choice.genres.contains(option.genre),
                            onSelect: () => _choose(_choice.toggle(option.genre)),
                          ),
                      ],
                    ),
                  ),
          ),
      ],
    );
  }

  /// The picture of the title on top, far out of focus, and the light that
  /// comes on from the side the card is pulled to.
  Widget _light(BuildContext context, {required bool wide}) {
    final tk = tokens(context);
    final item = _cards.firstOrNull;
    final picture = item?.backdropFor(300) ?? item?.posterFor(300);
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: Opacity(
            opacity: 0.42,
            child: AnimatedSwitcher(
              duration: Duration(milliseconds: _still ? 0 : 900),
              layoutBuilder: (current, previous) => Stack(fit: StackFit.expand, children: [...previous, ?current]),
              child: picture == null || DevicePerformance.isReduced
                  ? const SizedBox.expand()
                  : KeyedSubtree(
                      key: ValueKey(picture),
                      child: ImageFiltered(
                        imageFilter: ui.ImageFilter.blur(sigmaX: 48, sigmaY: 48),
                        child: OptimizedMediaImage(
                          imagePath: picture,
                          width: 300,
                          height: 170,
                          imageType: ImageType.art,
                          placeholder: (_, _) => const SizedBox.expand(),
                          errorWidget: (_, _, _) => const SizedBox.expand(),
                        ),
                      ),
                    ),
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [tk.bg.withValues(alpha: 0.25), tk.bg.withValues(alpha: 0.85)],
            ),
          ),
        ),
        AnimatedBuilder(
          animation: _drag,
          builder: (context, _) {
            final pull = (_drag.value / _edge).clamp(-1.0, 1.0);
            if (pull == 0) return const SizedBox.expand();
            final color = pull > 0 ? tk.accent : tk.text;
            return DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: Alignment(pull.sign * 1.05, 0),
                  radius: 1.1,
                  colors: [
                    color.withValues(alpha: pull.abs() * (pull > 0 ? 0.38 : 0.13)),
                    color.withValues(alpha: 0),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _pile(BuildContext context, Size size) {
    final tk = tokens(context);
    final top = _cards.firstOrNull;
    final entry = top == null ? null : WatchlistEntry.fromCatalogItem(top);
    if (top == null || entry == null) {
      return SizedBox.fromSize(
        key: _cardSpot,
        size: size,
        child: Center(
          child: !_done && !_failed
              ? const CircularProgressIndicator()
              : Column(
                  mainAxisSize: .min,
                  children: [
                    AppIcon(Symbols.playing_cards_rounded, size: 44, color: tk.textMuted),
                    const SizedBox(height: 14),
                    Text(
                      _done ? t.requests.pileEmpty : t.requests.loadFailed,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: tk.text, fontSize: 17, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 18),
                    FocusableButton(
                      onPressed: _done ? _startOver : _tryAgain,
                      onNavigateUp: _genresFocus.requestFocus,
                      child: GlassButton(
                        size: 44,
                        onPressed: _done ? _startOver : _tryAgain,
                        child: Text(_done ? t.requests.pileAgain : t.common.retry),
                      ),
                    ),
                  ],
                ),
        ),
      );
    }
    return FocusableWrapper(
      focusNode: _cardFocus,
      semanticLabel: [entry.title, wantedKindLabel(entry)].join(', '),
      borderRadius: 20,
      disableScale: true,
      // Without a mouse, a second press goes where the button on the back does.
      onSelect: () => _turned.value < 0.5 ? _turn() : openWantedTitle(context, entry),
      onKeyEvent: _onKey,
      onNavigateUp: _genresFocus.requestFocus,
      child: MouseRegion(
        cursor: SystemMouseCursors.grab,
        onHover: (event) => _tilt.value = Offset(
          (event.localPosition.dx / size.width * 2 - 1).clamp(-1, 1),
          (event.localPosition.dy / size.height * 2 - 1).clamp(-1, 1),
        ),
        onExit: (_) => _tilt.value = Offset.zero,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _turn,
          onHorizontalDragStart: (_) => _drag.stop(),
          onHorizontalDragUpdate: (details) => _drag.value += details.delta.dx,
          onHorizontalDragEnd: _letGo,
          onHorizontalDragCancel: _settle,
          child: SizedBox.fromSize(
            key: _cardSpot,
            size: size,
            child: AnimatedBuilder(
              animation: Listenable.merge([_drag, _turned]),
              builder: (context, _) {
                final pull = (_drag.value.abs() / _edge).clamp(0.0, 1.0);
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    for (var depth = math.min(3, _cards.length - 1); depth > 0; depth--)
                      Positioned.fill(
                        key: ValueKey(_cards[depth].identityKey),
                        child: _waiting(context, _cards[depth], depth - pull, size),
                      ),
                    Positioned.fill(
                      key: ValueKey(top.identityKey),
                      child: ValueListenableBuilder(
                        valueListenable: _tilt,
                        builder: (context, tilt, child) => TweenAnimationBuilder<Offset>(
                          tween: Tween(end: _still ? Offset.zero : tilt),
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOut,
                          builder: (context, tilt, _) => _held(context, top, tilt, size),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  /// A card [depth] places under the top one, which is pulled away.
  Widget _waiting(BuildContext context, CatalogItem item, double depth, Size size) {
    // Each lies a little askew, and straightens as it comes to the top.
    final askew = (item.identityKey.hashCode.isEven ? 1 : -1) * 0.055 * math.min(depth, 1.6);
    return Transform(
      alignment: Alignment.center,
      transform: Matrix4.identity()
        ..translateByDouble(0, -25 * depth, 0, 1)
        ..rotateZ(askew)
        ..scaleByDouble(1 - 0.045 * depth, 1 - 0.045 * depth, 1, 1),
      child: Opacity(
        opacity: (3 - depth).clamp(0.0, 1.0),
        child: _Face(item: item, dim: (0.17 * depth).clamp(0.0, 0.5), surprise: _dealer.isSurprise(item)),
      ),
    );
  }

  Widget _held(BuildContext context, CatalogItem item, Offset tilt, Size size) {
    final drag = _drag.value;
    final turn = Curves.easeInOutCubic.transform(_turned.value);
    final back = turn > 0.5;
    final pull = drag / _edge;
    return Transform(
      alignment: Alignment.center,
      transform: Matrix4.identity()
        ..setEntry(3, 2, 0.0011)
        ..translateByDouble(drag, drag.abs() * 0.05, 0, 1)
        ..rotateZ(drag / size.width * 0.20)
        ..rotateX(-tilt.dy * 0.09)
        ..rotateY(tilt.dx * 0.13 + turn * math.pi + (drag / size.width * 0.35).clamp(-0.4, 0.4)),
      child: back
          ? Transform.flip(
              flipX: true,
              child: _Back(item: item, onMore: () => openWantedTitle(context, WatchlistEntry.fromCatalogItem(item))),
            )
          : Stack(
              fit: StackFit.expand,
              children: [
                _Face(item: item, shine: tilt, surprise: _dealer.isSurprise(item)),
                _Stamp(
                  text: t.requests.pass,
                  icon: Symbols.close_rounded,
                  alignment: Alignment.topRight,
                  strength: -pull,
                ),
                _Stamp(
                  text: t.seerr.request,
                  icon: Symbols.add_rounded,
                  alignment: Alignment.topLeft,
                  strength: pull,
                  wanted: true,
                ),
              ],
            ),
    );
  }

  Offset? _centerOf(GlobalKey key) {
    final area = _area.currentContext?.findRenderObject() as RenderBox?;
    final box = key.currentContext?.findRenderObject() as RenderBox?;
    if (area == null || box == null || !area.hasSize || !box.hasSize || !box.attached) return null;
    return box.localToGlobal(box.size.center(Offset.zero), ancestor: area);
  }

  Widget _flying(BuildContext context, _Flight flight, Size size) => AnimatedBuilder(
    animation: flight.motion,
    builder: (context, child) {
      final from = _centerOf(_cardSpot);
      if (from == null) return const SizedBox.shrink();
      final time = flight.motion.value;
      final start = from + Offset(flight.start, flight.start.abs() * 0.05);
      final angle = flight.start / size.width * 0.20;
      final Offset at;
      double scale;
      double turn;
      var opacity = 1.0;
      if (flight.asked) {
        // Up in an arc and down onto the picks, shrinking to their size.
        final to = _centerOf(_pickSpot) ?? from + Offset(size.width * 2, 0);
        final go = Curves.easeInOutCubic.transform(time);
        final top = Offset((start.dx + to.dx) / 2, math.min(start.dy, to.dy) - size.height * 0.22);
        at = Offset.lerp(Offset.lerp(start, top, go), Offset.lerp(top, to, go), go)!;
        scale = 1 + (_Thumb.width / size.width - 1) * Curves.easeInCubic.transform(go);
        turn = angle + math.sin(go * math.pi) * 0.35;
      } else {
        // Drops out of the light.
        final go = Curves.easeInCubic.transform(time);
        at = start + Offset(-size.width * 1.5 * Curves.easeOut.transform(time), size.height * 0.75 * go);
        scale = 1 - 0.18 * time;
        turn = angle - 0.7 * time;
        opacity = 1 - go;
      }
      return Stack(
        children: [
          Positioned(
            left: at.dx - size.width / 2,
            top: at.dy - size.height / 2,
            width: size.width,
            height: size.height,
            child: Transform.rotate(
              angle: turn,
              child: Transform.scale(
                scale: scale,
                child: Opacity(opacity: opacity, child: child),
              ),
            ),
          ),
        ],
      );
    },
    child: _Face(item: flight.item, surprise: _dealer.isSurprise(flight.item)),
  );

  Widget _sparks(BuildContext context) {
    final color = tokens(context).accent;
    return AnimatedBuilder(
      animation: _spark,
      builder: (context, _) {
        final at = _spark.isAnimating ? _centerOf(_pickSpot) : null;
        return at == null ? const SizedBox.shrink() : CustomPaint(painter: _Sparks(at, _spark.value, color));
      },
    );
  }

  Widget _controls(BuildContext context) {
    final tk = tokens(context);
    final last = _lastThrown;
    final ready = _cards.isNotEmpty;
    Widget round(
      IconData icon,
      String label, {
      required double size,
      required VoidCallback? onPressed,
      bool wanted = false,
      int side = 0,
    }) => FocusableButton(
      onPressed: onPressed,
      child: AnimatedBuilder(
        animation: _drag,
        builder: (context, child) {
          final pull = side == 0 ? 0.0 : (_drag.value * side / _edge).clamp(0.0, 1.0);
          return Transform.scale(
            scale: 1 + pull * 0.16,
            child: CustomPaint(
              foregroundPainter: pull == 0 ? null : _Ring(pull, wanted ? tk.accent : tk.text),
              child: child,
            ),
          );
        },
        child: GlassButton(
          size: size,
          round: true,
          tooltip: label,
          onPressed: onPressed,
          child: AppIcon(icon, size: size * 0.48, color: wanted && onPressed != null ? tk.accent : null),
        ),
      ),
    );
    return Row(
      mainAxisSize: .min,
      spacing: 22,
      children: [
        round(
          Symbols.close_rounded,
          t.requests.pass,
          size: 64,
          side: -1,
          onPressed: ready ? () => _throw(asked: false) : null,
        ),
        round(
          Symbols.undo_rounded,
          t.requests.takeBack,
          size: 46,
          onPressed: last == null ? null : () => _takeBack(last),
        ),
        round(
          Symbols.add_rounded,
          t.seerr.request,
          size: 64,
          side: 1,
          wanted: true,
          onPressed: ready ? () => _throw(asked: true) : null,
        ),
      ],
    );
  }

  /// Beside the pile where there is room; elsewhere the card has it on its back.
  Widget _about(BuildContext context) {
    final item = _cards.firstOrNull;
    return ExcludeSemantics(
      child: AnimatedSwitcher(
        duration: Duration(milliseconds: _still ? 0 : 420),
        reverseDuration: Duration(milliseconds: _still ? 0 : 120),
        layoutBuilder: (current, previous) => Stack(alignment: Alignment.bottomLeft, children: [...previous, ?current]),
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween(begin: const Offset(0, 0.08), end: Offset.zero).animate(animation),
            child: child,
          ),
        ),
        child: item == null ? const SizedBox.shrink() : _Words(key: ValueKey(item.identityKey), item: item, lines: 4),
      ),
    );
  }

  Widget _tray(BuildContext context, {required bool wide}) {
    final tk = tokens(context);
    final waiting = _picks.any((pick) => !pick.sent);
    final shown = _picks.take(_picksShown).toList();
    return Column(
      mainAxisSize: .min,
      crossAxisAlignment: wide ? .start : .center,
      children: [
        Text(
          _picks.isEmpty ? t.requests.picks : '${t.requests.picks}   ${_picks.length}',
          style: TextStyle(color: tk.text, fontSize: 19, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 16),
        SizedBox(
          height: _Thumb.height,
          width: _Thumb.width + (_picksShown - 1) * _Thumb.step,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              // Where the next one lands.
              Positioned(
                left: 0,
                top: 0,
                child: Container(
                  key: _pickSpot,
                  width: _Thumb.width,
                  height: _Thumb.height,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: tk.text.withValues(alpha: _picks.isEmpty ? 0.22 : 0)),
                  ),
                  child: _picks.isEmpty ? AppIcon(Symbols.add_rounded, color: tk.textMuted) : null,
                ),
              ),
              for (final (index, pick) in shown.indexed.toList().reversed)
                AnimatedPositioned(
                  key: ObjectKey(pick),
                  duration: Duration(milliseconds: _still ? 0 : 380),
                  curve: Curves.easeOutBack,
                  left: index * _Thumb.step,
                  top: 0,
                  child: Opacity(
                    opacity: pick.landed ? 1 : 0,
                    child: _Thumb(
                      pick: pick,
                      onPressed: pick.sent
                          ? () => openWantedTitle(context, WatchlistEntry.fromCatalogItem(pick.item))
                          : () => _takeBack((item: pick.item, pick: pick)),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        SizedBox(
          width: wide ? 250 : null,
          // The page must not move when the words change.
          height: MediaQuery.textScalerOf(context).scale(wide ? 60 : 40),
          child: Text(
            _picks.isEmpty
                ? t.requests.picksEmpty
                : waiting
                ? t.requests.picksHint
                : '',
            textAlign: wide ? TextAlign.start : TextAlign.center,
            style: TextStyle(color: tk.textMuted, fontSize: 13, height: 1.45),
          ),
        ),
      ],
    );
  }
}

/// The poster side of a card.
class _Face extends StatelessWidget {
  const _Face({required this.item, this.dim = 0, this.shine, this.surprise = false});

  final CatalogItem item;
  final double dim;

  /// Says that it is not from the chosen genres, and why it is there.
  final bool surprise;

  /// Where the light falls, from the middle.
  final Offset? shine;

  @override
  Widget build(BuildContext context) {
    final entry = WatchlistEntry.fromCatalogItem(item);
    final shine = this.shine;
    return DecoratedBox(
      decoration: const BoxDecoration(
        borderRadius: BorderRadius.all(Radius.circular(20)),
        boxShadow: [BoxShadow(color: Color(0x8C000000), blurRadius: 34, offset: Offset(0, 16))],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Stack(
          fit: StackFit.expand,
          children: [
            WantedPoster(entry: entry, url: item.posterFor(600) ?? item.posterUrl),
            if (surprise)
              Align(
                alignment: Alignment.bottomLeft,
                child: Container(
                  margin: const EdgeInsets.all(12),
                  padding: const EdgeInsets.fromLTRB(9, 6, 12, 6),
                  decoration: BoxDecoration(color: const Color(0xD9000000), borderRadius: BorderRadius.circular(20)),
                  child: Row(
                    mainAxisSize: .min,
                    children: [
                      const AppIcon(Symbols.auto_awesome_rounded, size: 16, color: Colors.white),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          t.requests.pileSurprise,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (dim > 0) ColoredBox(color: Colors.black.withValues(alpha: dim)),
            if (shine != null && shine != Offset.zero)
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment(shine.dx, shine.dy),
                    radius: 0.9,
                    colors: [
                      Colors.white.withValues(alpha: 0.17 * math.min(1, shine.distance)),
                      Colors.white.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white.withValues(alpha: 0.13)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The other side: what the title is about.
class _Back extends StatelessWidget {
  const _Back({required this.item, required this.onMore});

  final CatalogItem item;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: tk.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: tk.outline),
        boxShadow: const [BoxShadow(color: Color(0x8C000000), blurRadius: 34, offset: Offset(0, 16))],
      ),
      child: Column(
        crossAxisAlignment: .start,
        children: [
          Expanded(
            child: ClipRect(
              child: OverflowBox(
                alignment: Alignment.topLeft,
                maxHeight: double.infinity,
                child: _Words(item: item, lines: 9, small: true),
              ),
            ),
          ),
          const SizedBox(height: 14),
          GlassButton(size: 44, expand: true, onPressed: onMore, child: Text(t.cinema.moreInfo, maxLines: 1)),
        ],
      ),
    );
  }
}

class _Words extends StatelessWidget {
  const _Words({super.key, required this.item, required this.lines, this.small = false});

  final CatalogItem item;
  final int lines;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final entry = WatchlistEntry.fromCatalogItem(item);
    final rating = item.rating ?? 0;
    final fact = TextStyle(color: tk.text.withValues(alpha: 0.82), fontSize: 14, fontWeight: FontWeight.w600);
    return Column(
      crossAxisAlignment: .start,
      mainAxisSize: .min,
      children: [
        Text(
          item.title,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: tk.text,
            fontSize: small ? 23 : 32,
            height: 1.12,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.6,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 12,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (rating > 0)
              Row(
                mainAxisSize: .min,
                children: [
                  AppIcon(Symbols.star_rounded, fill: 1, size: 18, color: tk.accent),
                  const SizedBox(width: 4),
                  Text(formatRating(rating), style: fact.copyWith(color: tk.text)),
                ],
              ),
            if (item.year case final year?) Text('$year', style: fact),
            Text(
              item.kind == MediaKind.show
                  ? '${wantedKindLabel(entry)}, ${t.requests.firstSeason}'
                  : wantedKindLabel(entry),
              style: fact,
            ),
          ],
        ),
        if (item.overview case final overview?) ...[
          const SizedBox(height: 12),
          Text(
            overview,
            maxLines: lines,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: tk.text.withValues(alpha: 0.78), fontSize: 14.5, height: 1.5),
          ),
        ],
      ],
    );
  }
}

/// What will happen to the card when it is let go.
class _Stamp extends StatelessWidget {
  const _Stamp({
    required this.text,
    required this.icon,
    required this.alignment,
    required this.strength,
    this.wanted = false,
  });

  final String text;
  final IconData icon;
  final Alignment alignment;

  /// From 0; at 1 the card may be let go.
  final double strength;
  final bool wanted;

  @override
  Widget build(BuildContext context) {
    if (strength <= 0) return const SizedBox.shrink();
    final sure = strength >= 1;
    final tk = tokens(context);
    final fill = wanted ? tk.auroraMark : const Color(0xFF17181C);
    return IgnorePointer(
      child: Align(
        alignment: alignment,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Opacity(
            opacity: (strength * 1.2).clamp(0.0, 1.0),
            child: Transform.rotate(
              angle: wanted ? -0.12 : 0.12,
              child: AnimatedScale(
                scale: sure ? 1.12 : 0.92,
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOutBack,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(12, 8, 16, 8),
                  decoration: BoxDecoration(
                    color: fill.withValues(alpha: sure ? 1 : 0.8),
                    borderRadius: BorderRadius.circular(30),
                    border: Border.all(color: Colors.white.withValues(alpha: sure ? 0.85 : 0.3), width: 1.5),
                  ),
                  child: Row(
                    mainAxisSize: .min,
                    children: [
                      AppIcon(icon, size: 22, color: wanted ? tk.onAurora : Colors.white),
                      const SizedBox(width: 6),
                      Text(
                        text,
                        style: TextStyle(
                          color: wanted ? tk.onAurora : Colors.white,
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A picked title: with a ring running out for as long as it can be taken
/// back, then with a tick.
class _Thumb extends StatelessWidget {
  const _Thumb({required this.pick, required this.onPressed});

  final _Pick pick;
  final VoidCallback onPressed;

  static const width = 68.0;
  static const height = 102.0;
  static const step = 46.0;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final entry = WatchlistEntry.fromCatalogItem(pick.item);
    final sent = pick.sent;
    return FocusableWrapper(
      semanticLabel: sent ? entry.title : '${t.requests.takeBack}: ${entry.title}',
      borderRadius: 8,
      onSelect: onPressed,
      child: Tooltip(
        message: sent ? entry.title : t.requests.takeBack,
        child: WantedHover(
          onTap: onPressed,
          child: Container(
            width: width,
            height: height,
            decoration: const BoxDecoration(
              boxShadow: [BoxShadow(color: Color(0x80000000), blurRadius: 12, offset: Offset(3, 5))],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  WantedPoster(entry: entry, url: entry.posterUrl),
                  if (!sent) ...[
                    const ColoredBox(color: Color(0x80000000)),
                    Center(
                      child: SizedBox.square(
                        dimension: 38,
                        child: AnimatedBuilder(
                          animation: pick.clock,
                          builder: (context, child) =>
                              CustomPaint(painter: _Ring(1 - pick.clock.value, tk.accent, inset: 1.5), child: child),
                          child: const Center(child: AppIcon(Symbols.undo_rounded, size: 20, color: Colors.white)),
                        ),
                      ),
                    ),
                  ] else
                    Positioned(
                      right: 5,
                      bottom: 5,
                      child: Container(
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(color: tk.auroraMark, shape: BoxShape.circle),
                        child: AppIcon(Symbols.check_rounded, size: 14, color: tk.onAurora),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Ring extends CustomPainter {
  const _Ring(this.part, this.color, {this.inset = -4});

  final double part;
  final Color color;
  final double inset;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawArc(
    (Offset.zero & size).deflate(inset),
    -math.pi / 2,
    2 * math.pi * part,
    false,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..color = color,
  );

  @override
  bool shouldRepaint(_Ring old) => old.part != part || old.color != color;
}

/// The small burst with which a card lands among the picks.
class _Sparks extends CustomPainter {
  const _Sparks(this.center, this.time, this.color);

  final Offset center;
  final double time;
  final Color color;

  static const _count = 14;

  @override
  void paint(Canvas canvas, Size size) {
    final out = Curves.easeOutCubic.transform(time);
    final left = 1 - Curves.easeIn.transform(time);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: center, width: _Thumb.width, height: _Thumb.height).inflate(out * 26),
        Radius.circular(8 + out * 20),
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5 * left
        ..color = color.withValues(alpha: left * 0.8),
    );
    for (var index = 0; index < _count; index++) {
      final angle = index * 2 * math.pi / _count + (index.isEven ? 0.12 : 0);
      final far = (index.isEven ? 1.0 : 0.7) * (46 + out * 58);
      final at = center + Offset(math.cos(angle) * far, math.sin(angle) * far * 1.2);
      canvas.drawCircle(
        at,
        (index % 3 + 2) * left,
        Paint()..color = (index % 3 == 0 ? Colors.white : color).withValues(alpha: left),
      );
    }
  }

  @override
  bool shouldRepaint(_Sparks old) => old.time != time || old.center != center;
}
