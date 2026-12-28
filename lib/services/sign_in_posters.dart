import 'dart:convert';

import 'package:http/http.dart' as http;

import '../app_config.dart';
import '../utils/app_logger.dart';
import 'base_shared_preferences_service.dart';
import 'jellyfin_client.dart';

/// Address of an item's picture. The server hands these out to anyone who
/// knows the id, so it carries no token.
String publicImageUrl(String baseUrl, String itemId, {required int height}) =>
    '$baseUrl/Items/${Uri.encodeComponent(itemId)}/Images/Primary?maxHeight=$height&quality=80&format=Webp';

/// Which of the library's posters the sign-in page shows.
///
/// Nothing can be listed before sign-in, so the page uses what this device
/// remembers from its last session and, on a new device, what an
/// administrator chose to share ([JellyfinClient.shareSignInPosters]).
abstract final class SignInPosters {
  static const _prefsKey = 'sign_in_poster_ids';
  static const _refreshedKey = 'sign_in_posters_refreshed_at';
  static const _offeredKey = 'sign_in_posters_offered';
  static const _refreshEvery = Duration(days: 2);
  static final _marker = RegExp(r'/\* lgscobra-posters:([0-9A-Za-z,-]*) \*/\n?');

  static String writeTo(String css, List<String> ids) {
    final rest = css.replaceAll(_marker, '');
    return ids.isEmpty ? rest : '/* lgscobra-posters:${ids.join(',')} */\n$rest';
  }

  static List<String> readFrom(String? css) =>
      _marker.firstMatch(css ?? '')?.group(1)?.split(',').where((id) => id.isNotEmpty).toList() ?? const [];

  static Future<List<String>> remembered() async {
    final prefs = await BaseSharedPreferencesService.sharedCache();
    return prefs.getStringList(_prefsKey) ?? const [];
  }

  static Future<List<String>> shared({http.Client? client}) async {
    final connection = client ?? http.Client();
    try {
      final response = await connection
          .get(Uri.parse('$fixedServerUrl/Branding/Configuration'))
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) return const [];
      final json = jsonDecode(utf8.decode(response.bodyBytes));
      return readFrom(json is Map<String, dynamic> ? json['CustomCss'] as String? : null);
    } catch (error) {
      appLogger.d('Shared sign-in posters unavailable', error: error);
      return const [];
    } finally {
      if (client == null) connection.close();
    }
  }

  /// Whether an administrator is still to be asked about sharing; asking
  /// counts, whatever the answer.
  static Future<bool> claimOffer() async {
    final prefs = await BaseSharedPreferencesService.sharedCache();
    if (prefs.getBool(_offeredKey) ?? false) return false;
    if ((await shared()).isNotEmpty) return false;
    await prefs.setBool(_offeredKey, true);
    return true;
  }

  /// Notes the library's posters for the next time this device is signed out.
  static Future<void> refresh(JellyfinClient client) async {
    try {
      final prefs = await BaseSharedPreferencesService.sharedCache();
      final last = prefs.getInt(_refreshedKey) ?? 0;
      final age = DateTime.now().millisecondsSinceEpoch - last;
      if (age >= 0 && age < _refreshEvery.inMilliseconds) return;
      final ids = await client.fetchPosterIds();
      if (ids.isEmpty) return;
      await prefs.setStringList(_prefsKey, ids);
      await prefs.setInt(_refreshedKey, DateTime.now().millisecondsSinceEpoch);
      // Keep an existing share current; never start one unasked.
      if (client.connection.isAdministrator && (await shared()).isNotEmpty) await client.shareSignInPosters(ids);
    } catch (error, stackTrace) {
      appLogger.d('Sign-in posters not refreshed', error: error, stackTrace: stackTrace);
    }
  }
}
