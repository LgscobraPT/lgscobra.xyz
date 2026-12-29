import '../media/media_item.dart';
import '../media/media_item_types.dart';
import '../media/media_kind.dart';
import '../media/media_server_client.dart';
import '../media/primary_trailer.dart';
import '../models/catalog/catalog_item.dart';
import '../services/catalog/seerr_catalog_source.dart';
import '../services/connectivity_probe.dart';
import '../services/jellyfin_client.dart';
import '../utils/app_logger.dart';
import '../utils/connectivity_link_type.dart';
import '../utils/media_server_http_client.dart';
import '../utils/trailer_urls.dart';
import '../watchlist/list_sites.dart';
import 'title_clip.dart';
import 'trailer_source.dart';
import 'trailer_stage.dart';

/// The YouTube videos among [urls], each once.
List<TrailerSource> youTubeTrailers(Iterable<String?> urls) => {
  for (final url in urls)
    if (youTubeVideoId(url) case final id?) YouTubeTrailer(id),
}.toList();

/// The trailers a library title comes with: the server's own file first, then
/// the links its metadata carries.
List<TrailerSource> libraryTrailers(MediaItem item, List<MediaItem> extras, MediaServerClient? client) {
  final file = primaryTrailer(item, extras);
  final links = item.raw?['RemoteTrailers'];
  return [
    if (file != null && client is JellyfinClient) FileTrailer(client.buildDirectStreamUrl(file.id)),
    if (links is List)
      ...youTubeTrailers([
        for (final link in links)
          if (link case {'Url': final String url}) url,
      ]),
  ];
}

/// A piece of [item] itself for the trailer player, on devices where the app's
/// own player can't show it in a page: as it is, and made small for browsers
/// that can't read it. Whole films are large, so not over a mobile connection.
Future<List<TrailerSource>> pieceAsTrailer(MediaItem item, MediaServerClient? client) async {
  if (TitleClip.isSupported || client is! JellyfinClient) return const [];
  if ((await ConnectivityProbe.check()).isCellularOnly) return const [];
  return [
    for (final piece in await client.resolvePreviewStreams(item, smallContainer: 'mp4'))
      if (piece.kind != PreviewKind.trailer)
        FileTrailer(piece.url, start: piece.start, length: TrailerController.clipLength),
  ];
}

/// Asks elsewhere for trailers of a title that has none that play: the request
/// service, which knows what TMDB has, and AniList for anime. All of them,
/// because many a video may not be played outside YouTube.
Future<List<TrailerSource>> searchTrailers({
  required MediaKind kind,
  required CatalogItemIds ids,
  required SeerrCatalogSource? seerr,
  required bool anime,
  required List<String> titles,
  int? year,
}) async {
  final (known, own) = await (
    switch ((seerr, ids.tmdb)) {
      (final seerr?, final tmdbId?) => seerr.fetchTrailerUrls(kind, tmdbId),
      _ => Future.value(const <String>[]),
    },
    anime ? _findOnAniList(ids, titles, year) : Future<TrailerSource?>.value(),
  ).wait;
  return {...youTubeTrailers(known), ?own}.toList();
}

Future<TrailerSource?> _findOnAniList(CatalogItemIds ids, List<String> titles, int? year) async {
  for (final title in titles) {
    try {
      final answer = await askAniList(httpClient.inner, _aniListTrailer, {'id': ids.anilist, 'title': title});
      if (readAniListTrailer(answer, year: year) case final trailer?) return trailer;
    } on ListSiteException {
      appLogger.d('AniList has no trailer to offer');
    }
  }
  return null;
}

const _aniListTrailer = r'''
query ($id: Int, $title: String) {
  Page(perPage: 5) {
    media(id: $id, search: $title, type: ANIME) { startDate { year } trailer { id site } }
  }
}''';

/// The trailer of the best match in AniList's [answer] that is from [year], or
/// the year next to it: premieres count differently from place to place.
TrailerSource? readAniListTrailer(Object? answer, {int? year}) {
  if (answer case {'data': {'Page': {'media': final List<dynamic> matches}}}) {
    for (final match in matches) {
      if (match case {'startDate': {'year': final int from}} when year != null && (from - year).abs() > 1) continue;
      if (match case {'trailer': {'site': 'youtube', 'id': final String id}}) {
        return youTubeTrailers([youTubeTrailerUrl(id)]).firstOrNull;
      }
    }
  }
  return null;
}

bool isAnimeTitle(MediaItem item) =>
    (item.genres?.contains('Anime') ?? false) || (item.libraryTitle?.toLowerCase().contains('anime') ?? false);

/// Whether a page of [item] is one that trailers belong on.
bool hasTrailerStage(MediaItem item) => item.isMovie || item.isShow;
