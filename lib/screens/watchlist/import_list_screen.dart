import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../focus/focusable_button.dart';
import '../../focus/focusable_text_field.dart';
import '../../i18n/strings.g.dart';
import '../../services/file_picker_service.dart';
import '../../services/trackers/anime_mappings_store.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/app_logger.dart';
import '../../utils/platform_detector.dart';
import '../../utils/snackbar_helper.dart';
import '../../watchlist/library_titles.dart';
import '../../watchlist/list_import.dart';
import '../../watchlist/list_sites.dart';
import '../../watchlist/name_list.dart';
import '../../watchlist/request_desk.dart';
import '../../watchlist/watchlist.dart';
import '../../watchlist/watchlist_entry.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/focusable_tab_chip.dart';
import '../../widgets/focused_scroll_scaffold.dart';
import '../../widgets/pill_input_decoration.dart';
import 'wanted_title.dart';

/// Brings a list over from MyAnimeList, AniList or an exported file. Shows
/// what is on it before anything is added.
class ImportListScreen extends StatefulWidget {
  const ImportListScreen({super.key});

  @override
  State<ImportListScreen> createState() => _ImportListScreenState();
}

class _ImportListScreenState extends State<ImportListScreen> {
  /// Null reads a file.
  ListSite? _site = ListSite.myAnimeList;
  final _name = TextEditingController();
  final _nameFocus = FocusNode(debugLabel: 'ImportList:Name');
  final _getFocus = FocusNode(debugLabel: 'ImportList:Get');

  bool _reading = false;

  /// How far a list of names is, and the names nothing was found for.
  String? _progress;
  List<String> _unknown = const [];

  /// Names of which only a part fits, with what they were taken for.
  List<({String name, WatchlistEntry title})> _guessed = const [];
  String? _error;
  List<ImportedTitle>? _titles;
  LibraryTitles? _library;
  final Set<ListStatus> _wanted = {ListStatus.planned, ListStatus.watching};
  int _round = 0;

  // Worked out from the above whenever it changes.
  List<WatchlistEntry> _new = const [];
  int _known = 0;
  int _onServer = 0;

  @override
  void dispose() {
    _name.dispose();
    _nameFocus.dispose();
    _getFocus.dispose();
    super.dispose();
  }

  void _choose(ListSite? site) {
    _round++;
    setState(() {
      _site = site;
      _reading = false;
      _error = null;
      _titles = null;
      _progress = null;
      _unknown = const [];
      _guessed = const [];
    });
  }

  Future<void> _fromSite(ListSite site) async {
    final name = ListSite.userNameIn(_name.text);
    if (name.isEmpty) {
      _nameFocus.requestFocus();
      return;
    }
    await _read(() => site.fetch(name));
  }

  Future<void> _fromFile() async {
    final picked = await FilePickerService.instance.pickFiles(withData: true);
    final bytes = picked?.files.firstOrNull?.bytes;
    if (bytes == null || !mounted) return;
    await _read(() async {
      final names = readNameList(bytes);
      return names == null ? readListFile(bytes) : await _fromNames(names);
    });
  }

  Future<List<ImportedTitle>> _fromNames(List<String> names) async {
    final round = _round;
    final desk = context.read<RequestDesk>();
    final connected = await desk.connect();
    void show(int done) {
      if (mounted && round == _round) setState(() => _progress = '$done / ${names.length}');
    }

    show(0);
    final found = await NameFinder(search: connected ? desk.search : null, onProgress: show).find(names);
    if (mounted && round == _round) {
      _unknown = found.unknown;
      _guessed = found.guessed;
    }
    return found.titles;
  }

