import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../i18n/strings.g.dart';
import '../../mixins/debounced_media_search.dart';
import '../../models/catalog/catalog_item.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/focus_utils.dart';
import '../../utils/platform_detector.dart';
import '../../watchlist/library_titles.dart';
import '../../watchlist/request_desk.dart';
import '../../watchlist/watchlist_entry.dart';
import '../../widgets/focused_scroll_scaffold.dart';
import '../../widgets/loading_indicator_box.dart';
import '../../widgets/search_input_field.dart';
import '../libraries/state_messages.dart';
import 'request_flow.dart';
import 'wanted_title.dart';

/// Finds any film, series or anime, on the server or not, to put it on the
/// list or ask for it.
class AddTitlesScreen extends StatefulWidget {
  const AddTitlesScreen({super.key, this.query = ''});

  final String query;

  @override
  State<AddTitlesScreen> createState() => _AddTitlesScreenState();
}

class _AddTitlesScreenState extends State<AddTitlesScreen> with DebouncedMediaSearch<AddTitlesScreen, CatalogItem> {
  LibraryTitles? _library;
  List<CatalogItem> _trending = const [];
  bool _connecting = true;

  @override
  String get searchDebugLabel => 'AddTitles';

  @override
  void initState() {
    super.initState();
    FocusUtils.requestFocusAfterBuild(this, searchFocusNode);
    unawaited(_open());
    unawaited(_loadLibrary());
  }

  Future<void> _loadLibrary() async {
    final library = await context.read<ServerTitles>().load();
    if (mounted) setState(() => _library = library);
  }

  Future<void> _open() async {
    final desk = context.read<RequestDesk>();
    final connected = await desk.connect();
    if (!mounted) return;
    setState(() => _connecting = false);
    if (connected) await _start();
  }

  Future<void> _connect() async {
    if (await connectRequests(context) && mounted) await _start();
  }

  Future<void> _start() async {
    if (widget.query.isNotEmpty && searchController.text.isEmpty) searchController.text = widget.query;
    try {
      final trending = await context.read<RequestDesk>().trending();
      if (mounted) setState(() => _trending = trending);
    } catch (_) {
      // The search works without it.
    }
  }

  @override
  Future<List<CatalogItem>> performSearchQuery(String query) => context.read<RequestDesk>().search(query);

  @override
  Widget build(BuildContext context) {
    final connected = context.select<RequestDesk, bool>((desk) => desk.isConnected);
    final gutter = PlatformDetector.pageGutter(context);
    final searching = searchController.text.trim().isNotEmpty;
    final shown = searching ? searchResults : _trending;
    return FocusedScrollScaffold(
      title: Text(t.watchlist.add),
      slivers: [
        SliverToBoxAdapter(
          child: SearchInputField(
            controller: searchController,
            focusNode: searchFocusNode,
            debugLabel: searchDebugLabel,
            hintText: t.watchlist.searchHint,
            onNavigateDown: shown.isNotEmpty ? firstResultFocusNode.requestFocus : null,
            onEditingComplete: PlatformDetector.isTV() ? handleSearchSubmit : null,
          ),
        ),
        if (!connected)
          _connecting
              ? LoadingIndicatorBox.sliver
              : SliverFillRemaining(
                  hasScrollBody: false,
                  child: StateMessageWidget(
                    message: t.watchlist.connectTitle,
                    subtitle: t.watchlist.connectNeeded,
                    icon: Symbols.playlist_add_rounded,
                    actionLabel: t.watchlist.connectAction,
                    actionIcon: Symbols.lock_open_rounded,
                    onAction: _connect,
                  ),
                )
        else if (isSearching)
          LoadingIndicatorBox.sliver
        else if (searching && lastSearchFailed)
          SliverFillRemaining(
            hasScrollBody: false,
            child: StateMessageWidget(message: t.watchlist.searchFailed, icon: Symbols.error_rounded),
          )
        else if (searching && hasSearched && shown.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: StateMessageWidget(
              message: t.messages.noResultsFound,
              subtitle: t.search.tryDifferentTerm,
              icon: Symbols.search_off_rounded,
            ),
          )
        else ...[
          if (!searching && shown.isNotEmpty)
            SliverPadding(
              padding: EdgeInsets.fromLTRB(gutter, 12, gutter, 0),
              sliver: SliverToBoxAdapter(child: WatchlistHeading(t.watchlist.trending)),
            ),
          buildResultsSliver(childCount: shown.length, padding: EdgeInsets.fromLTRB(gutter, 12, gutter, 24), (
            context,
            index,
          ) {
            final entry = WatchlistEntry.fromCatalogItem(shown[index]);
            return WantedTitleRow(
              key: ValueKey(shown[index].identityKey),
              entry: entry,
              overview: shown[index].overview,
              onServer: _library?.find(entry) != null,
              focusNode: index == 0 ? firstResultFocusNode : null,
              onNavigateUp: index == 0 ? searchFocusNode.requestFocus : null,
            );
          }),
        ],
      ],
    );
  }
}

/// The name of a group of titles.
class WatchlistHeading extends StatelessWidget {
  const WatchlistHeading(this.text, {super.key, this.count});

  final String text;
  final int? count;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: text),
          if (count case final count?)
            TextSpan(
              text: '   $count',
              style: TextStyle(color: tk.textMuted, fontWeight: FontWeight.w500),
            ),
        ],
      ),
      style: TextStyle(color: tk.text, fontSize: 19, fontWeight: FontWeight.w700),
    );
  }
}
