import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../focus/focusable_button.dart';
import '../../i18n/strings.g.dart';
import '../../media/ids.dart';
import '../../media/media_item.dart';
import '../../providers/catalog_sources_provider.dart';
import '../../services/catalog/library_watchlist_candidates.dart';
import '../../theme/aurora.dart';
import '../../utils/app_logger.dart';
import '../../utils/provider_extensions.dart';
import '../../utils/snackbar_helper.dart';
import '../../watchlist/watchlist_entry.dart';
import '../../widgets/app_icon.dart';

/// Keeps a film for another day. Not there for a film that no list can hold.
class WatchlistButton extends StatefulWidget {
  const WatchlistButton({super.key, required this.film, required this.size});

  final MediaItem film;
  final double size;

  @override
  State<WatchlistButton> createState() => _WatchlistButtonState();
}

class _WatchlistButtonState extends State<WatchlistButton> {
  WatchlistCandidate? _list;

  /// The film [_list] was found for; the button waits while it is another.
  MediaItem? _found;

  @override
  void initState() {
    super.initState();
    unawaited(_find());
  }

  @override
  void didUpdateWidget(WatchlistButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.film.globalKey != widget.film.globalKey) unawaited(_find());
  }

  Future<void> _find() async {
    final film = widget.film;
    WatchlistCandidate? list;
    try {
      final lists = await context.read<CatalogSourcesProvider?>()?.watchlistCandidatesFor(
        film,
        client: context.tryGetMediaClientForServer(serverIdOrNull(film.serverId)),
      );
      list = lists?.firstOrNull;
      await list?.source.ensureWatchlistLoaded();
    } catch (error) {
      appLogger.d('What next: no watchlist for this film', error: error);
    }
    if (!mounted || film.globalKey != widget.film.globalKey) return;
    setState(() {
      _list = list;
      _found = film;
    });
  }

  Future<void> _toggle(MediaItem film, WatchlistCandidate list, {required bool add}) async {
    try {
      await mutateWatchlistMembership(film.kind, list, add: add, title: WatchlistEntry.fromLibrary(film));
    } catch (_) {
      if (mounted) showErrorSnackBar(context, t.explore.watchlistUpdateFailed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    final film = _found;
    if (list == null || film == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: list.source.watchlistChanges,
      builder: (context, _) {
        final ready = film.globalKey == widget.film.globalKey;
        final wanted = ready && (list.source.isOnWatchlist(film.kind, list.ids) ?? false);
        void onPressed() {
          if (ready) unawaited(_toggle(film, list, add: !wanted));
        }

        return Padding(
          padding: const EdgeInsets.only(left: 12),
          child: FocusableButton(
            useBackgroundFocus: true,
            onPressed: onPressed,
            child: GlassButton(
              size: widget.size,
              round: true,
              tooltip: wanted ? t.explore.removeFromWatchlist : t.explore.addToWatchlist,
              onPressed: onPressed,
              child: AppIcon(wanted ? Symbols.bookmark_added_rounded : Symbols.bookmark_add_rounded, fill: 1),
            ),
          ),
        );
      },
    );
  }
}
