import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../focus/focusable_button.dart';
import '../../focus/focusable_wrapper.dart';
import '../../i18n/strings.g.dart';
import '../../media/media_kind.dart';
import '../../services/settings_service.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/platform_detector.dart';
import '../../watchlist/request_desk.dart';
import '../../watchlist/watchlist.dart';
import '../../watchlist/watchlist_entry.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/media_grid_delegate.dart';
import '../../widgets/optimized_media_image.dart';
import '../../widgets/settings_builder.dart';
import '../../widgets/sliver_cross_axis_layout_builder.dart';
import 'request_flow.dart';

String wantedKindLabel(WatchlistEntry entry) => entry.anime
    ? t.watchlist.anime
    : entry.kind == MediaKind.movie
    ? t.discover.movie
    : t.discover.tvShow;

/// A wanted title that is not on the server: its poster, and under it the
/// button that asks for it.
class WantedTitleCard extends StatefulWidget {
  const WantedTitleCard({
    super.key,
    required this.entry,
    this.onServer = false,
    this.note,
    this.focusNode,
    this.onNavigateLeft,
    this.onNavigateUp,
  });

  final WatchlistEntry entry;
  final bool onServer;

  /// Takes the place of the year.
  final String? note;
  final FocusNode? focusNode;
  final VoidCallback? onNavigateLeft;
  final VoidCallback? onNavigateUp;

  /// The room under a poster of [width] for the title and the buttons.
  static double heightFor(BuildContext context, double width) =>
      width * 1.5 + 10 + MediaQuery.textScalerOf(context).scale(36) + 8 + _controlSize;

  static const double _controlSize = 36;

  @override
  State<WantedTitleCard> createState() => _WantedTitleCardState();
}

class _WantedTitleCardState extends State<WantedTitleCard> {
  RequestDesk? _desk;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _desk = context.watch<RequestDesk>();
    _lookUp();
  }

  @override
  void didUpdateWidget(WantedTitleCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.entry != widget.entry) _lookUp();
  }

  /// Only cards that come into view ask: a long list costs nothing until it
  /// is scrolled through.
  void _lookUp() {
    final desk = _desk;
    if (desk == null || !desk.isConnected || desk.known(widget.entry) != null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(desk.lookUp(widget.entry));
    });
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final tk = tokens(context);
    final posterUrl = entry.posterUrl ?? _desk?.known(entry)?.posterFor(500);
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        Expanded(
          child: FocusableWrapper(
            focusNode: widget.focusNode,
            semanticLabel: [entry.title, wantedKindLabel(entry)].join(', '),
            borderRadius: tk.radiusSm,
            onSelect: () => openWantedTitle(context, entry),
            onNavigateLeft: widget.onNavigateLeft,
            onNavigateUp: widget.onNavigateUp,
            child: WantedHover(
              onTap: () => openWantedTitle(context, entry),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(tk.radiusSm),
                child: WantedPoster(entry: entry, url: posterUrl),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: MediaQuery.textScalerOf(context).scale(36),
          child: _TitleLines(entry: entry, note: widget.note, compact: true),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: WantedTitleCard._controlSize,
          child: Row(
            children: [
              Expanded(
                child: RequestButton(entry: entry, onServer: widget.onServer, expand: true),
              ),
              const SizedBox(width: 6),
              WatchlistToggle(entry: entry),
            ],
          ),
        ),
      ],
    );
  }
}

/// A grid of [WantedTitleCard]s.
class WantedTitleGrid extends StatelessWidget {
  const WantedTitleGrid({
    super.key,
    required this.entries,
    this.onServer,
    this.firstFocusNode,
    this.onNavigateLeft,
    this.onNavigateUp,
    this.onNearEnd,
  });

  final List<WatchlistEntry> entries;
  final bool Function(WatchlistEntry entry)? onServer;
  final FocusNode? firstFocusNode;

  /// Out of the first column, and out of the first row.
  final VoidCallback? onNavigateLeft;
  final VoidCallback? onNavigateUp;

  /// Called while the last rows are being built, so that more can be loaded.
  final VoidCallback? onNearEnd;

  @override
  Widget build(BuildContext context) => SettingValueBuilder<int>(
    pref: SettingsService.libraryDensity,
    builder: (context, density, _) => SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: PlatformDetector.pageGutter(context)),
      sliver: SliverCrossAxisLayoutBuilder(
        builder: (context, extent) {
          final geometry = MediaGridGeometry.resolve(context: context, crossAxisExtent: extent, density: density);
          // The cards of the library's grids keep a margin inside their cell.
          final columns = geometry.columnCount;
          final spacing = geometry.spacing + 12;
          final width = (extent - spacing * (columns - 1)) / columns;
          return SliverGrid.builder(
            addAutomaticKeepAlives: false,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              crossAxisSpacing: spacing,
              mainAxisSpacing: 24,
              mainAxisExtent: WantedTitleCard.heightFor(context, width),
            ),
            itemCount: entries.length,
            itemBuilder: (context, index) {
              if (index >= entries.length - columns) onNearEnd?.call();
              final entry = entries[index];
              return WantedTitleCard(
                key: ValueKey(entry.idKeys.firstOrNull ?? entry.titleKey),
                entry: entry,
                onServer: onServer?.call(entry) ?? false,
                focusNode: index == 0 ? firstFocusNode : null,
                onNavigateLeft: index % columns == 0 ? onNavigateLeft : null,
                onNavigateUp: index < columns ? onNavigateUp : null,
              );
            },
          );
        },
      ),
    ),
  );
}

