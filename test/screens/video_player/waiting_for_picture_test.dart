import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/screens/video_player/waiting_for_picture.dart';

void main() {
  const moment = Duration(milliseconds: 1);

  void run(void Function(FakeAsync async, WaitingForPicture waiting, List<bool> told) body) => fakeAsync((async) {
    final waiting = WaitingForPicture();
    final told = <bool>[];
    waiting.addListener(() => told.add(waiting.value));
    body(async, waiting, told);
    waiting.dispose();
    expect(async.pendingTimers, isEmpty);
  });

  test('a film that runs out of data waits at once', () {
    run((async, waiting, told) {
      waiting.setBuffering(true);
      expect(waiting.value, isTrue);
      waiting.setBuffering(false);
      expect(waiting.value, isFalse);
    });
  });

  test('a jump counts once it is slow, and until it arrives', () {
    run((async, waiting, told) {
      waiting.setSeeking(true);
      async.elapse(WaitingForPicture.slow - moment);
      expect(waiting.value, isFalse);
      async.elapse(moment);
      expect(waiting.value, isTrue);
      waiting.setSeeking(false);
      expect(waiting.value, isFalse);
      expect(told, [true, false]);
    });
  });

  test('quick jumps in a row tell nothing', () {
    run((async, waiting, told) {
      for (var i = 0; i < 10; i++) {
        waiting.setSeeking(true);
        async.elapse(WaitingForPicture.slow ~/ 2);
        waiting.setSeeking(false);
        async.elapse(moment);
      }
      async.elapse(WaitingForPicture.slow);
      expect(told, isEmpty);
    });
  });

  test('another jump on top of a slow one does not start the wait again', () {
    run((async, waiting, told) {
      waiting.setSeeking(true);
      async.elapse(WaitingForPicture.slow ~/ 2);
      waiting.setSeeking(true);
      async.elapse(WaitingForPicture.slow ~/ 2);
      expect(waiting.value, isTrue);
    });
  });

  test('a jump that lands without data goes on waiting', () {
    run((async, waiting, told) {
      waiting.setSeeking(true);
      async.elapse(WaitingForPicture.slow);
      waiting.setBuffering(true);
      waiting.setSeeking(false);
      expect(waiting.value, isTrue);
      expect(told, [true]);
      waiting.setBuffering(false);
      expect(waiting.value, isFalse);
    });
  });

  test('a reset forgets both, also a jump that is not slow yet', () {
    run((async, waiting, told) {
      waiting.setBuffering(true);
      waiting.setSeeking(true);
      waiting.reset();
      expect(waiting.value, isFalse);
      async.elapse(WaitingForPicture.slow * 2);
      expect(told, [true, false]);
    });
  });
}
