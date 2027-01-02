import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../calendar/airing.dart';
import '../../media/media_item.dart';
import '../../media/media_server_client.dart';
import '../../mixins/disposable_change_notifier_mixin.dart';
import '../../models/catalog/catalog_item.dart';
import '../../utils/app_logger.dart';

/// A picture as wide as a screen, and the server it is asked from.
class AnimeScene {
  const AnimeScene(this._path, {this.client});

  final String? Function(int width) _path;
  final MediaServerClient? client;

  /// The one that is sharp at [width] pixels.
  String? at(int width) => _path(width);
}

/// Wide pictures for the anime of the calendar. AniList has no more than a
/// cover and a narrow strip, so they come from the server, or else from where
/// titles are requested.
class AnimeScenes extends ChangeNotifier with DisposableChangeNotifierMixin {
  AnimeScenes({required this.idOnServer, required this.itemsOnServer, required this.clientFor, required this.lookUp});

  final String? Function(CalendarAnime anime) idOnServer;
  final Future<List<MediaItem>> Function(List<String> ids) itemsOnServer;
  final MediaServerClient? Function(MediaItem item) clientFor;
  final Future<CatalogItem?> Function(CalendarAnime anime) lookUp;

  final Map<int, AnimeScene> _scenes = {};
  final Set<int> _asked = {};

  AnimeScene? of(CalendarAnime anime) => _scenes[anime.id];

  /// One that could not be fetched is no better than none.
  void lost(CalendarAnime anime) {
    if (_scenes.remove(anime.id) != null) safeNotifyListeners();
  }

  /// Looks for the pictures of [anime] that were not asked for yet.
  Future<void> want(Iterable<CalendarAnime> anime) async {
    final missing = [
      for (final one in anime)
        if (_asked.add(one.id)) one,
    ];
    if (missing.isEmpty) return;
    final here = <String, List<CalendarAnime>>{};
    for (final one in missing) {
      if (idOnServer(one) case final id?) (here[id] ??= []).add(one);
    }
    if (here.isNotEmpty) {
      try {
        for (final item in await itemsOnServer(here.keys.toList())) {
          final path = item.heroArtCandidates(containerAspectRatio: 16 / 9).firstOrNull;
          if (path == null) continue;
          final scene = AnimeScene((_) => path, client: clientFor(item));
          for (final one in here[item.id] ?? const <CalendarAnime>[]) {
            _scenes[one.id] = scene;
          }
        }
        safeNotifyListeners();
      } catch (error) {
        appLogger.d('Calendar: no pictures from the server', error: error);
      }
    }
    await Future.wait([
      for (final one in missing)
        if (!_scenes.containsKey(one.id)) _ask(one),
    ]);
  }

  Future<void> _ask(CalendarAnime anime) async {
    final found = await lookUp(anime);
    if (found == null || found.backdropFor(1) == null) return;
    _scenes[anime.id] = AnimeScene(found.backdropFor);
    safeNotifyListeners();
  }
}