  Future<void> _read(Future<List<ImportedTitle>> Function() read) async {
    final round = ++_round;
    final server = context.read<ServerTitles>();
    setState(() {
      _reading = true;
      _error = null;
      _titles = null;
      _progress = null;
      _unknown = const [];
      _guessed = const [];
    });
    String? error;
    List<ImportedTitle>? titles;
    LibraryTitles? library;
    try {
      titles = await read();
      if (titles.isEmpty && _unknown.isEmpty) error = t.watchlist.emptyList;
      titles = await _withIds(titles);
      library = await server.load();
    } on ListSiteException catch (e) {
      final site = (_site ?? ListSite.aniList).label;
      error = switch (e.problem) {
        ListSiteProblem.notFound => t.watchlist.listNotFound(site: site),
        ListSiteProblem.unavailable => t.watchlist.siteUnavailable(site: site),
      };
    } on UnreadableListException {
      error = t.watchlist.unreadableFile;
    }
    if (!mounted || round != _round) return;
    setState(() {
      _reading = false;
      _error = error;
      _titles = error == null ? titles : null;
      _library = library;
      final present = {for (final title in titles ?? const <ImportedTitle>[]) title.status};
      // A list of only watched titles would otherwise look empty.
      _wanted
        ..clear()
        ..addAll({ListStatus.planned, ListStatus.watching});
      if (present.isNotEmpty && present.intersection(_wanted).isEmpty) _wanted.addAll(present);
      _count();
    });
  }

  /// The mapping is a file from the internet; without it a title is still
  /// recognised by its name.
  static Future<List<ImportedTitle>> _withIds(List<ImportedTitle> titles) async {
    try {
      final rowOf = AnimeMappingsStore.instance.lookupByMal;
      return [for (final item in titles) (title: await withDatabaseIds(item.title, rowOf), status: item.status)];
    } catch (error) {
      appLogger.w('Anime of the list could not be matched to series', error: error);
      return titles;
    }
  }

  void _count() {
    final list = context.read<Watchlist>();
    final titles = distinctTitles([
      for (final item in _titles ?? const <ImportedTitle>[])
        if (_wanted.contains(item.status)) item.title,
    ]);
    _new = [
      for (final title in titles)
        if (!list.contains(title)) title,
    ];
    _known = titles.length - _new.length;
    _onServer = _new.where((title) => _library?.find(title) != null).length;
  }

  void _add() {
    final added = context.read<Watchlist>().addAll(_new);
    showSuccessSnackBar(context, added == 0 ? t.watchlist.full : t.watchlist.added(n: added));
    Navigator.pop(context);
  }

