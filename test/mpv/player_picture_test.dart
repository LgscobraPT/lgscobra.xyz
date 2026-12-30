import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/mpv/player/player_native.dart';
import 'package:plezy/mpv/player/player_picture.dart';

import '../test_helpers/mock_player_channels.dart';

final class _ReadyPlayer extends PlayerNative {
  void markInitialized() => initialized = true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('an answer without a whole picture is none', () {
    final rgba = Uint8List(4 * 2 * 4);
    expect(PlayerPicture.fromAnswer({'width': 4, 'height': 2, 'rgba': rgba})!.rgba, same(rgba));
    for (final answer in <Map<Object?, Object?>?>[
      null,
      {},
      {'width': 4, 'height': 2},
      {'width': 4, 'height': 3, 'rgba': rgba},
      {'width': 0, 'height': 0, 'rgba': Uint8List(0)},
      {'width': 4.0, 'height': 2, 'rgba': rgba},
      {'width': 4, 'height': 2, 'rgba': '11111111'},
    ]) {
      expect(PlayerPicture.fromAnswer(answer), isNull, reason: '$answer');
    }
  });

  test('a player asks for a small one, and copes with one that gives none', () async {
    Object? asked;
    var gives = true;
    await withMockPlayerChannels(
      methodChannelName: 'com.plezy/mpv_player',
      eventChannelName: 'com.plezy/mpv_player/events',
      methodHandler: (call) async {
        if (call.method == 'initialize') return true;
        if (call.method != 'capturePicture') return null;
        asked = call.arguments;
        if (!gives) throw PlatformException(code: 'CAPTURE_FAILED');
        return {'width': 2, 'height': 1, 'rgba': Uint8List(8)};
      },
      testBody: () async {
        final player = _ReadyPlayer();
        expect(await player.capturePicture(), isNull, reason: 'nothing is on yet');
        expect(asked, isNull);
        player.markInitialized();
        expect((await player.capturePicture(longestSide: 384))!.width, 2);
        expect(asked, {'longestSide': 384});
        gives = false;
        expect(await player.capturePicture(), isNull);
        await player.dispose();
        expect(await player.capturePicture(), isNull);
      },
    );
  });
}
