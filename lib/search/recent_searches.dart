import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../media/media_item.dart';
import '../media/media_kind.dart';
import '../media/media_person.dart';
import '../utils/app_logger.dart';

/// What a search led to: a title, a person, or words that found several.
@immutable
class RecentSearch {
  const RecentSearch._({required this.text, this.titleId, this.personId, this.picture});

  const RecentSearch.words(String words) : this._(text: words);

  RecentSearch.title(MediaItem title) : this._(text: title.title ?? '', titleId: title.id);

  /// The picture is kept without the key that opens it.
  RecentSearch.person(MediaPerson person)
    : this._(text: person.name, personId: person.id, picture: _withoutKey(person.thumbPath));

  final String text;
  final String? titleId;
  final String? personId;
  final String? picture;

  static String? _withoutKey(String? path) {
    final uri = path == null ? null : Uri.tryParse(path);
    if (uri == null) return null;
    final from = uri.path.indexOf('/Items/');
    if (from < 0) return null;
    final tag = uri.queryParameters['tag'];
    return '${uri.path.substring(from)}${tag == null ? '' : '?tag=${Uri.encodeQueryComponent(tag)}'}';
  }

  String get key => titleId ?? personId ?? text.toLowerCase();

  Map<String, Object?> toJson() => {
    'text': text,
    if (titleId != null) 'title': titleId,
    if (personId != null) 'person': personId,
    if (picture != null) 'picture': picture,
  };

  static RecentSearch? fromJson(Object? json) => switch (json) {
    {'text': final String text} when text.isNotEmpty => RecentSearch._(
      text: text,
      titleId: json['title'] as String?,
      personId: json['person'] as String?,
      picture: json['picture'] as String?,
    ),
    _ => null,
  };
}

/// The last searches of one profile, on this device only.
class RecentSearches extends ChangeNotifier {
  RecentSearches({required String profileId, required this._prefs}) : _prefsKey = 'recent_searches_$profileId' {
    try {
      final saved = _prefs.getString(_prefsKey);
      if (saved != null) _entries = [for (final json in jsonDecode(saved) as List) ?RecentSearch.fromJson(json)];
    } catch (error, stackTrace) {
      appLogger.w('Recent searches could not be read', error: error, stackTrace: stackTrace);
    }
  }

  static const _most = 12;

  final SharedPreferencesWithCache _prefs;
  final String _prefsKey;

  List<RecentSearch> _entries = const [];

  /// Latest first.
  List<RecentSearch> get entries => _entries;

  static bool canKeep(MediaItem item) => item.kind == MediaKind.movie || item.kind == MediaKind.show;

  void add(RecentSearch search) {
    if (search.text.trim().isEmpty) return;
    _save([search, ..._entries.where((entry) => entry.key != search.key)].take(_most).toList());
  }

  void remove(RecentSearch search) => _save([..._entries.where((entry) => entry.key != search.key)]);

  void clear() => _save(const []);

  void _save(List<RecentSearch> entries) {
    _entries = entries;
    notifyListeners();
    final saved = entries.isEmpty ? _prefs.remove(_prefsKey) : _prefs.setString(_prefsKey, jsonEncode(entries));
    saved.ignore();
  }
}
