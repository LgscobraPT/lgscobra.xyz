import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../focus/focusable_wrapper.dart';
import '../../i18n/strings.g.dart';
import '../../models/catalog/catalog_item.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/formatters.dart';
import '../../utils/media_image_helper.dart';
import '../../utils/platform_detector.dart';
import '../../watchlist/watchlist_entry.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/home_stage.dart';
import '../../widgets/optimized_media_image.dart';
import 'add_titles_screen.dart';
import 'request_flow.dart';
import 'wanted_title.dart';

/// The most popular titles as a folding screen: narrow slices of their
/// posters side by side, of which the one pointed at opens up. Where they do
/// not all fit, the screen scrolls sideways and a tap opens a slice.
class RequestTopTen extends StatefulWidget {
  const RequestTopTen({
    super.key,
    required this.title,
    required this.items,
    required this.onServer,
    this.onNavigateLeft,
  });

  final String title;

  /// The most popular one first.
  final List<CatalogItem> items;
  final bool Function(WatchlistEntry entry) onServer;
  final VoidCallback? onNavigateLeft;

  @override
  State<RequestTopTen> createState() => _RequestTopTenState();
}

class _RequestTopTenState extends State<RequestTopTen> with SingleTickerProviderStateMixin {
  static const _gap = 8.0;
  static const _narrowestSlice = 48.0;

  /// The mouse has to rest on a slice for a moment, or crossing the page
  /// would open one after the other.
  static const _rest = Duration(milliseconds: 90);

