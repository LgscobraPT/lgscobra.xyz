import 'dart:async';

import 'package:flutter/material.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../../media/media_item_types.dart';
import '../../../media/media_kind.dart';
import '../../../media/media_server_client.dart';
import '../../../services/settings_service.dart';
import '../../../theme/mono_tokens.dart';
import '../../../utils/app_logger.dart';
import '../../../utils/formatters.dart';
import '../../../utils/media_image_helper.dart';
import '../../../widgets/focusable_tab_chip.dart';
import '../../../widgets/growing_card.dart';
import '../../../widgets/optimized_media_image.dart';
import '../people_screen.dart';
import '../person_tiles.dart';

/// The episodes of a series, to choose one from.
class EpisodeChooser extends StatefulWidget {
  const EpisodeChooser({
    super.key,
    required this.series,
    required this.client,
    required this.edge,
    required this.onPick,
  });

  final MediaItem series;
  final MediaServerClient? client;
  final double edge;
  final ValueChanged<MediaItem> onPick;

  @override
  State<EpisodeChooser> createState() => _EpisodeChooserState();
}

class _EpisodeChooserState extends State<EpisodeChooser> {
  final List<FocusNode> _chips = [];
  final ScrollController _scroll = ScrollController();
  List<MediaItem> _seasons = const [];
  int _season = 0;
  List<MediaItem>? _episodes;
  bool _failed = false;
  int _turn = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_loadSeasons());
  }

  @override
  void dispose() {
    for (final chip in _chips) {
      chip.dispose();
    }
    _scroll.dispose();
    super.dispose();
  }

  Future<List<MediaItem>> _childrenOf(String id) async => await widget.client?.fetchChildren(id) ?? const [];

  Future<void> _loadSeasons() async {
    if (_failed) setState(() => _failed = false);
    try {
      final children = await _childrenOf(widget.series.id);
      if (!mounted) return;
      final seasons = [
        for (final child in children)
          if (child.kind == MediaKind.season) child,
      ];
      setState(() {
        _seasons = seasons;
        _chips.addAll([for (final _ in seasons) FocusNode()]);
        // The specials come first there, and are nobody's favourite.
        _season = seasons.indexWhere((season) => season.index != 0).clamp(0, seasons.length);
      });
      if (seasons.isEmpty) {
        // A series can do without seasons.
        setState(() => _episodes = [...children.where((child) => child.isEpisode)]);
      } else {
        await _loadEpisodes();
      }
    } catch (error, stackTrace) {
      _fail(error, stackTrace);
    }
  }

  Future<void> _loadEpisodes() async {
    final turn = ++_turn;
    setState(() {
      _episodes = null;
      _failed = false;
    });
    try {
      final children = await _childrenOf(_seasons[_season].id);
      if (!mounted || turn != _turn) return;
      if (_scroll.hasClients) _scroll.jumpTo(0);
      setState(() => _episodes = [...children.where((child) => child.isEpisode)]);
    } catch (error, stackTrace) {
      if (turn == _turn) _fail(error, stackTrace);
    }
  }

  void _fail(Object error, StackTrace stackTrace) {
    appLogger.w('Episodes could not be loaded', error: error, stackTrace: stackTrace);
    if (mounted) setState(() => _failed = true);
  }

  void _choose(int season) {
    if (season == _season) return;
    _season = season;
    unawaited(_loadEpisodes());
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_seasons.length > 1)
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.fromLTRB(widget.edge, 0, widget.edge, 16),
          child: Row(
            spacing: 8,
            children: [
              for (final (i, season) in _seasons.indexed)
                FocusableTabChip(
                  focusNode: _chips[i],
                  label: season.title ?? t.common.seasonNumber(number: '${season.index ?? i + 1}'),
                  isSelected: i == _season,
                  onSelect: () => _choose(i),
                  onNavigateLeft: i == 0 ? null : _chips[i - 1].requestFocus,
                  onNavigateRight: i == _seasons.length - 1 ? null : _chips[i + 1].requestFocus,
                  onNavigateDown: () => _chips[i].focusInDirection(TraversalDirection.down),
                  onNavigateUp: () => _chips[i].focusInDirection(TraversalDirection.up),
                ),
            ],
          ),
        ),
      Expanded(child: _buildEpisodes(context)),
    ],
  );

  Widget _buildEpisodes(BuildContext context) {
    if (_failed) {
      return PeopleNote(
        title: t.people.failed,
        action: t.common.retry,
        onAction: () => unawaited(_seasons.isEmpty ? _loadSeasons() : _loadEpisodes()),
      );
    }
    final episodes = _episodes;
    if (episodes == null) return const Center(child: CircularProgressIndicator());
    if (episodes.isEmpty) return PeopleNote(title: t.people.look.nothingFound);
    final hides = SettingsService.instanceOrNull?.read(SettingsService.hideSpoilers) ?? false;
    return GridView.builder(
      controller: _scroll,
      padding: EdgeInsets.fromLTRB(widget.edge, 0, widget.edge, 24),
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 270,
        crossAxisSpacing: 16,
        mainAxisSpacing: 18,
        mainAxisExtent: 152 + MediaQuery.textScalerOf(context).scale(46),
      ),
      itemCount: episodes.length,
      itemBuilder: (context, i) => _buildEpisode(context, episodes[i], hides && episodes[i].shouldHideSpoiler),
    );
  }

  Widget _buildEpisode(BuildContext context, MediaItem episode, bool isSecret) {
    final tk = tokens(context);
    final label = formatSeasonEpisodeLabel(episode.parentIndex, episode.index) ?? '';
    final name = isSecret ? null : episode.title;
    return CardPressable(
      key: ValueKey(episode.id),
      label: [label, ?name].join(', '),
      radius: 12,
      onTap: () => widget.onPick(episode),
      builder: (context, lit) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Container(
              width: double.infinity,
              foregroundDecoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: tk.text.withValues(alpha: lit ? 0.6 : 0.12), width: 1.5),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: LayoutBuilder(
                  builder: (context, constraints) => OptimizedMediaImage(
                    client: widget.client,
                    imagePath: isSecret ? stillFor(widget.series) : episode.thumbPath ?? stillFor(widget.series),
                    width: constraints.maxWidth,
                    height: constraints.maxHeight,
                    imageType: ImageType.thumb,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            maxLines: 1,
            style: TextStyle(color: tk.text, fontSize: 14, height: 1.3, fontWeight: FontWeight.w700),
          ),
          Text(
            name ?? '',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: tk.textMuted, fontSize: 13, height: 1.3),
          ),
        ],
      ),
    );
  }
}
