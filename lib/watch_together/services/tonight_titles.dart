import 'dart:math' as math;

import '../../i18n/strings.g.dart';
import '../../media/catalog_item_ref.dart';
import '../../media/media_item.dart';
import '../../media/media_item_types.dart';
import '../../providers/discover_provider.dart';

typedef TonightShelf = ({String name, List<MediaItem> items});

/// What the home page already holds, as titles to choose for a room.
List<TonightShelf> tonightShelves(DiscoverProvider? home) {
  if (home == null) return const [];
  bool watchable(MediaItem item) =>
      item.serverId != null && !item.isCatalogItem && (item.isMovie || item.isShow || item.isEpisode);
  return [
    for (final (:name, :items) in [
      for (final hub in home.hubs) (name: hub.displayTitle, items: hub.items),
      (name: t.discover.continueWatching, items: home.onDeck),
    ])
      if (items.where(watchable).toList() case final titles when titles.isNotEmpty) (name: name, items: titles),
  ];
}

/// A film to settle the evening: one nobody here has seen, if there is any,
/// and not [current] again.
MediaItem? surpriseFrom(List<TonightShelf> shelves, {MediaItem? current, math.Random? random}) {
  final films = {
    for (final shelf in shelves)
      for (final item in shelf.items)
        if (item.isMovie && item.globalKey != current?.globalKey) item.globalKey: item,
  }.values.toList();
  if (films.isEmpty) return null;
  final unseen = films.where((film) => !film.isWatched).toList();
  final from = unseen.isEmpty ? films : unseen;
  return from[(random ?? math.Random()).nextInt(from.length)];
}

/// Widest picture there is of [item].
String? tonightArt(MediaItem item) => item.grandparentArtPath ?? item.artPath ?? item.thumbPath;

String? tonightPoster(MediaItem item) => item.grandparentThumbPath ?? item.thumbPath;