  static String _statusLabel(ListStatus status) => switch (status) {
    ListStatus.planned => t.watchlist.statusPlanned,
    ListStatus.watching => t.watchlist.statusWatching,
    ListStatus.paused => t.watchlist.statusPaused,
    ListStatus.dropped => t.watchlist.statusDropped,
    ListStatus.completed => t.watchlist.statusCompleted,
  };

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final gutter = PlatformDetector.pageGutter(context);
    return FocusedScrollScaffold(
      title: Text(t.watchlist.importTitle),
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(gutter, 8, gutter, 0),
          sliver: SliverToBoxAdapter(
            child: Align(
              alignment: Alignment.centerLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Column(
                  crossAxisAlignment: .start,
                  children: [
                    Text(t.watchlist.importIntro, style: TextStyle(color: tk.textMuted, fontSize: 15, height: 1.45)),
                    const SizedBox(height: 22),
                    TabChipStrip(
                      children: [
                        for (final site in [...ListSite.values, null])
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: FocusableTabChip(
                              label: site?.label ?? t.watchlist.fromFile,
                              isSelected: _site == site,
                              onSelect: () => _choose(site),
                              onNavigateRight: () => FocusScope.of(context).focusInDirection(TraversalDirection.right),
                              onNavigateLeft: () => FocusScope.of(context).focusInDirection(TraversalDirection.left),
                              onNavigateDown: (_site == null ? _getFocus : _nameFocus).requestFocus,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 22),
                    _source(tk),
                    if (_error case final error?) ...[
                      const SizedBox(height: 18),
                      Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error, height: 1.4)),
                    ],
                    if (_titles case final titles?) _summary(tk, titles),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (_titles != null)
          SliverPadding(
            padding: EdgeInsets.fromLTRB(gutter, 12, gutter, 24),
            sliver: SliverList.builder(
              itemCount: _new.length,
              itemBuilder: (context, index) =>
                  WantedTitlePreview(entry: _new[index], onServer: _library?.find(_new[index]) != null),
            ),
          ),
      ],
    );
  }

  Widget _source(MonoTokens tk) {
    final site = _site;
    final label = _reading
        ? [t.watchlist.reading, ?_progress].join('  ')
        : site == null
        ? t.watchlist.chooseFile
        : t.watchlist.getList;
    final action = _reading
        ? null
        : site == null
        ? _fromFile
        : () => _fromSite(site);
    final button = FocusableButton(
      focusNode: _getFocus,
      onPressed: action,
      child: AuroraButton(onPressed: action, child: Text(label)),
    );
    if (site == null) {
      return Column(
        crossAxisAlignment: .start,
        children: [
          Text(t.watchlist.fileMessage, style: TextStyle(color: tk.text, fontSize: 15, height: 1.45)),
          const SizedBox(height: 18),
          button,
        ],
      );
    }
    return Column(
      crossAxisAlignment: .start,
      children: [
        FocusableTextField(
          controller: _name,
          focusNode: _nameFocus,
          enabled: !_reading,
          autocorrect: false,
          textInputAction: TextInputAction.done,
          decoration: pillInputDecoration(context, hintText: t.watchlist.userName(site: site.label)),
          onSubmitted: (_) => unawaited(_fromSite(site)),
          onNavigateDown: _getFocus.requestFocus,
        ),
        const SizedBox(height: 16),
        button,
      ],
    );
  }

  Widget _summary(MonoTokens tk, List<ImportedTitle> titles) {
    final counts = <ListStatus, int>{};
    for (final item in titles) {
      counts.update(item.status, (count) => count + 1, ifAbsent: () => 1);
    }
    final add = _new.isEmpty ? null : _add;
    return Column(
      crossAxisAlignment: .start,
      children: [
        const SizedBox(height: 30),
        if (counts.length > 1) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final status in ListStatus.values)
                if (counts[status] case final count?)
                  FocusableTabChip(
                    label: '${_statusLabel(status)}  $count',
                    isSelected: _wanted.contains(status),
                    onSelect: () => setState(() {
                      if (!_wanted.remove(status)) _wanted.add(status);
                      _count();
                    }),
                    onNavigateRight: () => FocusScope.of(context).focusInDirection(TraversalDirection.right),
                    onNavigateLeft: () => FocusScope.of(context).focusInDirection(TraversalDirection.left),
                  ),
            ],
          ),
          const SizedBox(height: 20),
        ],
        if (titles.isNotEmpty)
          FocusableButton(
            onPressed: add,
            child: AuroraButton(
              onPressed: add,
              child: Row(
                mainAxisSize: .min,
                children: [
                  const AppIcon(Symbols.bookmark_add_rounded, size: 20),
                  const SizedBox(width: 8),
                  Text(_new.isEmpty ? t.watchlist.nothingNew : t.watchlist.addCount(n: _new.length)),
                ],
              ),
            ),
          ),
        if (_onServer > 0 || _known > 0) ...[
          const SizedBox(height: 14),
          Text(
            [
              if (_onServer > 0) t.watchlist.summaryOnServer(n: _onServer),
              if (_known > 0) t.watchlist.summaryKnown(n: _known),
            ].join('  ·  '),
            style: TextStyle(color: tk.textMuted, fontSize: 14),
          ),
        ],
        if (_guessed.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(t.watchlist.guessedNames, style: TextStyle(color: tk.textMuted, fontSize: 14, height: 1.45)),
          for (final guess in _guessed)
            Text(
              '${guess.name}  →  ${guess.title.title}',
              style: TextStyle(color: tk.text, fontSize: 14, height: 1.45),
            ),
        ],
        if (_unknown.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            t.watchlist.notRecognised(names: _unknown.join(', ')),
            style: TextStyle(color: tk.text, fontSize: 14, height: 1.45),
          ),
        ],
      ],
    );
  }
}
