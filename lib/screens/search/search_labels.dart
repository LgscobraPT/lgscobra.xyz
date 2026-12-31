import '../../i18n/server_names.dart';
import '../../i18n/strings.g.dart';
import '../../media/media_item.dart';
import '../../media/media_item_types.dart';
import '../../search/search_wish.dart';
import '../../utils/formatters.dart';
import '../time_pick/mood_labels.dart';

/// [part] as it stands on its pill; null for one the page says elsewhere.
String? wishLabel(WishPart part) => switch (part) {
  KindWish(kind: WantedKind.movie) => t.libraries.groupings.movies,
  KindWish(kind: WantedKind.show) => t.libraries.groupings.shows,
  KindWish(kind: WantedKind.anime) => t.watchlist.anime,
  GenreWish(:final genre) => _capital(serverNameInAppLanguage(genre)),
  MoodWish(:final mood) => mood.label,
  YearsWish(:final decade?) => t.search.decade(decade: decade < 2000 ? '${decade % 100}' : '$decade'),
  YearsWish(:final from?, :final to?) => from == to ? '$from' : '$from\u2013$to',
  YearsWish(:final from?) => t.search.since(year: from),
  YearsWish(:final to) => t.search.until(year: to ?? ''),
  LengthWish(:final least?) => t.search.atLeast(time: _time(least)),
  LengthWish(:final most) => t.search.atMost(time: _time(most ?? Duration.zero)),
  UnseenWish() => t.search.unseen,
  BestWish() => t.search.best,
  LikeWish() => null,
};

String _time(Duration length) => formatDurationTextual(length.inMilliseconds);

String _capital(String name) => name.isEmpty ? name : name[0].toUpperCase() + name.substring(1);

/// Year, length and first genres of a title on one line.
String titleFacts(MediaItem item, {int genres = 2}) => [
  if (item.year case final year?) '$year',
  if (item.durationMs case final length? when !item.isShow && length > 0) formatDurationTextual(length),
  ...?item.genres?.take(genres).map(serverNameInAppLanguage),
].join('  ·  ');
