import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../focus/focusable_button.dart';
import '../../i18n/strings.g.dart';
import '../../media/media_item.dart';
import '../../media/media_kind.dart';
import '../../media/media_person.dart';
import '../../media/media_server_client.dart';
import '../../models/catalog/catalog_item.dart';
import '../../providers/watch_state_store.dart';
import '../../search/search_answer.dart';
import '../../search/search_wish.dart';
import '../../services/settings_service.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/media_image_helper.dart';
import '../../utils/platform_detector.dart';
import '../../utils/tone_mapped_logo_image.dart';
import '../../watchlist/watchlist_entry.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/fitting_title_text.dart';
import '../../widgets/focusable_media_card.dart';
import '../../widgets/home_stage.dart';
import '../../widgets/media_card_sliver_layout.dart';
import '../../widgets/optimized_media_image.dart';
import '../../widgets/person_search_row.dart';
import '../../widgets/settings_builder.dart';
import '../watchlist/request_shelves.dart';
import '../watchlist/wanted_title.dart';
import 'search_labels.dart';
import 'search_pieces.dart';

/// What the parts of a results page do when they are used.
class SearchActions {
  const SearchActions({
    required this.clientFor,
    required this.clientOf,
    required this.onOpen,
    required this.onPlay,
    required this.onPerson,
    required this.onTakeOut,
    required this.onViewAll,
    required this.onRefresh,
    required this.onListRefresh,
    required this.toSidebar,
    required this.up,
  });

  final MediaServerClient? Function(MediaItem item) clientFor;
  final MediaServerClient? Function(MediaPerson person) clientOf;
  final ValueChanged<MediaItem> onOpen;
  final ValueChanged<MediaItem> onPlay;
  final ValueChanged<MediaPerson> onPerson;
  final ValueChanged<WishPart> onTakeOut;

  /// Shows only one kind; null for people.
  final ValueChanged<MediaKind?> onViewAll;
  final ValueChanged<MediaItem> onRefresh;
  final VoidCallback onListRefresh;
  final VoidCallback toSidebar;

  /// Out of the first thing on the page.
  final VoidCallback up;
}

/// The answer to a search, best guess first.
class SearchAnswerSliver extends StatelessWidget {
  const SearchAnswerSliver({
    super.key,
    required this.answer,
    required this.story,
    required this.elsewhere,
    required this.wide,
    required this.actions,
    required this.firstFocus,
    required this.showServerName,
  });

  final SearchAnswer answer;

  /// What the best guess is about.
  final String? story;

  /// Titles by that name that the server does not have.
  final List<CatalogItem> elsewhere;
  final bool wide;
  final SearchActions actions;
  final FocusNode firstFocus;
  final bool showServerName;

  static const _fewEpisodes = 4;

