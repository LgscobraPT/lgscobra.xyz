import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../focus/focusable_button.dart';
import '../../focus/focusable_wrapper.dart';
import '../../i18n/strings.g.dart';
import '../../models/catalog/catalog_item.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/formatters.dart';
import '../../watchlist/request_desk.dart';
import '../../watchlist/watchlist_entry.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/home_stage.dart';
import '../../widgets/optimized_media_image.dart';
import 'request_flow.dart';
import 'wanted_title.dart';

/// Whether something can still come of a request.
bool isUnderWay(RequestProgress progress) => switch (progress) {
  RequestProgress.waiting || RequestProgress.onItsWay || RequestProgress.partlyOnServer => true,
  RequestProgress.onServer || RequestProgress.declined || RequestProgress.failed => false,
};

/// Where a request stands, in words. [short] leaves out how long it will take.
String requestStatus(TitleRequest request, {bool short = false, DateTime? now}) {
  final download = request.download;
  if (download != null && isUnderWay(request.progress)) {
    final left = download.readyAt?.difference(now ?? DateTime.now());
    return [
      t.requests.downloading(percent: (download.done * 100).floor()),
      if (!short && left != null && left.inMinutes > 0)
        t.requests.readyIn(time: formatDurationTextual(left.inMilliseconds)),
    ].join(', ');
  }
  return switch (request.progress) {
    RequestProgress.waiting => t.requests.waiting,
    RequestProgress.onItsWay => t.requests.onItsWay,
    RequestProgress.partlyOnServer => t.requests.partlyOnServer,
    RequestProgress.onServer => t.watchlist.availableNow,
    RequestProgress.declined => t.requests.declined,
    RequestProgress.failed => t.requests.failed,
  };
}

/// The way of a request in three stops: asked for, approved, on the server.
class RequestTrack extends StatelessWidget {
  const RequestTrack({super.key, required this.request, this.labels = false});

  final TitleRequest request;
  final bool labels;

  static const _dot = 14.0;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final progress = request.progress;
    // How full the way to the second and to the third stop is. A part of it
    // stands for being on the way where nobody knows how far.
    final (toApproved, toServer) = switch (progress) {
      RequestProgress.waiting => (0.4, 0.0),
      RequestProgress.onItsWay => (1.0, request.download?.done ?? 0.3),
      RequestProgress.partlyOnServer => (1.0, request.download?.done ?? 0.6),
      RequestProgress.onServer => (1.0, 1.0),
      RequestProgress.declined => (1.0, 0.0),
      RequestProgress.failed => (1.0, 1.0),
    };
    final track = Row(
      children: [
        _stop(tk, reached: true),
        Expanded(child: _way(tk, toApproved)),
        _stop(tk, reached: toApproved == 1, stopped: progress == RequestProgress.declined),
        Expanded(child: _way(tk, toServer)),
        _stop(tk, reached: toServer == 1, stopped: progress == RequestProgress.failed),
      ],
    );
    if (!labels) return ExcludeSemantics(child: track);
    Widget label(String text, bool reached, TextAlign align) => Expanded(
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: align,
        style: TextStyle(color: reached ? tk.text : tk.textMuted, fontSize: 12, fontWeight: FontWeight.w500),
      ),
    );
    return ExcludeSemantics(
      child: Column(
        mainAxisSize: .min,
        children: [
          track,
          const SizedBox(height: 6),
          Row(
            children: [
              label(t.requests.stepAsked, true, TextAlign.start),
              label(
                progress == RequestProgress.declined ? t.requests.declined : t.requests.stepApproved,
                toApproved == 1,
                TextAlign.center,
              ),
              label(
                progress == RequestProgress.failed ? t.requests.failed : t.watchlist.availableNow,
                toServer == 1,
                TextAlign.end,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _way(MonoTokens tk, double filled) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(2),
      child: ColoredBox(
        color: tk.text.withValues(alpha: 0.12),
        child: SizedBox(
          height: 4,
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: filled),
            duration: tk.expressive,
            curve: Easing.emphasizedDecelerate,
            builder: (context, value, child) =>
                FractionallySizedBox(alignment: AlignmentDirectional.centerStart, widthFactor: value, child: child),
            child: DecoratedBox(decoration: BoxDecoration(gradient: tk.auroraLine)),
          ),
        ),
      ),
    ),
  );

  Widget _stop(MonoTokens tk, {required bool reached, bool stopped = false}) => Container(
    width: _dot,
    height: _dot,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      gradient: reached && !stopped ? tk.auroraLine : null,
      color: stopped ? tk.text.withValues(alpha: 0.2) : null,
      border: reached || stopped ? null : Border.all(color: tk.text.withValues(alpha: 0.3), width: 2),
    ),
    child: reached || stopped
        ? AppIcon(
            stopped ? Symbols.close_rounded : Symbols.check_rounded,
            size: 10,
            color: stopped ? tk.text : tk.onAurora,
          )
        : null,
  );
}