  late final _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 420), value: 1);
  late final _turn = CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic);
  final _scroll = ScrollController();
  final List<FocusNode> _nodes = [];
  Timer? _resting;
  int _open = 0;
  Object? _fetched;

  /// How far each slice was open when the last change began. They all move on
  /// one clock, so together they always take up the same room.
  List<double> _from = const [];

  @override
  void initState() {
    super.initState();
    _fit();
  }

  @override
  void didUpdateWidget(RequestTopTen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.items.length != widget.items.length) _fit();
  }

  @override
  void dispose() {
    _resting?.cancel();
    for (final node in _nodes) {
      node.dispose();
    }
    _scroll.dispose();
    _turn.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _fit() {
    final count = widget.items.length;
    while (_nodes.length < count) {
      _nodes.add(FocusNode(debugLabel: 'TopTen:${_nodes.length}'));
    }
    while (_nodes.length > count) {
      _nodes.removeLast().dispose();
    }
    _resting?.cancel();
    if (_open >= count) _open = 0;
    _from = [for (var index = 0; index < count; index++) index == _open ? 1 : 0];
    _controller.value = 1;
  }

  double _opennessOf(int index) => _from[index] + ((index == _open ? 1 : 0) - _from[index]) * _turn.value;

  void _show(int index) {
    _resting?.cancel();
    if (!mounted || index == _open || index >= widget.items.length) return;
    final now = [for (var each = 0; each < widget.items.length; each++) _opennessOf(each)];
    setState(() {
      _from = now;
      _open = index;
    });
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else {
      unawaited(_controller.forward(from: 0));
    }
  }

  void _pointAt(int index) {
    _resting?.cancel();
    if (index != _open) _resting = Timer(_rest, () => _show(index));
  }

  /// Brings the open slice to the start of a screen that scrolls.
  void _bringIntoView(int index, double slice) {
    if (!_scroll.hasClients) return;
    final target = math.min(index * (slice + _gap), _scroll.position.maxScrollExtent);
    if (MediaQuery.disableAnimationsOf(context)) return _scroll.jumpTo(target);
    unawaited(_scroll.animateTo(target, duration: _controller.duration!, curve: Curves.easeOutCubic));
  }

  /// Gets the wide pictures one after the other, so that a slice has its own
  /// by the time it opens.
  void _fetchPictures(Size open) {
    // The page builds the list anew each time.
    final round = (widget.items.map((item) => item.identityKey).join('|'), open);
    if (_fetched == round) return;
    _fetched = round;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      for (final item in widget.items) {
        if (!mounted || _fetched != round) return;
        final picture = _backdropOf(context, item, open);
        if (picture == null) continue;
        await OptimizedMediaImage.precache(
          context,
          client: null,
          imagePath: picture,
          width: open.width,
          height: open.height,
          imageType: ImageType.art,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final gutter = PlatformDetector.pageGutter(context);
    final count = widget.items.length;
    return Padding(
      padding: const EdgeInsets.only(top: 32),
      child: Column(
        crossAxisAlignment: .start,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: gutter),
            child: WatchlistHeading(widget.title),
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final room = constraints.maxWidth - 2 * gutter;
              final height = (room * 0.27).clamp(350.0, 480.0);
              final gaps = _gap * (count - 1);
              var wide = count == 1 ? room : math.min(height * 16 / 9, room * 0.46);
              var slice = count == 1 ? 0.0 : (room - gaps - wide) / (count - 1);
              final scrolls = slice < _narrowestSlice && count > 1;
              if (scrolls) {
                slice = 56;
                wide = math.min(room - slice - _gap, height * 1.3);
              }
              _fetchPictures(Size(wide, height));
              final row = AnimatedBuilder(
                animation: _turn,
                builder: (context, _) => Row(
                  children: [
                    for (var index = 0; index < count; index++) ...[
                      if (index > 0) const SizedBox(width: _gap),
                      SizedBox(
                        width: slice + (wide - slice) * _opennessOf(index),
                        height: height,
                        child: _slice(index, Size(wide, height), slice, scrolls: scrolls),
                      ),
                    ],
                  ],
                ),
              );
              // The same around the row either way, so that it survives a
              // window that changes its size.
              return SingleChildScrollView(
                controller: _scroll,
                scrollDirection: Axis.horizontal,
                physics: scrolls ? null : const NeverScrollableScrollPhysics(),
                padding: EdgeInsets.symmetric(horizontal: gutter),
                child: row,
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _slice(int index, Size open, double slice, {required bool scrolls}) {
    final item = widget.items[index];
    final entry = WatchlistEntry.fromCatalogItem(item);
    void select() {
      if (index == _open) {
        unawaited(openWantedTitle(context, entry));
        return;
      }
      _show(index);
      if (scrolls) _bringIntoView(index, slice);
    }

    return _Slice(
      key: ValueKey(item.identityKey),
      item: item,
      entry: entry,
      place: index + 1,
      openness: _opennessOf(index),
      isOpen: index == _open,
      open: open,
      slice: slice,
      onServer: widget.onServer(entry),
      focusNode: _nodes[index],
      onSelect: select,
      onPointedAt: scrolls ? null : () => _pointAt(index),
      onLeft: () => _resting?.cancel(),
      onFocused: () {
        _show(index);
        if (scrolls) _bringIntoView(index, slice);
      },
      onNavigateLeft: index == 0 ? widget.onNavigateLeft : _nodes[index - 1].requestFocus,
      onNavigateRight: index + 1 < widget.items.length ? _nodes[index + 1].requestFocus : null,
    );
  }
}

/// The wide picture for a slice that opens up to [open]; null where that is
/// too narrow for one, and the poster does better.
String? _backdropOf(BuildContext context, CatalogItem item, Size open) => open.width > open.height * 1.1
    ? item.backdropFor((open.width * MediaQuery.devicePixelRatioOf(context)).round())
    : null;

class _Slice extends StatelessWidget {
  const _Slice({
    super.key,
    required this.item,
    required this.entry,
    required this.place,
    required this.openness,
    required this.isOpen,
    required this.open,
    required this.slice,
    required this.onServer,
    required this.focusNode,
    required this.onSelect,
    required this.onPointedAt,
    required this.onLeft,
    required this.onFocused,
    required this.onNavigateLeft,
    required this.onNavigateRight,
  });

  final CatalogItem item;
  final WatchlistEntry entry;
  final int place;

  /// From 0, a slice, to 1, all of it.
  final double openness;
  final bool isOpen;

  /// The size when it is open, and the width when it is not.
  final Size open;
  final double slice;
  final bool onServer;
  final FocusNode focusNode;
  final VoidCallback onSelect;
  final VoidCallback? onPointedAt;
  final VoidCallback onLeft;
  final VoidCallback onFocused;
  final VoidCallback? onNavigateLeft;
  final VoidCallback? onNavigateRight;

  static const _controls = 36.0;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final radius = BorderRadius.circular(tk.radiusMd);
    // Always over a darkened picture, whatever the theme.
    const ink = Colors.white;
    final shade = Color.lerp(Colors.black, tk.auroraColors.first, 0.12)!;
    final told = ((openness - 0.45) / 0.55).clamp(0.0, 1.0);
    final named = (1 - openness * 2.5).clamp(0.0, 1.0);
    final posterWidth = math.max(open.height * 2 / 3, slice);
    final backdrop = _backdropOf(context, item, open);
    // Pictures and words keep their size while the slice around them changes:
    // nothing is laid out or scaled anew, there is only more to see.
    Widget fixed(Size size, Widget child, {Alignment alignment = Alignment.center}) => OverflowBox(
      minWidth: size.width,
      maxWidth: size.width,
      minHeight: size.height,
      maxHeight: size.height,
      alignment: alignment,
      child: child,
    );
    final fullPoster = backdrop == null ? math.max(posterWidth, open.width) : posterWidth;
    final picture = Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: shade),
        fixed(Size(fullPoster, fullPoster * 1.5), WantedPoster(entry: entry, url: entry.posterUrl)),
        if (backdrop != null && openness > 0)
          Opacity(
            opacity: math.min(1, openness * 2),
            child: fixed(
              open,
              OptimizedMediaImage(
                imagePath: backdrop,
                width: open.width,
                height: open.height,
                imageType: ImageType.art,
                alignment: kBackdropFocus,
                // The poster stays in sight until there is a wide picture.
                placeholder: (_, _) => const SizedBox.expand(),
                errorWidget: (_, _, _) => const SizedBox.expand(),
              ),
            ),
          ),
        ColoredBox(color: Colors.black.withValues(alpha: 0.28 * (1 - openness))),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [shade.withValues(alpha: 0), shade.withValues(alpha: 0.72), shade.withValues(alpha: 0.96)],
              // A closed slice only has its name to make room for.
              stops: [0.5 - 0.2 * openness, 0.82 - 0.1 * openness, 1],
            ),
          ),
        ),
        if (named > 0)
          Opacity(
            opacity: named,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 18, top: 60),
                child: RotatedBox(
                  quarterTurns: 3,
                  child: Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: ink, fontSize: 16, height: 1.2, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ),
          ),
        if (told > 0)
          Opacity(
            opacity: told,
            child: fixed(
              open,
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 20, 22, 20 + _controls + 14),
                child: Align(alignment: Alignment.bottomLeft, child: _words(context, ink)),
              ),
              alignment: Alignment.centerLeft,
            ),
          ),
      ],
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        FocusableWrapper(
          focusNode: focusNode,
          semanticLabel: [entry.title, wantedKindLabel(entry), t.requests.rank(n: place)].join(', '),
          borderRadius: tk.radiusMd,
          disableScale: true,
          onSelect: onSelect,
          onFocusChange: (focused) {
            if (focused) onFocused();
          },
          onNavigateLeft: onNavigateLeft,
          onNavigateRight: onNavigateRight,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: (_) => onPointedAt?.call(),
            onExit: (_) => onLeft(),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onSelect,
              child: ClipRRect(borderRadius: radius, child: picture),
            ),
          ),
        ),
        if (isOpen && told > 0)
          ClipRect(
            child: fixed(
              open,
              alignment: Alignment.centerLeft,
              Align(
                alignment: Alignment.bottomLeft,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(22, 0, 22, 20),
                  child: Opacity(
                    opacity: told,
                    child: SizedBox(
                      height: _controls,
                      child: Row(
                        mainAxisSize: .min,
                        children: [
                          Flexible(
                            child: RequestButton(entry: entry, onServer: onServer),
                          ),
                          const SizedBox(width: 8),
                          WatchlistToggle(entry: entry),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _words(BuildContext context, Color ink) {
    final rating = item.rating ?? 0;
    final large = open.width > 520;
    final fact = TextStyle(color: ink.withValues(alpha: 0.82), fontSize: 14, fontWeight: FontWeight.w600);
    return Column(
      crossAxisAlignment: .start,
      mainAxisSize: .min,
      children: [
        Text(
          item.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: ink,
            fontSize: large ? 32 : 24,
            height: 1.12,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.6,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (rating > 0)
              Row(
                mainAxisSize: .min,
                children: [
                  AppIcon(Symbols.star_rounded, fill: 1, size: 18, color: ink),
                  const SizedBox(width: 4),
                  Text(formatRating(rating), style: fact.copyWith(color: ink)),
                ],
              ),
            if (item.year case final year?) Text('$year', style: fact),
            Text(wantedKindLabel(entry), style: fact),
          ],
        ),
        if (item.overview case final overview? when large) ...[
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Text(
              overview,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: ink.withValues(alpha: 0.78), fontSize: 14, height: 1.45),
            ),
          ),
        ],
      ],
    );
  }
}
