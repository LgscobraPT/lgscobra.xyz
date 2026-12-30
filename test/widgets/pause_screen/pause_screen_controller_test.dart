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

  test('is told about a pause before it opens', () {
    run((time) {
      sync(paused: true);
      expect(screen.isComing, isTrue);
      time.elapse(PauseScreenController.delay);
      expect(screen.dismiss(), isTrue);
      expect(screen.isComing, isFalse);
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

  test('goes from the time to the cast to a person, and back the same way', () {
    run((time) {
      screen.showCast();
      expect(screen.castShown, isFalse, reason: 'not open yet');
      sync(paused: true);
      time.elapse(PauseScreenController.delay);
      expect(screen.goBack(), isFalse);
      screen.showPerson(_cast.first);
      expect(screen.person, isNull, reason: 'nobody is listed yet');

      screen.showCast();
      expect(screen.castShown, isTrue);
      screen.showPerson(_cast.last);
      expect(screen.person, isNull, reason: 'nothing to ask the server for');
      screen.showPerson(_cast.first);
      expect(screen.person, _cast.first);

      expect(screen.goBack(), isTrue);
      expect(screen.person, isNull);
      expect(screen.castShown, isTrue);
      expect(screen.goBack(), isTrue);
      expect(screen.castShown, isFalse);
      expect(screen.goBack(), isFalse);
      expect(screen.isOpen, isTrue);

      screen
        ..showCast()
        ..showPerson(_cast.first);
      sync(paused: false);
      expect(screen.person, isNull);
      sync(paused: true);
      time.elapse(PauseScreenController.delay);
      expect(screen.castShown, isFalse, reason: 'every pause starts with the time');
    });
  });

  test('a film without a cast has nobody to list', () {
    run((time) {
      screen.setCast(const []);
      sync(paused: true);
      time.elapse(PauseScreenController.delay);
      expect(screen.isOpen, isTrue);
      screen.showCast();
      expect(screen.castShown, isFalse);
    });
  });

  test('a remote comes to the small button first, or to what is there', () {
    run((time) {
      final reached = <PauseSpot>[];
      bool Function() spot(PauseSpot spot) => () {
        reached.add(spot);
        return true;
      };
      final cast = spot(PauseSpot.cast);
      screen
        ..attachSpot(PauseSpot.time, spot(PauseSpot.time))
        ..attachSpot(PauseSpot.cast, cast);
      expect(screen.requestFocus(), isFalse, reason: 'not open');

      sync(paused: true);
      time.elapse(PauseScreenController.delay);
      expect(screen.requestFocus(), isTrue);
      expect(screen.focusSpot(PauseSpot.time), isTrue);
      expect(reached, [PauseSpot.cast, PauseSpot.time]);

      reached.clear();
      screen.attachSpot(PauseSpot.cast, () => false);
      expect(screen.requestFocus(), isTrue);
      screen.attachSpot(PauseSpot.cast, cast);
      screen.detachSpot(PauseSpot.cast, cast);
      expect(screen.focusSpot(PauseSpot.cast), isFalse);
      expect(screen.requestFocus(), isTrue);
      expect(reached, [PauseSpot.time, PauseSpot.time]);

      var panel = 0;
      screen
        ..attachPanel(() => panel++)
        ..showCast();
      expect(screen.requestFocus(), isTrue);
      expect(panel, 1);
      expect(screen.focusSpot(PauseSpot.time), isFalse, reason: 'the list is in its place');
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