  @override
  Widget build(BuildContext context) {
    final gutter = PlatformDetector.pageGutter(context);
    final sides = EdgeInsets.symmetric(horizontal: gutter);
    // The first thing that can be chosen takes the focus of the page.
    var free = true;
    FocusNode? first() {
      if (!free) return null;
      free = false;
      return firstFocus;
    }

    Widget heading(String text, {VoidCallback? onViewAll}) => SliverPadding(
      padding: EdgeInsets.fromLTRB(gutter, free ? 4 : (wide ? 40 : 30), gutter, 12),
      sliver: SliverToBoxAdapter(
        child: SearchHeading(
          text,
          trailing: onViewAll == null ? null : SearchTextButton(t.common.viewAll, onTap: onViewAll),
        ),
      ),
    );

    final slivers = <Widget>[];
    if (answer.best case final best?) {
      slivers.add(
        SliverToBoxAdapter(
          child: BestMatch(item: best, story: story, wide: wide, actions: actions, focusNode: first()),
        ),
      );
    }
    if (answer.wish case final wish?) {
      slivers
        ..add(
          SliverPadding(
            padding: sides.copyWith(top: free ? 0 : 36),
            sliver: SliverToBoxAdapter(
              child: _WishPills(wish: wish, actions: actions),
            ),
          ),
        )
        ..addAll([
          if (answer.alikeTo case final alike?) heading(t.search.alike(title: alike.title ?? '')),
          if (answer.wishedPerson case final person?) heading(t.search.withPerson(name: person.name)),
          _posters(answer.wished, sides, first()),
        ]);
    }
    if (answer.person case final person?) {
      slivers
        ..add(
          SliverPadding(
            padding: sides,
            sliver: SliverToBoxAdapter(
              child: PersonHeader(person: person, wide: wide, actions: actions, focusNode: first()),
            ),
          ),
        )
        ..add(const SliverToBoxAdapter(child: SizedBox(height: 22)))
        ..add(_posters(answer.personTitles, sides, null));
    }
    if (answer.titles.isNotEmpty) {
      if (answer.nearly) {
        slivers.add(heading(t.search.closest));
      } else if (slivers.isNotEmpty) {
        slivers.add(heading(t.search.moreTitles));
      }
      slivers.add(_posters(answer.titles, sides, first()));
    }
    if (answer.people.isNotEmpty) {
      slivers
        ..add(heading(t.search.people, onViewAll: answer.people.length > 6 ? () => actions.onViewAll(null) : null))
        ..add(
          SliverToBoxAdapter(
            child: _PeopleRow(people: answer.people, wide: wide, actions: actions, focusNode: first()),
          ),
        );
    }
    if (answer.episodes.isNotEmpty) {
      final episodes = answer.episodes;
      slivers
        ..add(
          heading(
            t.libraries.groupings.episodes,
            onViewAll: episodes.length > _fewEpisodes ? () => actions.onViewAll(MediaKind.episode) : null,
          ),
        )
        ..add(
          SearchRows(
            items: episodes.take(_fewEpisodes).toList(),
            actions: actions,
            firstFocus: first(),
            showServerName: showServerName,
          ),
        );
    }
    if (answer.others.isNotEmpty) {
      if (slivers.isNotEmpty) slivers.add(SliverToBoxAdapter(child: SizedBox(height: wide ? 24 : 16)));
      slivers.add(
        SearchRows(items: answer.others, actions: actions, firstFocus: first(), showServerName: showServerName),
      );
    }
    if (elsewhere.isNotEmpty) {
      if (slivers.isEmpty) {
        slivers
          ..add(heading(t.watchlist.notOnServer))
          ..add(
            WantedTitleGrid(
              entries: [for (final item in elsewhere) WatchlistEntry.fromCatalogItem(item)],
              firstFocusNode: first(),
              onNavigateLeft: actions.toSidebar,
              onNavigateUp: actions.up,
            ),
          );
      } else {
        slivers.add(
          SliverToBoxAdapter(
            child: TitleShelf(
              title: t.watchlist.notOnServer,
              items: elsewhere,
              onServer: (_) => false,
              onNavigateLeft: actions.toSidebar,
            ),
          ),
        );
      }
    }
    slivers.add(const SliverToBoxAdapter(child: SizedBox(height: 40)));
    return SliverMainAxisGroup(slivers: slivers);
  }

  Widget _posters(List<MediaItem> items, EdgeInsets padding, FocusNode? firstFocus) =>
      SearchPosters(items: items, actions: actions, padding: padding, firstFocus: firstFocus);
}

/// Titles as posters.
class SearchPosters extends StatelessWidget {
  const SearchPosters({
    super.key,
    required this.items,
    required this.actions,
    required this.padding,
    required this.firstFocus,
  });

  final List<MediaItem> items;
  final SearchActions actions;
  final EdgeInsets padding;

  /// Set when nothing stands above them.
  final FocusNode? firstFocus;

  @override
  Widget build(BuildContext context) => SettingValueBuilder<int>(
    pref: SettingsService.libraryDensity,
    builder: (context, density, _) => MediaCardSliverLayout(
      viewMode: ViewMode.grid,
      itemCount: items.length,
      density: density,
      padding: padding,
      itemBuilder: (context, position) {
        final item = items[position.index];
        return FocusableMediaCard(
          key: Key(item.globalKey),
          item: item,
          viewModeOverride: ViewMode.grid,
          onTap: () => actions.onOpen(item),
          onRefresh: actions.onRefresh,
          onListRefresh: actions.onListRefresh,
          focusNode: position.index == 0 ? firstFocus : null,
          onNavigateLeft: position.isFirstColumn ? actions.toSidebar : null,
          onNavigateUp: firstFocus != null && position.isFirstRow ? actions.up : null,
        );
      },
    ),
  );
}

