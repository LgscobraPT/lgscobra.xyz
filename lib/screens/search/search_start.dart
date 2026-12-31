import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../i18n/strings.g.dart';
import '../../media/media_item.dart';
import '../../media/media_server_client.dart';
import '../../models/catalog/catalog_item.dart';
import '../../search/recent_searches.dart';
import '../../search/search_catalog.dart';
import '../../search/title_index.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/media_image_helper.dart';
import '../../utils/platform_detector.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/optimized_media_image.dart';
import '../watchlist/request_shelves.dart';
import 'search_labels.dart';
import 'search_pieces.dart';

/// What the search page shows before anything is typed: the last searches,
/// what the world is watching, and things to ask for.
class SearchStart extends StatelessWidget {
  const SearchStart({
    super.key,
    required this.wide,
    required this.index,
    required this.recent,
    required this.popular,
    required this.trending,
    required this.ideas,
    required this.wanted,
    required this.lit,
    required this.clientFor,
    required this.anyClient,
    required this.onRecent,
    required this.onForget,
    required this.onForgetAll,
    required this.onTitle,
    required this.onIdea,
    required this.onLit,
    required this.firstFocus,
    this.onNavigateUp,
    this.onNavigateLeft,
  });

  final bool wide;
  final TitleIndex? index;
  final List<RecentSearch> recent;
  final List<SearchTitle> popular;

  /// Whether [popular] is what the world is reading about.
  final bool trending;
  final List<SearchIdea> ideas;

  /// Popular titles that the server does not have.
  final List<CatalogItem> wanted;

  /// The one of [popular] whose picture lights the page.
  final ValueListenable<int> lit;
  final MediaServerClient? Function(MediaItem item) clientFor;

  /// For the pictures of people, who belong to no title.
  final MediaServerClient? anyClient;
  final ValueChanged<RecentSearch> onRecent;
  final ValueChanged<RecentSearch> onForget;
  final VoidCallback onForgetAll;
  final ValueChanged<MediaItem> onTitle;
  final ValueChanged<SearchIdea> onIdea;

  /// The mouse or the keyboard came to one of [popular], or left it.
  final void Function(int index, bool lit) onLit;
  final FocusNode firstFocus;
  final VoidCallback? onNavigateUp;
  final VoidCallback? onNavigateLeft;

