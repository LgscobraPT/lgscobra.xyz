part of '../../jellyfin_client.dart';

/// Everyone on the server and their public profiles, from the add-on in
/// jellyfin-addon/. A server without it answers that it knows no such page.
mixin _JellyfinPeopleMethods on _JellyfinClientInternals {
  static const _timeout = Duration(seconds: 12);

  /// While something plays, the server hears of it this often.
  static const _tellEvery = Duration(seconds: 20);

  /// Null until the server was asked for the first time.
  bool? _hasPeople;
  ({String itemId, bool paused, DateTime at})? _told;

  String? get peopleVersion => _peopleVersion;
  String? _peopleVersion;

  static String _profileParam() => ViewerHistory.active?.profileId ?? 'main';

  Future<List<Person>?> fetchPeople() async {
    final response = await _http.get(
      '/Lgscobra/People',
      queryParameters: {'profile': _profileParam()},
      timeout: _timeout,
    );
    _hasPeople = response.statusCode != 404;
    if (response.statusCode == 404) return null;
    throwIfHttpError(response);
    final answer = response.data is Map<String, dynamic> ? response.data as Map<String, dynamic> : const {};
    _peopleVersion = answer['Version'] as String?;
    final people = answer['People'];
    return [
      if (people is List)
        for (final person in people) ?Person.fromJson(person, baseUrl: connection.baseUrl),
    ];
  }

  Future<PersonProfile?> fetchPersonProfile(String id) async {
    final response = await _http.get(
      '/Lgscobra/People/${Uri.encodeComponent(id)}',
      queryParameters: {'profile': _profileParam()},
      timeout: const Duration(seconds: 30),
    );
    if (response.statusCode == 404) return null;
    throwIfHttpError(response);
    return PersonProfile.fromJson(response.data, baseUrl: connection.baseUrl);
  }

  /// Says what an extra profile is playing. The server is told nothing else of
  /// it, as it would file it under the account. Null once it has stopped.
  @override
  void _tellPeople(String? itemId, {Duration position = Duration.zero, bool isPaused = false}) {
    if (_hasPeople == false) return;
    final told = _told;
    final now = DateTime.now();
    if (itemId == null) {
      _told = null;
    } else {
      if (told != null && told.itemId == itemId && told.paused == isPaused && now.difference(told.at) < _tellEvery) {
        return;
      }
      _told = (itemId: itemId, paused: isPaused, at: now);
    }
    unawaited(_postHere(itemId, position, isPaused));
  }

  Future<void> _postHere(String? itemId, Duration position, bool isPaused) async {
    try {
      final response = await _http.post(
        '/Lgscobra/Here',
        body: {
          'Profile': _profileParam(),
          'ItemId': ?itemId,
          'PositionTicks': msToJellyfinTicks(position.inMilliseconds),
          'Paused': isPaused,
        },
        timeout: _timeout,
      );
      if (response.statusCode == 404) _hasPeople = false;
    } catch (error) {
      appLogger.d('Others not told what is playing', error: error);
    }
  }
}

/// Puts the add-on on the server. For its administrators.
extension PeopleAddOn on JellyfinClient {
  static const _name = 'lgscobra.xyz People';
  static const _id = '5a0c6f0e6f0b4f5e9d0a7f3c1b1f6c21';

  /// Installs the add-on from this app's own list ([peopleAddOnListUrl]) and
  /// restarts the server, which is when it starts to work.
  Future<void> installPeopleAddOn() async {
    final listed = await _http.get('/Repositories', timeout: const Duration(seconds: 15));
    throwIfHttpError(listed);
    final lists = listed.data is List ? listed.data as List : const [];
    if (!lists.any((list) => list is Map && list['Url'] == peopleAddOnListUrl)) {
      throwIfHttpError(
        await _http.post(
          '/Repositories',
          body: [
            ...lists,
            {'Name': 'lgscobra.xyz', 'Url': peopleAddOnListUrl, 'Enabled': true},
          ],
        ),
      );
    }
    // The answer comes once the add-on is on the server's disk.
    throwIfHttpError(
      await _http.post(
        '/Packages/Installed/${Uri.encodeComponent(_name)}',
        queryParameters: {'assemblyGuid': _id, 'repositoryUrl': peopleAddOnListUrl},
        timeout: const Duration(minutes: 2),
      ),
    );
    throwIfHttpError(await _http.post('/System/Restart'));
  }
}