/// A title found outside the server, as a row with what can be done about it.
class WantedTitleRow extends StatelessWidget {
  const WantedTitleRow({
    super.key,
    required this.entry,
    this.overview,
    this.note,
    this.actions,
    this.onServer = false,
    this.focusNode,
    this.onNavigateLeft,
    this.onNavigateUp,
  });

  final WatchlistEntry entry;
  final String? overview;

  /// A line under the title.
  final String? note;

  /// Takes the place of asking for the title and putting it on the list.
  final List<Widget>? actions;
  final bool onServer;
  final FocusNode? focusNode;
  final VoidCallback? onNavigateLeft;
  final VoidCallback? onNavigateUp;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final overview = this.overview;
    return LayoutBuilder(
      builder: (context, constraints) {
        final narrow = constraints.maxWidth < 560;
        final actions =
            this.actions ??
            [RequestButton(entry: entry, onServer: onServer), const SizedBox(width: 8), WatchlistToggle(entry: entry)];
        final posterWidth = narrow ? 68.0 : 84.0;
        void open() => openWantedTitle(context, entry);
        Widget focusable({required double radius, required Widget child}) => FocusableWrapper(
          focusNode: focusNode,
          semanticLabel: [entry.title, wantedKindLabel(entry)].join(', '),
          borderRadius: radius,
          disableScale: true,
          onSelect: open,
          onNavigateLeft: onNavigateLeft,
          onNavigateUp: onNavigateUp,
          child: child,
        );
        final poster = ClipRRect(
          borderRadius: BorderRadius.circular(tk.radiusSm),
          child: SizedBox(
            width: posterWidth,
            height: posterWidth * 1.5,
            child: WantedPoster(entry: entry, url: entry.posterUrl),
          ),
        );
        if (narrow) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                focusable(
                  radius: tk.radiusSm,
                  child: WantedHover(onTap: open, child: poster),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: .start,
                    mainAxisSize: .min,
                    children: [
                      GestureDetector(
                        onTap: open,
                        child: _TitleLines(entry: entry, note: note),
                      ),
                      const SizedBox(height: 10),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Row(mainAxisSize: .min, children: actions),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              Expanded(
                child: focusable(
                  radius: tk.radiusMd,
                  child: WantedHover(
                    onTap: open,
                    fill: true,
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Row(
                        children: [
                          poster,
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: .start,
                              mainAxisSize: .min,
                              children: [
                                _TitleLines(entry: entry, note: note),
                                if (overview != null && overview.isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    overview,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: tk.textMuted, fontSize: 13, height: 1.4),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              ...actions,
            ],
          ),
        );
      },
    );
  }
}

class _TitleLines extends StatelessWidget {
  const _TitleLines({required this.entry, this.note, this.compact = false});

  final WatchlistEntry entry;
  final String? note;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return Column(
      crossAxisAlignment: .start,
      mainAxisSize: .min,
      children: [
        Text(
          entry.title,
          maxLines: compact ? 1 : 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: tk.text, fontSize: compact ? 13 : 15, height: 1.3, fontWeight: FontWeight.w600),
        ),
        Text(
          [
            if (compact && note != null) note! else if (entry.year case final year?) '$year',
            wantedKindLabel(entry),
          ].join(' · '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: tk.textMuted, fontSize: compact ? 12 : 13, height: 1.4),
        ),
        if (note case final note? when !compact)
          Text(
            note,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: tk.textMuted, fontSize: 13, height: 1.4),
          ),
      ],
    );
  }
}

/// The poster of a title, or a mark for its kind.
class WantedPoster extends StatelessWidget {
  const WantedPoster({super.key, required this.entry, required this.url});

  final WatchlistEntry entry;
  final String? url;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return ColoredBox(
      color: tk.surface,
      child: url == null
          ? Center(
              child: AppIcon(
                entry.kind == MediaKind.movie ? Symbols.movie_rounded : Symbols.tv_rounded,
                size: 32,
                color: tk.textMuted.withValues(alpha: 0.5),
              ),
            )
          : OptimizedMediaImage.poster(imagePath: url, width: double.infinity, height: double.infinity),
    );
  }
}

/// Asks for a title, or says that it was asked for or is there already.
class RequestButton extends StatefulWidget {
  const RequestButton({super.key, required this.entry, this.onServer = false, this.expand = false});

  final WatchlistEntry entry;
  final bool onServer;
  final bool expand;

  @override
  State<RequestButton> createState() => _RequestButtonState();
}

class _RequestButtonState extends State<RequestButton> {
  bool _busy = false;