/// Episodes, collections and music, one under the other.
class SearchRows extends StatelessWidget {
  const SearchRows({
    super.key,
    required this.items,
    required this.actions,
    required this.firstFocus,
    required this.showServerName,
  });

  final List<MediaItem> items;
  final SearchActions actions;
  final FocusNode? firstFocus;
  final bool showServerName;

  @override
  Widget build(BuildContext context) => SliverPadding(
    padding: EdgeInsets.symmetric(horizontal: PlatformDetector.pageGutter(context)),
    sliver: SliverList.builder(
      addAutomaticKeepAlives: false,
      addSemanticIndexes: false,
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        final first = index == 0 && firstFocus != null;
        return FocusableMediaCard(
          key: Key(item.globalKey),
          item: item,
          viewModeOverride: ViewMode.list,
          disableScale: true,
          focusNode: first ? firstFocus : null,
          onTap: () => actions.onOpen(item),
          onRefresh: actions.onRefresh,
          onListRefresh: actions.onListRefresh,
          onNavigateLeft: actions.toSidebar,
          onNavigateUp: first ? actions.up : null,
          showServerName: showServerName,
        );
      },
    ),
  );
}

/// People, one under the other.
class SearchPeople extends StatelessWidget {
  const SearchPeople({
    super.key,
    required this.people,
    required this.actions,
    required this.firstFocus,
    required this.showServerName,
  });

  final List<MediaPerson> people;
  final SearchActions actions;
  final FocusNode firstFocus;
  final bool showServerName;

  @override
  Widget build(BuildContext context) => SliverPadding(
    padding: EdgeInsets.symmetric(horizontal: PlatformDetector.pageGutter(context)),
    sliver: SliverList.builder(
      addAutomaticKeepAlives: false,
      addSemanticIndexes: false,
      itemCount: people.length,
      itemBuilder: (context, index) => PersonSearchRow(
        key: Key(people[index].globalKey),
        person: people[index],
        focusNode: index == 0 ? firstFocus : null,
        showServerName: showServerName,
        onNavigateLeft: actions.toSidebar,
        onNavigateUp: index == 0 ? actions.up : null,
      ),
    ),
  );
}

/// The title that is most likely meant, ready to be played.
class BestMatch extends StatelessWidget {
  const BestMatch({
    super.key,
    required this.item,
    required this.story,
    required this.wide,
    required this.actions,
    this.focusNode,
  });

