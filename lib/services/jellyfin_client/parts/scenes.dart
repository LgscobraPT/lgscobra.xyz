part of '../../jellyfin_client.dart';

/// Scenes cut out of films by the add-on in jellyfin-addon/.
mixin _JellyfinSceneMethods on _JellyfinClientInternals {
  Future<SceneState> sceneState(String itemId, String piece) async {
    // The server itself waits a while for a piece that is not there yet.
    final response = await _http.get(_scenePath(itemId, piece), timeout: const Duration(seconds: 30));
    if (response.statusCode == 404) return SceneState.failed;
    throwIfHttpError(response);
    return switch (response.data) {
      {'State': 'Ready'} => SceneState.ready,
      {'State': 'Making'} => SceneState.making,
      _ => SceneState.failed,
    };
  }

  String scenePicture(String itemId, String piece) => _withApiKey('${_scenePath(itemId, piece)}/Picture');

  static String _scenePath(String itemId, String piece) => '/Lgscobra/Scenes/$itemId/$piece';
}
