import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_role.dart';
import 'package:plezy/widgets/video_controls/pause_screen/pause_screen_controller.dart';

const _cast = [
  MediaRole(id: 'p1', tag: 'Marta', role: 'Elin'),
  MediaRole(id: 'p2', tag: 'Tomás', role: 'The ferryman'),
  MediaRole(tag: 'Nobody the server knows'),
];

void main() {
  late PauseScreenController screen;
  void sync({required bool paused, bool allowed = true}) => screen.sync(paused: paused, allowed: allowed);

  void run(void Function(FakeAsync time) body) => fakeAsync((time) {
    screen = PauseScreenController()..setCast(_cast, directors: ['Greta']);
    body(time);
    screen.dispose();
  });

  test('opens a moment after a pause, and closes at once when it plays', () {
    run((time) {
      sync(paused: true);
      expect(screen.isOpen, isFalse);
      time.elapse(PauseScreenController.delay);
      expect(screen.isOpen, isTrue);
      sync(paused: false);
      expect(screen.isOpen, isFalse);
    });
  });

  test('a quick pause and play never shows it', () {
    run((time) {
      sync(paused: true);
      time.elapse(PauseScreenController.delay ~/ 2);
      sync(paused: false);
      time.elapse(const Duration(seconds: 2));
      expect(screen.isOpen, isFalse);
      expect(time.pendingTimers, isEmpty);
    });
  });

  test('stays away without a cast, and comes when it arrives', () {
    run((time) {
      screen.setCast(const []);
      sync(paused: true);
      time.elapse(const Duration(seconds: 2));
      expect(screen.isOpen, isFalse);
      screen.setCast(_cast);
      expect(screen.isOpen, isTrue);
    });
  });

  test('closed by hand, it waits for the next pause', () {
    run((time) {
      sync(paused: true);
      time.elapse(PauseScreenController.delay);
      expect(screen.dismiss(), isTrue);
      expect(screen.dismiss(), isFalse);
      sync(paused: true);
      time.elapse(const Duration(seconds: 2));
      expect(screen.isOpen, isFalse);

      sync(paused: false);
      sync(paused: true);
      time.elapse(PauseScreenController.delay);
      expect(screen.isOpen, isTrue);
    });
  });

  test('gives way to a prompt and returns after it', () {
    run((time) {
      sync(paused: true);
      time.elapse(PauseScreenController.delay);
      sync(paused: true, allowed: false);
      expect(screen.isOpen, isFalse);
      sync(paused: true);
      expect(screen.isOpen, isTrue);
    });
  });

  test('goes to a person and back, and forgets them when it closes', () {
    run((time) {
      screen.showPerson(_cast.first);
      expect(screen.person, isNull, reason: 'not open yet');
      sync(paused: true);
      time.elapse(PauseScreenController.delay);
      screen.showPerson(_cast.last);
      expect(screen.person, isNull, reason: 'nothing to ask the server for');

      screen.showPerson(_cast.first);
      expect(screen.person, _cast.first);
      expect(screen.closePerson(), isTrue);
      expect(screen.closePerson(), isFalse);

      screen.showPerson(_cast.first);
      sync(paused: false);
      expect(screen.person, isNull);
    });
  });

  test('tells its listeners only when something changed', () {
    run((time) {
      var told = 0;
      sync(paused: false);
      screen.addListener(() => told++);
      sync(paused: false);
      screen.setCast([..._cast], directors: ['Greta']);
      expect(told, 0);
    });
  });
}