  final MediaItem item;
  final String? story;
  final bool wide;
  final SearchActions actions;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final gutter = PlatformDetector.pageGutter(context);
    final still = MediaQuery.disableAnimationsOf(context);
    final body = AnimatedSwitcher(
      duration: still ? Duration.zero : const Duration(milliseconds: 460),
      reverseDuration: still ? Duration.zero : const Duration(milliseconds: 140),
      switchInCurve: Easing.emphasizedDecelerate,
      switchOutCurve: Curves.easeIn,
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.topLeft,
        children: [
          // What leaves takes no room any more.
          for (final child in previous) Positioned(left: 0, right: 0, top: 0, child: child),
          ?current,
        ],
      ),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween(begin: const Offset(0, 0.06), end: Offset.zero).animate(animation),
          child: child,
        ),
      ),
      child: KeyedSubtree(
        key: ValueKey(item.globalKey),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: gutter),
          child: _buildWords(context, tk),
        ),
      ),
    );
    if (wide) return Padding(padding: const EdgeInsets.only(top: 28), child: body);
    final width = MediaQuery.sizeOf(context).width;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildPicture(context, width),
        Transform.translate(offset: const Offset(0, -18), child: body),
      ],
    );
  }

  /// On a phone the picture stands over the words and melts towards them.
  Widget _buildPicture(BuildContext context, double width) {
    final height = width * 9 / 16;
    return GestureDetector(
      onTap: () => actions.onOpen(item),
      child: ExcludeSemantics(
        child: ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) => const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.transparent, Colors.black, Colors.black, Colors.transparent],
            stops: [0, 0.3, 0.6, 1],
          ).createShader(bounds),
          child: SizedBox(
            width: width,
            height: height,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 500),
              child: OptimizedMediaImage(
                key: ValueKey(item.globalKey),
                client: actions.clientFor(item),
                imagePath: item.heroArtCandidates(containerAspectRatio: 16 / 9).firstOrNull,
                width: width,
                height: height,
                alignment: kBackdropFocus,
                imageType: ImageType.art,
                placeholder: (_, _) => const SizedBox.expand(),
                errorWidget: (_, _, _) => const SizedBox.expand(),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildWords(BuildContext context, MonoTokens tk) {
    final fresh = context.withFreshWatchState(item);
    final height = wide ? 52.0 : 48.0;
    final story = this.story;
    final name = TextStyle(
      color: tk.text,
      fontSize: wide ? 54 : 34,
      height: 1.04,
      fontWeight: FontWeight.w800,
      letterSpacing: wide ? -1.7 : -1,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (item.clearLogoPath case final logo?)
          LayoutBuilder(
            builder: (context, constraints) => ClearLogoImage(
              client: actions.clientFor(item),
              logoPath: logo,
              width: wide ? 400 : 240,
              height: wide ? 124 : 76,
              fallbackWidth: wide ? 600 : constraints.maxWidth,
              alignment: Alignment.bottomLeft,
              logoToneTarget: logoToneTargetFor(surface: tk.bg, foreground: tk.text),
              fallbackBuilder: (context) =>
                  FittingTitleText(item.displayTitle, style: name, alignment: Alignment.bottomLeft),
            ),
          )
        else
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Text(item.displayTitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: name),
          ),
        SizedBox(height: wide ? 16 : 10),
        MediaFacts(item: item, fontSize: wide ? 14.5 : 13.5),
        AnimatedSize(
          duration: tk.slow,
          curve: Easing.emphasizedDecelerate,
          alignment: Alignment.topLeft,
          child: story == null || story.isEmpty
              ? const SizedBox(width: 560)
              : ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      story,
                      maxLines: wide ? 3 : 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: tk.text.withValues(alpha: 0.78),
                        fontSize: wide ? 15.5 : 14.5,
                        height: 1.5,
                      ),
                    ),
                  ),
                ),
        ),
        SizedBox(height: wide ? 24 : 16),
        Wrap(
          spacing: 12,
          runSpacing: 10,
          children: [
            FocusableButton(
              focusNode: focusNode,
              onPressed: () => actions.onPlay(fresh),
              onNavigateUp: actions.up,
              onNavigateLeft: actions.toSidebar,
              child: AuroraButton(
                height: height,
                onPressed: () => actions.onPlay(fresh),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const AppIcon(Symbols.play_arrow_rounded, fill: 1, size: 28),
                    const SizedBox(width: 8),
                    Flexible(child: Text(playLabelOf(fresh), maxLines: 1, overflow: TextOverflow.ellipsis)),
                  ],
                ),
              ),
            ),
            FocusableButton(
              onPressed: () => actions.onOpen(item),
              onNavigateUp: actions.up,
              child: GlassButton(
                size: height,
                onPressed: () => actions.onOpen(item),
                child: Text(t.cinema.moreInfo, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// The person a search is about; what they are in follows.
class PersonHeader extends StatelessWidget {
  const PersonHeader({super.key, required this.person, required this.wide, required this.actions, this.focusNode});

  final MediaPerson person;
  final bool wide;
  final SearchActions actions;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final size = wide ? 116.0 : 76.0;
    final credit = switch (person.credit) {
      PersonCredit.actor => t.explore.creditRole.actor,
      PersonCredit.director => t.explore.creditRole.director,
      null => null,
    };
    return Padding(
      padding: EdgeInsets.only(top: wide ? 14 : 2),
      child: Align(
        alignment: Alignment.centerLeft,
        child: SearchTouch(
          label: [person.name, ?credit].join(', '),
          focusNode: focusNode,
          onTap: () => actions.onPerson(person),
          onNavigateUp: actions.up,
          onNavigateLeft: actions.toSidebar,
          radius: size / 2,
          builder: (context, lit) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              PersonPicture(person: person, size: size, client: actions.clientOf(person), lit: lit),
              SizedBox(width: wide ? 26 : 16),
              Flexible(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      person.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: tk.text,
                        fontSize: wide ? 44 : 26,
                        height: 1.08,
                        fontWeight: FontWeight.w800,
                        letterSpacing: wide ? -1.4 : -0.6,
                      ),
                    ),
                    if (credit != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        credit,
                        style: TextStyle(color: tk.textMuted, fontSize: wide ? 15 : 14),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 20),
            ],
          ),
        ),
      ),
    );
  }
}

