import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../focus/focusable_button.dart';
import '../../focus/focusable_wrapper.dart';
import '../../i18n/strings.g.dart';
import '../../media/media_kind.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../watchlist/request_desk.dart';
import '../../watchlist/watchlist.dart';
import '../../watchlist/watchlist_entry.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/optimized_media_image.dart';
import 'request_flow.dart';

String wantedKindLabel(WatchlistEntry entry) => entry.anime
    ? t.watchlist.anime
    : entry.kind == MediaKind.movie
    ? t.discover.movie
    : t.discover.tvShow;

/// A wanted title that is not on the server: its poster, and under it the
/// button that asks for it.
class WantedTitleCard extends StatefulWidget {
  const WantedTitleCard({super.key, required this.entry, this.focusNode, this.onNavigateLeft, this.onNavigateUp});

  final WatchlistEntry entry;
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
            child: _Hoverable(
              onTap: () => openWantedTitle(context, entry),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(tk.radiusSm),
                child: _Poster(entry: entry, url: posterUrl),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: MediaQuery.textScalerOf(context).scale(36),
          child: _TitleLines(entry: entry, compact: true),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: WantedTitleCard._controlSize,
          child: Row(
            children: [
              Expanded(child: RequestButton(entry: entry, expand: true)),
              const SizedBox(width: 6),
              WatchlistToggle(entry: entry),
            ],
          ),
        ),
      ],
    );
  }
}

/// A title found outside the server, as a row with what can be done about it.
class WantedTitleRow extends StatelessWidget {
  const WantedTitleRow({
    super.key,
    required this.entry,
    this.overview,
    this.onServer = false,
    this.focusNode,
    this.onNavigateLeft,
    this.onNavigateUp,
  });

  final WatchlistEntry entry;
  final String? overview;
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
        final actions = [
          RequestButton(entry: entry, onServer: onServer),
          const SizedBox(width: 8),
          WatchlistToggle(entry: entry),
        ];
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
            child: _Poster(entry: entry, url: entry.posterUrl),
          ),
        );
        if (narrow) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                focusable(
                  radius: tk.radiusSm,
                  child: _Hoverable(onTap: open, child: poster),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: .start,
                    mainAxisSize: .min,
                    children: [
                      GestureDetector(
                        onTap: open,
                        child: _TitleLines(entry: entry),
                      ),
                      const SizedBox(height: 10),
                      Row(mainAxisSize: .min, children: actions),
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
                  child: _Hoverable(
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
                                _TitleLines(entry: entry),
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
  const _TitleLines({required this.entry, this.compact = false});

  final WatchlistEntry entry;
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
          [if (entry.year case final year?) '$year', wantedKindLabel(entry)].join(' · '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: tk.textMuted, fontSize: compact ? 12 : 13, height: 1.4),
        ),
      ],
    );
  }
}

class _Poster extends StatelessWidget {
  const _Poster({required this.entry, required this.url});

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
        child: _Pill(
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
    return _Pill(
      expand: widget.expand,
      icon: onServer ? Symbols.check_circle_rounded : Symbols.schedule_rounded,
      label: onServer ? t.watchlist.availableNow : t.seerr.statusRequested,
    );
  }
}

/// Puts a title on the list, or takes it off.
class WatchlistToggle extends StatelessWidget {
  const WatchlistToggle({super.key, required this.entry});

  final WatchlistEntry entry;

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
        size: WantedTitleCard._controlSize,
        tooltip: tooltip,
        onPressed: toggle,
        child: AppIcon(Symbols.bookmark_rounded, fill: listed ? 1 : 0, semanticLabel: tooltip),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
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
        border: filled ? null : Border.all(color: tk.outline),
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
            child: _Hoverable(onTap: onTap, child: content),
          );
  }
}

class _Hoverable extends StatefulWidget {
  const _Hoverable({required this.child, required this.onTap, this.fill = false});

  final Widget child;
  final VoidCallback? onTap;

  /// Lights the area up instead of growing it.
  final bool fill;

  @override
  State<_Hoverable> createState() => _HoverableState();
}

class _HoverableState extends State<_Hoverable> {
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
              child: _Poster(entry: entry, url: entry.posterUrl),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(child: _TitleLines(entry: entry)),
          if (onServer) ...[
            const SizedBox(width: 12),
            _Pill(icon: Symbols.check_circle_rounded, label: t.watchlist.availableNow),
          ],
        ],
      ),
    );
  }
}
