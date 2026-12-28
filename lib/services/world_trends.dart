import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../media/media_kind.dart';
import '../media/title_copies.dart';
import '../utils/app_logger.dart';
import '../utils/media_server_http_client.dart';
import 'base_shared_preferences_service.dart';

/// One article as a title: its name folded for matching, and what the article
/// says about which title of that name it is.
@immutable
class TrendArticle {
  const TrendArticle({required this.key, required this.words, this.kind, this.year});

  final String key;
  final int words;
  final MediaKind? kind;
  final int? year;

  static final _notArticles = RegExp(
    r'^(Special|Wikipedia|Portal|File|Help|Talk|User|User talk|Template|Category|Draft|Module):',
  );
  static final _qualified = RegExp(r'^(.+) \(([^()]+)\)$');
  static final _episodeList = RegExp(r'^List of (.+) episodes$');
  static final _season = RegExp(r'^(.+?),? season \d+$');
  static final _year = RegExp(r'\b(?:19|20)\d\d\b');
  static final _filmWords = RegExp(r'\bfilms?\b');
  static final _showWords = RegExp(r'\b(TV|series|miniseries|season|anime|manga|sitcom)\b');

  /// Null for an article that names something other than a film or a series.
  static TrendArticle? parse(String article) {
    var name = article.replaceAll('_', ' ').trim();
    if (name == 'Main Page' || _notArticles.hasMatch(name)) return null;
    MediaKind? kind;
    int? year;
    if (_qualified.firstMatch(name) case final match?) {
      final qualifier = match[2]!;
      if (_filmWords.hasMatch(qualifier)) {
        kind = MediaKind.movie;
      } else if (_showWords.hasMatch(qualifier)) {
        kind = MediaKind.show;
      } else if (qualifier != 'franchise') {
        return null;
      }
      if (_year.stringMatch(qualifier) case final value?) year = int.parse(value);
      name = match[1]!;
    }
    if ((_episodeList.firstMatch(name) ?? _season.firstMatch(name)) case final match?) {
      kind = MediaKind.show;
      name = match[1]!;
      // A season's year is not the year its series began.
      year = null;
    }
    final key = foldTitle(name);
    if (key.isEmpty) return null;
    return TrendArticle(key: key, words: name.split(' ').length, kind: kind, year: year);
  }
}

typedef _Reads = ({TrendArticle article, int reads});

/// How much attention titles are getting around the world, measured by how
/// often their Wikipedia articles were read over the last few days.
///
/// Wikipedia publishes its thousand most read articles of every day, to
/// anyone and without a key. Nothing about the library is sent.
class WorldTrends {
  WorldTrends._(this._byKey);

  @visibleForTesting
  factory WorldTrends.of(Map<String, int> readsByArticle) {
    final byKey = <String, List<_Reads>>{};
    readsByArticle.forEach((name, reads) {
      final article = TrendArticle.parse(name);
      if (article != null) (byKey[article.key] ??= []).add((article: article, reads: reads));
    });
    return WorldTrends._(byKey);
  }

  static const _prefsKey = 'world_trends';
  static const _keepFor = Duration(hours: 12);
  static const _days = 3;
  static const _timeout = Duration(seconds: 5);

  static Future<WorldTrends>? _loading;
  static DateTime? _loadedAt;

  final Map<String, List<_Reads>> _byKey;

  /// Reads of the article about this title; 0 when it is not among the most
  /// read.
  int readsOf({required Iterable<String> names, required MediaKind kind, int? year}) {
    var best = 0;
    for (final key in {for (final name in names) foldTitle(name)}) {
      var reads = 0;
      for (final entry in _byKey[key] ?? const <_Reads>[]) {
        final article = entry.article;
        if (article.kind != null && article.kind != kind) continue;
        if (kind == MediaKind.movie && article.year != null && year != null && (article.year! - year).abs() > 1) {
          continue;
        }
        // One plain word is as often the thing itself as the film named
        // after it.
        reads += article.kind == null && article.words == 1 ? entry.reads ~/ 4 : entry.reads;
      }
      if (reads > best) best = reads;
    }
    return best;
  }

  /// The current list, from this device while it is recent. Empty when it
  /// cannot be had; never throws.
  static Future<WorldTrends> current({http.Client? client, DateTime? now}) {
    final at = now ?? DateTime.now();
    final loadedAt = _loadedAt;
    if (loadedAt != null && at.difference(loadedAt).abs() > _keepFor) _loading = null;
    return _loading ??= _load(client, at);
  }

  @visibleForTesting
  static void debugReset() {
    _loading = null;
    _loadedAt = null;
  }

  static Future<WorldTrends> _load(http.Client? client, DateTime now) async {
    Map<String, int> stored = const {};
    try {
      final prefs = await BaseSharedPreferencesService.sharedCache();
      if (prefs.getString(_prefsKey) case final text?) {
        final json = jsonDecode(text) as Map<String, dynamic>;
        stored = (json['reads'] as Map<String, dynamic>).cast<String, int>();
        final at = DateTime.fromMillisecondsSinceEpoch(json['at'] as int);
        if (now.difference(at).abs() < _keepFor) {
          _loadedAt = at;
          return WorldTrends.of(stored);
        }
      }
      final fresh = await _fetch(client, now);
      if (fresh.isNotEmpty) {
        await prefs.setString(_prefsKey, jsonEncode({'at': now.millisecondsSinceEpoch, 'reads': fresh}));
        _loadedAt = now;
        return WorldTrends.of(fresh);
      }
    } catch (error, stackTrace) {
      appLogger.d('World trends unavailable', error: error, stackTrace: stackTrace);
    }
    // Asked again with the next page that wants them.
    _loading = null;
    return WorldTrends.of(stored);
  }

  static Future<Map<String, int>> _fetch(http.Client? client, DateTime now) async {
    final connection = client ?? httpClient.inner;
    // The latest day is published some hours after it ends.
    final days = await Future.wait([
      for (var back = 1; back <= _days; back++) _fetchDay(connection, now.toUtc().subtract(Duration(days: back))),
    ]);
    final reads = <String, int>{};
    for (final day in days) {
      day.forEach((name, count) => reads[name] = (reads[name] ?? 0) + count);
    }
    return reads;
  }

  static Future<Map<String, int>> _fetchDay(http.Client client, DateTime day) async {
    String two(int value) => value.toString().padLeft(2, '0');
    try {
      final response = await client
          .get(
            Uri.parse(
              'https://wikimedia.org/api/rest_v1/metrics/pageviews/top/en.wikipedia/all-access'
              '/${day.year}/${two(day.month)}/${two(day.day)}',
            ),
            headers: const {'User-Agent': 'lgscobra.xyz media player'},
          )
          .timeout(_timeout);
      if (response.statusCode != 200) return const {};
      final json = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      final articles = ((json['items'] as List).first as Map<String, dynamic>)['articles'] as List;
      return {
        for (final row in articles.cast<Map<String, dynamic>>())
          if (TrendArticle.parse(row['article'] as String) != null) row['article'] as String: row['views'] as int,
      };
    } catch (error) {
      appLogger.d('Most read articles of $day unavailable', error: error);
      return const {};
    }
  }
}
