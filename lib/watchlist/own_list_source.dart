import 'package:flutter/foundation.dart';

import '../media/media_kind.dart';
import '../models/catalog/catalog_item.dart';
import '../services/catalog/catalog_source.dart';
import '../utils/external_ids.dart';
import 'watchlist.dart';
import 'watchlist_entry.dart';

/// The app's own [Watchlist] where the pages expect a catalog provider's: the
/// bookmark on a title's page and the entry in its menu.
class OwnListSource implements CatalogSource {
  OwnListSource(this.list);

  final Watchlist list;

  @override
  CatalogSourceId get id => CatalogSourceId.own;

  @override
  String get displayName => 'lgscobra.xyz';

  @override
  bool get supportsWatchlist => true;

  @override
  Listenable get watchlistChanges => list;

  @override
  Future<void> ensureWatchlistLoaded() => list.sync();

  @override
  bool? isOnWatchlist(MediaKind kind, CatalogItemIds ids) => list.containsIds(kind, ids);

  @override
  Future<CatalogItemIds?> resolveItemIds(MediaKind kind, ExternalIds external) async =>
      external.hasCatalogIds ? CatalogItemIds.fromExternal(external) : null;

  void addTitle(WatchlistEntry title) => list.addAll([title]);

  @override
  Future<void> addToWatchlist(MediaKind kind, CatalogItemIds ids) =>
      throw UnsupportedError('The own list needs a title: use addTitle');

  @override
  Future<void> removeFromWatchlist(MediaKind kind, CatalogItemIds ids) async => list.removeIds(kind, ids);

  // Nothing to explore: the list has a page of its own.

  @override
  List<CatalogRowId> get supportedRows => const [];

  @override
  Future<CatalogPage> fetchRow(CatalogRowId row, {int page = 1, int limit = 25}) async => const CatalogPage(items: []);

  @override
  Future<List<CatalogItem>> search(String query, {int limit = 30}) async => const [];

  @override
  Future<CatalogDetail> fetchDetail(CatalogItem item, {int castLimit = 20, int relatedLimit = 20}) async =>
      CatalogDetail(item: item);

  @override
  void dispose() {}
}