/// Finds out what a request is about, which Seerr lists by its id alone.
class _Named extends StatefulWidget {
  const _Named({required this.request, required this.builder});

  final TitleRequest request;
  final Widget Function(BuildContext context, WatchlistEntry entry, CatalogItem? found) builder;

  @override
  State<_Named> createState() => _NamedState();
}

class _NamedState extends State<_Named> {
  bool _lookedUp = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_lookUp());
    });
  }

  Future<void> _lookUp() async {
    await context.read<RequestDesk>().lookUp(widget.request.entry);
    if (mounted) setState(() => _lookedUp = true);
  }

  @override
  Widget build(BuildContext context) {
    final asked = widget.request.entry;
    final found = context.select<RequestDesk, CatalogItem?>((desk) => desk.known(asked));
    final entry = found == null
        ? asked.copyWith(title: _lookedUp ? t.common.unknown : '')
        : WatchlistEntry.fromCatalogItem(found);
    return widget.builder(context, entry, found);
  }
}

String? _seasons(TitleRequest request) =>
    request.seasons.isEmpty ? null : t.requests.seasons(list: request.seasons.join(', '));

/// A request in the row at the top of the page: what it is and how far.
class RequestStripCard extends StatelessWidget {
  const RequestStripCard({super.key, required this.request, this.onNavigateLeft});

  final TitleRequest request;
  final VoidCallback? onNavigateLeft;

  static const double width = 340;
  static double heightOf(BuildContext context) => 52 + MediaQuery.textScalerOf(context).scale(64);

