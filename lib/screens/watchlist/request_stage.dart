import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../focus/focusable_button.dart';
import '../../i18n/strings.g.dart';
import '../../models/catalog/catalog_item.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/formatters.dart';
import '../../utils/media_image_helper.dart';
import '../../watchlist/request_desk.dart';
import '../../watchlist/watchlist_entry.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/home_stage.dart';
import '../../widgets/optimized_media_image.dart';
import 'request_flow.dart';
import 'wanted_title.dart';

/// A title on the [RequestStage] and its place among the popular ones.
typedef StagedTitle = ({CatalogItem item, int place});

/// Popular titles that are not on the server yet, one at a time and large. It
/// can also draw a title by lot, see [RequestStageState.spin].
class RequestStage extends StatefulWidget {
  const RequestStage({
    super.key,
    required this.titles,
    required this.active,
    this.firstFocusNode,
    this.onNavigateLeft,
    this.onNavigateUp,
  });

  final List<StagedTitle> titles;

  /// Whether the page is showing; the titles stop taking turns otherwise.
  final bool active;
  final FocusNode? firstFocusNode;
  final VoidCallback? onNavigateLeft;
  final VoidCallback? onNavigateUp;

  @override
  State<RequestStage> createState() => RequestStageState();
}

class RequestStageState extends State<RequestStage> {
  static const _compactWidth = 720.0;
  static const _shortestSpin = 9;
  static const _pictureTimeout = Duration(seconds: 3);

  final _rotation = StageRotation();
  CatalogItem? _drawn;
  bool _spinning = false;

  /// Tells a title that is back on the stage from itself, still leaving it.
  int _turn = 0;
  bool _onTop = true;