  @override
  Widget build(BuildContext context) {
    final gutter = PlatformDetector.pageGutter(context);
    final sides = EdgeInsets.symmetric(horizontal: gutter);
    final popularFirst = recent.isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (recent.isNotEmpty) ...[
          SizedBox(height: wide ? 14 : 4),
          Padding(
            padding: sides,
            child: SearchHeading(t.search.recent, trailing: SearchTextButton(t.search.clearRecent, onTap: onForgetAll)),
          ),
          const SizedBox(height: 12),
          _buildRecent(context, gutter),
        ],
        if (popular.isNotEmpty) ...[
          SizedBox(height: popularFirst ? (wide ? 14 : 4) : (wide ? 40 : 28)),
          Padding(padding: sides, child: SearchHeading(trending ? t.cinema.popularNow : t.cinema.highlights)),
          SizedBox(height: wide ? 12 : 10),
          Padding(
            padding: sides,
            child: wide ? _buildNames(context, first: popularFirst) : _buildRows(context, first: popularFirst),
          ),
        ],
        if (ideas.isNotEmpty) ...[
          SizedBox(height: wide ? 52 : 32),
          SearchIdeasSection(ideas: ideas, clientFor: clientFor, onIdea: onIdea, onNavigateLeft: onNavigateLeft),
        ],
        if (wanted.isNotEmpty)
          Padding(
            padding: EdgeInsets.only(top: wide ? 20 : 4),
            child: TitleShelf(
              title: t.search.wanted,
              items: wanted,
              onServer: (_) => false,
              onNavigateLeft: onNavigateLeft,
            ),
          ),
        const SizedBox(height: 40),
      ],
    );
  }

  Widget _buildRecent(BuildContext context, double gutter) => SizedBox(
    height: 56,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.symmetric(horizontal: gutter),
      itemCount: recent.length,
      separatorBuilder: (_, _) => const SizedBox(width: 10),
      itemBuilder: (context, place) {
        final search = recent[place];
        final title = search.titleId == null ? null : index?[search.titleId!]?.item;
        return _RecentPill(
          key: ValueKey(search.key),
          search: search,
          title: title,
          client: title == null ? anyClient : clientFor(title),
          focusNode: place == 0 ? firstFocus : null,
          onTap: () => onRecent(search),
          onForget: () => onForget(search),
          onNavigateUp: onNavigateUp,
          onNavigateLeft: place == 0 ? onNavigateLeft : null,
        );
      },
    ),
  );

  /// Names alone; their pictures take turns behind the page.
  Widget _buildNames(BuildContext context, {required bool first}) {
    final tk = tokens(context);
    return ValueListenableBuilder<int>(
      valueListenable: lit,
      builder: (context, current, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (place, title) in popular.indexed)
            SearchTouch(
              label: title.item.title ?? '',
              room: const EdgeInsets.symmetric(horizontal: 14),
              focusNode: first && place == 0 ? firstFocus : null,
              onTap: () => onTitle(title.item),
              onLit: (lit) => onLit(place, lit),
              onNavigateLeft: onNavigateLeft,
              onNavigateUp: first && place == 0 ? onNavigateUp : null,
              builder: (context, _) {
                final on = place == current;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Flexible(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 560),
                          child: AnimatedDefaultTextStyle(
                            duration: tk.slow,
                            curve: Curves.easeOut,
                            style: DefaultTextStyle.of(context).style.copyWith(
                              color: tk.text.withValues(alpha: on ? 1 : 0.38),
                              fontSize: 31,
                              height: 1.22,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.9,
                            ),
                            child: Text(title.item.title ?? '', maxLines: 1, overflow: TextOverflow.ellipsis),
                          ),
                        ),
                      ),
                      const SizedBox(width: 18),
                      AnimatedOpacity(
                        opacity: on ? 1 : 0,
                        duration: tk.slow,
                        child: Text(
                          titleFacts(title.item, genres: 1),
                          maxLines: 1,
                          style: TextStyle(
                            color: tk.text.withValues(alpha: 0.82),
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _buildRows(BuildContext context, {required bool first}) {
    final tk = tokens(context);
    return Column(
      children: [
        for (final (place, title) in popular.take(5).indexed)
          SearchTouch(
            label: title.item.title ?? '',
            room: const EdgeInsets.symmetric(horizontal: 6),
            focusNode: first && place == 0 ? firstFocus : null,
            onTap: () => onTitle(title.item),
            onNavigateLeft: onNavigateLeft,
            onNavigateUp: first && place == 0 ? onNavigateUp : null,
            builder: (context, lit) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(tk.radiusSm),
                    child: SizedBox(
                      width: 132,
                      height: 74,
                      child: OptimizedMediaImage(
                        client: clientFor(title.item),
                        imagePath: title.item.heroArtCandidates(containerAspectRatio: 16 / 9).firstOrNull,
                        width: 132,
                        height: 74,
                        imageType: ImageType.art,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title.item.title ?? '',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: tk.text, fontSize: 16, height: 1.2, fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          titleFacts(title.item, genres: 1),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: tk.textMuted, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Sentences to search with, each beside a title it finds.
class SearchIdeasSection extends StatelessWidget {
  const SearchIdeasSection({
    super.key,
    required this.ideas,
    required this.clientFor,
    required this.onIdea,
    this.firstFocus,
    this.onNavigateUp,
    this.onNavigateLeft,
  });

  final List<SearchIdea> ideas;
  final MediaServerClient? Function(MediaItem item) clientFor;
  final ValueChanged<SearchIdea> onIdea;
  final FocusNode? firstFocus;
  final VoidCallback? onNavigateUp;
  final VoidCallback? onNavigateLeft;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(horizontal: PlatformDetector.pageGutter(context)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [SearchHeading(t.search.ideasTitle), const SizedBox(height: 16), _buildTiles(context)],
    ),
  );

  Widget _buildTiles(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = constraints.maxWidth >= 1500
          ? 4
          : constraints.maxWidth >= 900
          ? 3
          : constraints.maxWidth >= 560
          ? 2
          : 1;
      const gap = 12.0;
      // Nothing frames them, so they need more room between them.
      const between = 32.0;
      final width = ((constraints.maxWidth - between * (columns - 1)) / columns).floorToDouble();
      // Whole rows, and on a phone not too many of them.
      final shown = columns == 1
          ? 6
          : ideas.length < columns
          ? ideas.length
          : ideas.length - ideas.length % columns;
      return Wrap(
        spacing: between,
        runSpacing: gap,
        children: [
          for (final (place, idea) in ideas.take(shown).indexed)
            _IdeaTile(
              idea: idea,
              width: width,
              height: columns == 1 ? 84 : 112,
              client: clientFor(idea.picture.item),
              onTap: () => onIdea(idea),
              focusNode: place == 0 ? firstFocus : null,
              onNavigateUp: place < columns ? onNavigateUp : null,
              onNavigateLeft: place % columns == 0 ? onNavigateLeft : null,
            ),
        ],
      );
    },
  );
}

class _IdeaTile extends StatelessWidget {
  const _IdeaTile({
    required this.idea,
    required this.width,
    required this.height,
    required this.client,
    required this.onTap,
    this.focusNode,
    this.onNavigateUp,
    this.onNavigateLeft,
  });

  final SearchIdea idea;
  final double width;
  final double height;
  final MediaServerClient? client;
  final VoidCallback onTap;
  final FocusNode? focusNode;
  final VoidCallback? onNavigateUp;
  final VoidCallback? onNavigateLeft;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final picture = width * 0.68;
    return SearchTouch(
      label: idea.text,
      onTap: onTap,
      radius: tk.radiusMd,
      room: const EdgeInsets.only(left: 14),
      focusNode: focusNode,
      onNavigateUp: onNavigateUp,
      onNavigateLeft: onNavigateLeft,
      builder: (context, lit) => ClipRRect(
        borderRadius: BorderRadius.circular(tk.radiusMd),
        child: SizedBox(
          width: width,
          height: height,
          child: Stack(
            children: [
              Positioned(
                right: 0,
                top: 0,
                bottom: 0,
                width: picture,
                child: AnimatedScale(
                  scale: lit ? 1.06 : 1,
                  duration: tk.slow,
                  curve: Curves.easeOut,
                  child: MeltingPicture(
                    item: idea.picture.item,
                    client: client,
                    width: picture,
                    height: height,
                    light: lit ? 1 : 0.72,
                    clear: 0.75,
                  ),
                ),
              ),
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                width: width * 0.54,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    idea.text,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: tk.text.withValues(alpha: lit ? 1 : 0.86),
                      fontSize: height < 100 ? 17 : 20,
                      height: 1.2,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RecentPill extends StatelessWidget {
  const _RecentPill({
    super.key,
    required this.search,
    required this.title,
    required this.client,
    required this.onTap,
    required this.onForget,
    this.focusNode,
    this.onNavigateUp,
    this.onNavigateLeft,
  });

  final RecentSearch search;
  final MediaItem? title;
  final MediaServerClient? client;
  final VoidCallback onTap;
  final VoidCallback onForget;
  final FocusNode? focusNode;
  final VoidCallback? onNavigateUp;
  final VoidCallback? onNavigateLeft;

  static const _height = 56.0;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final title = this.title;
    final Widget mark;
    if (title != null) {
      mark = ClipRRect(
        borderRadius: const BorderRadius.horizontal(left: Radius.circular(10)),
        child: SizedBox(
          width: 38,
          height: _height,
          child: OptimizedMediaImage.poster(client: client, imagePath: title.posterThumb(), width: 38, height: _height),
        ),
      );
    } else if (search.personId != null) {
      mark = Padding(
        padding: const EdgeInsets.only(left: 9),
        child: ClipOval(
          child: SizedBox.square(
            dimension: 38,
            child: OptimizedMediaImage(
              client: client,
              imagePath: search.picture,
              width: 38,
              height: 38,
              imageType: ImageType.avatar,
              fallbackIcon: Symbols.person_rounded,
            ),
          ),
        ),
      );
    } else {
      mark = Padding(
        padding: const EdgeInsets.only(left: 15),
        child: AppIcon(Symbols.history_rounded, size: 21, color: tk.textMuted),
      );
    }
    return SearchTouch(
      label: search.text,
      focusNode: focusNode,
      onTap: onTap,
      onHold: onForget,
      radius: 10,
      onNavigateUp: onNavigateUp,
      onNavigateLeft: onNavigateLeft,
      builder: (context, lit) => AnimatedContainer(
        duration: tk.fast,
        height: _height,
        decoration: BoxDecoration(
          color: tk.text.withValues(alpha: lit ? 0.14 : 0.07),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            mark,
            const SizedBox(width: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 220),
              child: Text(
                search.text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: tk.text, fontSize: 14.5, height: 1.2, fontWeight: FontWeight.w600),
              ),
            ),
            ExcludeFocus(
              child: IconButton(
                onPressed: onForget,
                tooltip: t.search.removeRecent(name: search.text),
                iconSize: 18,
                visualDensity: VisualDensity.compact,
                icon: AppIcon(Symbols.close_rounded, color: tk.textMuted.withValues(alpha: lit ? 1 : 0.6)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