  Future<void> _request() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await requestTitle(context, widget.entry);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final standing = widget.onServer
        ? RequestStanding.onServer
        : context.select<RequestDesk, RequestStanding>((desk) => standingOf(desk.known(widget.entry)?.serverState));
    if (standing == RequestStanding.open) {
      return FocusableButton(
        onPressed: _busy ? null : _request,
        child: TitlePill(
          onTap: _busy ? null : _request,
          expand: widget.expand,
          filled: true,
          icon: Symbols.add_rounded,
          label: t.seerr.request,
          busy: _busy,
        ),
      );
    }
    final onServer = standing == RequestStanding.onServer;
    return TitlePill(
      expand: widget.expand,
      icon: onServer ? Symbols.check_circle_rounded : Symbols.schedule_rounded,
      label: onServer ? t.watchlist.availableNow : t.seerr.statusRequested,
    );
  }
}

/// Puts a title on the list, or takes it off.
class WatchlistToggle extends StatelessWidget {
  const WatchlistToggle({super.key, required this.entry, this.size = WantedTitleCard._controlSize});

  final WatchlistEntry entry;
  final double size;

  @override
  Widget build(BuildContext context) {
    final listed = context.select<Watchlist, bool>((list) => list.contains(entry));
    final tooltip = listed ? t.explore.removeFromWatchlist : t.explore.addToWatchlist;
    void toggle() {
      final list = context.read<Watchlist>();
      listed ? list.remove(entry) : list.addAll([entry]);
    }

    return FocusableButton(
      onPressed: toggle,
      child: GlassButton(
        round: true,
        size: size,
        tooltip: tooltip,
        onPressed: toggle,
        child: AppIcon(Symbols.bookmark_rounded, fill: listed ? 1 : 0, semanticLabel: tooltip),
      ),
    );
  }
}

class TitlePill extends StatelessWidget {
  const TitlePill({
    super.key,
    required this.icon,
    required this.label,
    this.onTap,
    this.filled = false,
    this.expand = false,
    this.busy = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool filled;
  final bool expand;
  final bool busy;

  /// Under this width the label needs all of the room.
  static const double _roomForIcon = 100;

  @override
  Widget build(BuildContext context) => expand
      ? LayoutBuilder(
          builder: (context, constraints) => _build(context, showIcon: constraints.maxWidth >= _roomForIcon),
        )
      : _build(context, showIcon: true);

  Widget _build(BuildContext context, {required bool showIcon}) {
    final tk = tokens(context);
    final ink = filled ? tk.onAurora : tk.textMuted;
    final content = Container(
      height: WantedTitleCard._controlSize,
      width: expand ? double.infinity : null,
      padding: EdgeInsets.symmetric(horizontal: expand ? 8 : 16),
      decoration: BoxDecoration(
        gradient: filled ? tk.aurora : null,
        borderRadius: BorderRadius.circular(WantedTitleCard._controlSize / 2),
        border: filled ? tk.auroraRim : Border.all(color: tk.outline),
      ),
      child: Center(
        widthFactor: 1,
        child: Stack(
          alignment: Alignment.center,
          children: [
            // Keeps its place while busy, so that nothing around it moves.
            Opacity(
              opacity: busy ? 0 : 1,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: .min,
                  children: [
                    if (showIcon) ...[AppIcon(icon, size: 17, color: ink), const SizedBox(width: 5)],
                    Text(
                      label,
                      maxLines: 1,
                      style: TextStyle(color: ink, fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ),
            if (busy) SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2, color: ink)),
          ],
        ),
      ),
    );
    return onTap == null
        ? content
        : Semantics(
            button: true,
            child: WantedHover(onTap: onTap, child: content),
          );
  }
}

/// Answers to the mouse: grows, or lights up where it would push others away.
class WantedHover extends StatefulWidget {
  const WantedHover({super.key, required this.child, required this.onTap, this.fill = false});

  final Widget child;
  final VoidCallback? onTap;

  /// Lights the area up instead of growing it.
  final bool fill;

  @override
  State<WantedHover> createState() => _WantedHoverState();
}

class _WantedHoverState extends State<WantedHover> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: widget.fill
            ? AnimatedContainer(
                duration: tk.fast,
                decoration: BoxDecoration(
                  color: tk.text.withValues(alpha: _hovered ? 0.06 : 0),
                  borderRadius: BorderRadius.circular(tk.radiusMd),
                ),
                child: widget.child,
              )
            : AnimatedScale(scale: _hovered ? 1.03 : 1, duration: tk.fast, curve: Curves.easeOut, child: widget.child),
      ),
    );
  }
}

/// A title of a list that is about to be added.
class WantedTitlePreview extends StatelessWidget {
  const WantedTitlePreview({super.key, required this.entry, required this.onServer});

  final WatchlistEntry entry;
  final bool onServer;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(tk.radiusXs),
            child: SizedBox(
              width: 44,
              height: 66,
              child: WantedPoster(entry: entry, url: entry.posterUrl),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(child: _TitleLines(entry: entry)),
          if (onServer) ...[
            const SizedBox(width: 12),
            TitlePill(icon: Symbols.check_circle_rounded, label: t.watchlist.availableNow),
          ],
        ],
      ),
    );
  }
}