  /// Under the mouse or holding the focus: a title must not change under
  /// someone who is about to ask for it.
  bool _pointedAt = false;
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _rotation.index.addListener(_turned);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _onTop = TickerMode.valuesOf(context).enabled && !MediaQuery.disableAnimationsOf(context);
    _run();
  }

  @override
  void didUpdateWidget(RequestStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _run();
  }

  @override
  void dispose() {
    _rotation.dispose();
    super.dispose();
  }

  void _run() => _rotation.update(
    count: widget.titles.length,
    running: widget.active && _onTop && !_spinning && !_pointedAt && !_focused && _drawn == null,
  );

  void _hold({bool? pointedAt, bool? focused}) {
    _pointedAt = pointedAt ?? _pointedAt;
    _focused = focused ?? _focused;
    if (mounted) _run();
  }

  void _turned() {
    if (mounted) setState(() => _turn++);
  }

  void _select(int index) {
    if (_spinning) return;
    setState(() => _drawn = null);
    _rotation.show(index);
    _run();
  }

  /// Flicks through the titles, slower and slower, and stops at the one that
  /// [draw] comes up with. False when it found none.
  Future<bool> spin(Future<CatalogItem?> Function() draw) async {
    if (_spinning) return true;
    setState(() {
      _spinning = true;
      _drawn = null;
    });
    _run();
    CatalogItem? drawn;
    var done = false;
    final drawing = () async {
      try {
        drawn = await draw();
        if (drawn case final item? when mounted) await _fetchPicture(item);
      } finally {
        done = true;
      }
    }();
    unawaited(drawing.catchError((Object _) {}));
    if (!MediaQuery.disableAnimationsOf(context) && widget.titles.length > 1) {
      for (var turn = 0; mounted && (turn < _shortestSpin || !done); turn++) {
        _rotation.show((_rotation.index.value + 1) % widget.titles.length);
        await Future<void>.delayed(Duration(milliseconds: 80 + 18 * math.min(turn, 12)));
      }
    }
    try {
      await drawing;
    } finally {
      if (mounted) {
        setState(() {
          _spinning = false;
          _drawn = drawn;
        });
        _run();
      }
    }
    return drawn != null;
  }

  Future<void> _fetchPicture(CatalogItem item) async {
    final size = _pictureSize(context);
    await OptimizedMediaImage.precache(
      context,
      client: null,
      imagePath: _pictureOf(context, item, size.width),
      width: size.width,
      height: size.height,
      imageType: ImageType.art,
    ).timeout(_pictureTimeout, onTimeout: () {});
  }

  static String? _pictureOf(BuildContext context, CatalogItem item, double width) =>
      item.backdropFor((width * MediaQuery.devicePixelRatioOf(context)).round());

  double _wideHeight(BuildContext context) => (MediaQuery.sizeOf(context).height * 0.5).clamp(380.0, 620.0);

  /// The picture in its own shape, or a little cropped where that would leave
  /// most of a wide window empty.
  static Size _wideSize(double width, double height) =>
      Size(math.min(width * 0.8, math.max(height * 16 / 9, width * 0.62)), height);

  Size _pictureSize(BuildContext context) {
    final width = (context.findRenderObject() as RenderBox?)?.size.width ?? MediaQuery.sizeOf(context).width;
    if (width < _compactWidth) return Size(width, width * 9 / 16);
    final height = _wideHeight(context);
    return _wideSize(width, height);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.titles.isEmpty && _drawn == null) return const SizedBox.shrink();
    final tk = tokens(context);
    final index = widget.titles.isEmpty ? 0 : _rotation.index.value.clamp(0, widget.titles.length - 1);
    final staged = widget.titles.isEmpty ? null : widget.titles[index];
    final item = _drawn ?? staged!.item;
    final reason = _spinning
        ? t.requests.surprise
        : _drawn != null
        ? t.requests.surpriseFound
        : t.requests.rank(n: staged!.place);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final compact = width < _compactWidth;
        final height = _wideHeight(context);
        final picture = compact ? Size(width, width * 9 / 16) : _wideSize(width, height);
        final change = Duration(milliseconds: _spinning ? 60 : 600);
        final artwork = SizedBox.fromSize(
          size: picture,
          child: ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (bounds) => LinearGradient(
              begin: compact ? Alignment.topCenter : Alignment.centerLeft,
              end: compact ? Alignment.bottomCenter : Alignment.centerRight,
              colors: compact ? const [Colors.black, Colors.transparent] : const [Colors.transparent, Colors.black],
              stops: compact ? const [0.7, 1] : const [0, 0.5],
            ).createShader(bounds),
            child: AnimatedSwitcher(
              duration: change,
              layoutBuilder: (current, previous) => Stack(fit: StackFit.expand, children: [...previous, ?current]),
              child: OptimizedMediaImage(
                key: ValueKey((_turn, item.identityKey)),
                imagePath: _pictureOf(context, item, picture.width),
                width: picture.width,
                height: picture.height,
                imageType: ImageType.art,
                alignment: kBackdropFocus,
              ),
            ),
          ),
        );
        final details = AnimatedSwitcher(
          duration: change,
          reverseDuration: Duration(milliseconds: _spinning ? 0 : 150),
          layoutBuilder: (current, previous) =>
              Stack(alignment: compact ? Alignment.topLeft : Alignment.bottomLeft, children: [...previous, ?current]),
          child: _Details(
            key: ValueKey((_turn, item.identityKey)),
            item: item,
            reason: reason,
            drawn: _spinning || _drawn != null,
            compact: compact,
          ),
        );
        // They stay where they are while the text above them changes.
        final actions = _Actions(
          item: item,
          compact: compact,
          enabled: !_spinning,
          firstFocusNode: widget.firstFocusNode,
          onNavigateLeft: widget.onNavigateLeft,
          onNavigateUp: widget.onNavigateUp,
        );
        final marks = widget.titles.length < 2
            ? const SizedBox(height: 20)
            : StageMarks(
                count: widget.titles.length,
                index: _drawn == null ? index : -1,
                progress: _rotation.progress,
                onSelected: _select,
              );
        final stage = Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(tk.radiusLg),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color.alphaBlend(tk.auroraColors[1].withValues(alpha: 0.42), tk.bg),
                Color.alphaBlend(tk.auroraColors[0].withValues(alpha: 0.30), tk.bg),
              ],
            ),
          ),
          child: compact
              ? Column(
                  crossAxisAlignment: .start,
                  children: [
                    artwork,
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 4, 18, 14),
                      child: SizedBox(
                        height: 26 + MediaQuery.textScalerOf(context).scale(162),
                        width: double.infinity,
                        child: details,
                      ),
                    ),
                    Padding(padding: const EdgeInsets.fromLTRB(18, 0, 18, 8), child: actions),
                    Padding(padding: const EdgeInsets.fromLTRB(15, 0, 18, 8), child: marks),
                  ],
                )
              : SizedBox(
                  height: height,
                  child: Stack(
                    children: [
                      Positioned(right: 0, top: 0, child: artwork),
                      Positioned(
                        left: 40,
                        bottom: 18,
                        width: math.min(560, width * 0.46),
                        child: Column(
                          crossAxisAlignment: .start,
                          mainAxisSize: .min,
                          children: [
                            details,
                            const SizedBox(height: 22),
                            actions,
                            const SizedBox(height: 16),
                            Transform.translate(offset: const Offset(-3, 0), child: marks),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
        );
        return MouseRegion(
          onEnter: (_) => _hold(pointedAt: true),
          onExit: (_) => _hold(pointedAt: false),
          child: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onFocusChange: (focused) => _hold(focused: focused),
            child: stage,
          ),
        );
      },
    );
  }
}