/// The face of a person, in a circle.
class PersonPicture extends StatelessWidget {
  const PersonPicture({super.key, required this.person, required this.size, required this.client, this.lit = false});

  final MediaPerson person;
  final double size;
  final MediaServerClient? client;
  final bool lit;

  @override
  Widget build(BuildContext context) => ClipOval(
    child: SizedBox.square(
      dimension: size,
      child: AnimatedScale(
        scale: lit ? 1.07 : 1,
        duration: tokens(context).slow,
        curve: Curves.easeOut,
        child: OptimizedMediaImage(
          client: client,
          imagePath: person.thumbPath,
          width: size,
          height: size,
          imageType: ImageType.avatar,
          fallbackIcon: Symbols.person_rounded,
        ),
      ),
    ),
  );
}

class _PeopleRow extends StatelessWidget {
  const _PeopleRow({required this.people, required this.wide, required this.actions, this.focusNode});

  final List<MediaPerson> people;
  final bool wide;
  final SearchActions actions;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final size = wide ? 104.0 : 84.0;
    return SizedBox(
      height: size + 12 + MediaQuery.textScalerOf(context).scale(38),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: PlatformDetector.pageGutter(context)),
        itemCount: people.length,
        separatorBuilder: (_, _) => SizedBox(width: wide ? 20 : 14),
        itemBuilder: (context, place) {
          final person = people[place];
          return SearchTouch(
            key: ValueKey(person.globalKey),
            label: person.name,
            focusNode: place == 0 ? focusNode : null,
            onTap: () => actions.onPerson(person),
            onNavigateLeft: place == 0 ? actions.toSidebar : null,
            onNavigateUp: focusNode != null ? actions.up : null,
            builder: (context, lit) => SizedBox(
              width: size,
              child: Column(
                children: [
                  PersonPicture(person: person, size: size, client: actions.clientOf(person), lit: lit),
                  const SizedBox(height: 10),
                  Text(
                    person.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: tk.text.withValues(alpha: lit ? 1 : 0.82),
                      fontSize: 13.5,
                      height: 1.25,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// What was understood of a wish; each part can be taken out again.
class _WishPills extends StatelessWidget {
  const _WishPills({required this.wish, required this.actions});

  final SearchWish wish;
  final SearchActions actions;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final labels = [
      for (final (:part, start: _, end: _) in wish.parts)
        if (wishLabel(part) case final label?) (part: part, label: label),
    ];
    return Padding(
      padding: EdgeInsets.only(bottom: labels.isEmpty ? 0 : 18),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (place, (:part, :label)) in labels.indexed)
            SearchTouch(
              key: ValueKey(label),
              label: t.search.takeOut(part: label),
              onTap: () => actions.onTakeOut(part),
              onNavigateUp: actions.up,
              onNavigateLeft: place == 0 ? actions.toSidebar : null,
              radius: 18,
              builder: (context, lit) => AnimatedContainer(
                duration: tk.fast,
                height: 36,
                padding: const EdgeInsets.fromLTRB(16, 0, 10, 0),
                decoration: BoxDecoration(
                  color: tk.text.withValues(alpha: lit ? 0.18 : 0.10),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      style: TextStyle(color: tk.text, fontSize: 14, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(width: 6),
                    AppIcon(Symbols.close_rounded, size: 17, color: tk.text.withValues(alpha: lit ? 0.9 : 0.5)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