  @override
  Widget build(BuildContext context) => _Named(
    request: request,
    builder: (context, entry, found) {
      final tk = tokens(context);
      final status = requestStatus(request);
      void open() => openWantedTitle(context, entry);
      return SizedBox(
        width: width,
        child: FocusableWrapper(
          semanticLabel: '${entry.title}, $status',
          borderRadius: tk.radiusMd,
          onSelect: open,
          onNavigateLeft: onNavigateLeft,
          child: WantedHover(
            onTap: open,
            child: _Panel(
              child: Row(
                crossAxisAlignment: .stretch,
                children: [
                  AspectRatio(
                    aspectRatio: 2 / 3,
                    child: WantedPoster(entry: entry, url: entry.posterUrl),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: .center,
                      crossAxisAlignment: .start,
                      children: [
                        Text(
                          entry.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: tk.text, fontSize: 15, fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          requestStatus(request, short: true),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: tk.textMuted, fontSize: 13),
                        ),
                        const SizedBox(height: 12),
                        RequestTrack(request: request),
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// A request among all of the person's: its picture, its way, and what can be
/// done about it.
class RequestPanel extends StatelessWidget {
  const RequestPanel({
    super.key,
    required this.request,
    required this.onCancel,
    this.onPlay,
    this.onNavigateLeft,
    this.onNavigateUp,
  });

  final TitleRequest request;
  final ValueChanged<String> onCancel;

  /// Null while the title is not on the server.
  final VoidCallback? onPlay;
  final VoidCallback? onNavigateLeft;
  final VoidCallback? onNavigateUp;

  static const _narrow = 640.0;
  static const _pictureHeight = 132.0;

  @override
  Widget build(BuildContext context) => _Named(
    request: request,
    builder: (context, entry, found) => LayoutBuilder(
      builder: (context, constraints) => _build(context, entry, found, narrow: constraints.maxWidth < _narrow),
    ),
  );

  Widget _build(BuildContext context, WatchlistEntry entry, CatalogItem? found, {required bool narrow}) {
    final tk = tokens(context);
    final status = requestStatus(request);
    void open() => openWantedTitle(context, entry);
    void cancel() => onCancel(entry.title);
    final backdrop = narrow ? null : found?.backdropFor(780);
    final facts = [if (entry.year case final year?) '$year', wantedKindLabel(entry), ?_seasons(request)].join(' · ');
    final actions = [
      if (onPlay case final play?)
        FocusableButton(
          onPressed: play,
          child: TitlePill(onTap: play, filled: true, icon: Symbols.play_arrow_rounded, label: t.common.play),
        ),
      if (request.progress == RequestProgress.waiting)
        FocusableButton(
          onPressed: cancel,
          child: GlassButton(
            round: true,
            size: 36,
            tooltip: t.requests.cancel,
            onPressed: cancel,
            child: AppIcon(Symbols.close_rounded, semanticLabel: t.requests.cancel),
          ),
        ),
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: _Panel(
        child: Row(
          children: [
            Expanded(
              child: FocusableWrapper(
                semanticLabel: '${entry.title}, $status',
                borderRadius: tk.radiusMd,
                disableScale: true,
                onSelect: open,
                onNavigateLeft: onNavigateLeft,
                onNavigateUp: onNavigateUp,
                child: WantedHover(
                  onTap: open,
                  fill: true,
                  child: Row(
                    children: [
                      SizedBox(
                        height: _pictureHeight,
                        width: narrow ? _pictureHeight * 2 / 3 : _pictureHeight * 16 / 9,
                        child: backdrop == null
                            ? WantedPoster(entry: entry, url: entry.posterUrl)
                            : OptimizedMediaImage(
                                imagePath: backdrop,
                                width: _pictureHeight * 16 / 9,
                                height: _pictureHeight,
                                alignment: kBackdropFocus,
                              ),
                      ),
                      SizedBox(width: narrow ? 14 : 22),
                      Expanded(
                        child: Column(
                          mainAxisSize: .min,
                          crossAxisAlignment: .start,
                          children: [
                            Text(
                              entry.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: tk.text, fontSize: narrow ? 15 : 18, fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              facts,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: tk.textMuted, fontSize: 13),
                            ),
                            const SizedBox(height: 12),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 620),
                              child: RequestTrack(request: request, labels: !narrow),
                            ),
                            SizedBox(height: narrow ? 8 : 6),
                            // With its stops named, only what they do not say.
                            if (narrow || isUnderWay(request.progress))
                              Text(
                                status,
                                maxLines: narrow ? 2 : 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: tk.text, fontSize: 13, fontWeight: FontWeight.w600),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            SizedBox(width: narrow ? 10 : 24),
            ...actions,
            if (actions.isNotEmpty) SizedBox(width: narrow ? 12 : 22),
          ],
        ),
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(tk.radiusMd),
        gradient: LinearGradient(
          colors: [tk.auroraColors[1].withValues(alpha: 0.26), tk.auroraColors[0].withValues(alpha: 0.12)],
        ),
        border: Border.all(color: tk.text.withValues(alpha: 0.08)),
      ),
      child: child,
    );
  }
}