class _Details extends StatelessWidget {
  const _Details({super.key, required this.item, required this.reason, required this.drawn, required this.compact});

  final CatalogItem item;

  /// Why this title is on the stage.
  final String reason;
  final bool drawn;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final entry = WatchlistEntry.fromCatalogItem(item);
    final overview = item.overview;
    final rating = item.rating ?? 0;
    final fact = TextStyle(color: tk.text.withValues(alpha: 0.82), fontSize: 14, fontWeight: FontWeight.w600);
    return Column(
      crossAxisAlignment: .start,
      mainAxisSize: .min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(gradient: tk.aurora, border: tk.auroraRim, borderRadius: BorderRadius.circular(20)),
          child: Row(
            mainAxisSize: .min,
            children: [
              AppIcon(
                drawn ? Symbols.casino_rounded : Symbols.local_fire_department_rounded,
                fill: 1,
                size: 16,
                color: tk.onAurora,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  reason,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: tk.onAurora, fontSize: 13, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: compact ? 10 : 16),
        Text(
          item.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: tk.text,
            fontSize: compact ? 28 : 46,
            height: 1.08,
            fontWeight: FontWeight.w800,
            letterSpacing: compact ? -0.6 : -1.2,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (rating > 0)
              Row(
                mainAxisSize: .min,
                children: [
                  AppIcon(Symbols.star_rounded, fill: 1, size: 18, color: tk.auroraLine.colors.last),
                  const SizedBox(width: 4),
                  Text(formatRating(rating), style: fact.copyWith(color: tk.text)),
                ],
              ),
            if (item.year case final year?) Text('$year', style: fact),
            Text(wantedKindLabel(entry), style: fact),
          ],
        ),
        if (overview != null) ...[
          const SizedBox(height: 10),
          Text(
            overview,
            maxLines: compact ? 2 : 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: tk.text.withValues(alpha: 0.78), fontSize: compact ? 14 : 15, height: 1.5),
          ),
        ],
      ],
    );
  }
}

/// Asks for the title on the stage, or opens its page.
class _Actions extends StatelessWidget {
  const _Actions({
    required this.item,
    required this.compact,
    required this.enabled,
    this.firstFocusNode,
    this.onNavigateLeft,
    this.onNavigateUp,
  });

  final CatalogItem item;
  final bool compact;
  final bool enabled;
  final FocusNode? firstFocusNode;
  final VoidCallback? onNavigateLeft;
  final VoidCallback? onNavigateUp;

  @override
  Widget build(BuildContext context) {
    final entry = WatchlistEntry.fromCatalogItem(item);
    final standing = context.select<RequestDesk, RequestStanding>((desk) => standingOf(desk.known(entry)?.serverState));
    final size = compact ? 44.0 : 50.0;
    void request() => unawaited(requestTitle(context, entry));
    void open() => unawaited(openWantedTitle(context, entry));
    Widget fitted(Widget child) => FittedBox(fit: BoxFit.scaleDown, child: child);
    final ask = standing == RequestStanding.open
        ? FocusableButton(
            focusNode: firstFocusNode,
            onPressed: enabled ? request : null,
            onNavigateLeft: onNavigateLeft,
            onNavigateUp: onNavigateUp,
            child: AuroraButton(
              height: size,
              expand: compact,
              onPressed: enabled ? request : null,
              child: fitted(
                Row(
                  mainAxisSize: .min,
                  children: [
                    const AppIcon(Symbols.add_rounded, size: 24),
                    const SizedBox(width: 6),
                    Text(t.seerr.request),
                  ],
                ),
              ),
            ),
          )
        : RequestButton(entry: entry, expand: compact);
    final more = FocusableButton(
      focusNode: standing == RequestStanding.open ? null : firstFocusNode,
      onPressed: enabled ? open : null,
      onNavigateUp: onNavigateUp,
      child: GlassButton(
        size: size,
        expand: compact,
        onPressed: enabled ? open : null,
        child: fitted(Text(t.cinema.moreInfo, maxLines: 1)),
      ),
    );
    final listed = WatchlistToggle(entry: entry, size: size);
    if (!compact) {
      return Row(
        mainAxisSize: .min,
        spacing: 12,
        children: [
          Flexible(child: ask),
          Flexible(child: more),
          listed,
        ],
      );
    }
    // On one line, however long the words are in the person's language.
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Row(
        spacing: 10,
        children: [
          Expanded(child: ask),
          Expanded(child: more),
          listed,
        ],
      ),
    );
  }
}
