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
  void sync({required bool paused, bool allowed = true, int at = 0}) => screen.sync(
    paused: paused,
    allowed: allowed,
    position: Duration(seconds: at),
  );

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

  test('goes from the scenes to the cast to a person, and back the same way', () {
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
      expect(screen.castShown, isFalse, reason: 'every pause starts with the scenes');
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

  test('remembers where the viewer was until the film is there again', () {
    run((time) {
      Duration at(int seconds) => Duration(seconds: seconds);
      sync(paused: true, at: 600);
      time.elapse(PauseScreenController.delay);
      screen.leaveFor(at(500), position: at(600));
      expect(screen.isComing, isFalse, reason: 'it does not wait for the film to be there');
      expect(screen.cameFrom, at(600));
      sync(paused: true, at: 600);
      expect(screen.cameFrom, at(600), reason: 'a jump takes a moment');
      expect(screen.isComing, isFalse);
      sync(paused: false, at: 500);
      screen.leaveFor(at(300), position: at(520));
      expect(screen.cameFrom, at(600), reason: 'looking for a scene can take more than one try');
      sync(paused: false, at: 589);
      expect(screen.cameFrom, at(600));
      sync(paused: false, at: 591);
      expect(screen.cameFrom, isNull);

      screen.leaveFor(at(500), position: at(700));
      screen.leaveFor(at(700), position: at(510));
      expect(screen.cameFrom, isNull, reason: 'back by hand');

      screen.leaveFor(at(691), position: at(700));
      expect(screen.cameFrom, isNull, reason: 'a few seconds are not worth a way back');
      screen
        ..leaveFor(at(500), position: at(700))
        ..leaveFor(at(491), position: at(500));
      expect(screen.cameFrom, at(700));

      screen.leaveFor(at(500), position: at(700));
      screen.forget();
      expect(screen.cameFrom, isNull);
      expect(screen.cast, isEmpty);
    });
  });

  test('from left to right there are the small buttons, the scenes and the time', () {
    run((time) {
      final reached = <PauseSpot>[];
      for (final spot in PauseSpot.values) {
        screen.attachSpot(spot, () {
          reached.add(spot);
          return true;
        });
      }
      sync(paused: true);
      time.elapse(PauseScreenController.delay);
      expect(screen.focusLeftOf(PauseSpot.cast), isFalse);
      expect(screen.focusRightOf(PauseSpot.cast), isTrue);
      expect(screen.focusRightOf(PauseSpot.scenes), isTrue);
      expect(screen.focusRightOf(PauseSpot.time), isFalse);
      expect(screen.focusLeftOf(PauseSpot.time), isTrue);
      expect(screen.focusLeftOf(PauseSpot.scenes), isTrue);
      expect(reached, [PauseSpot.scenes, PauseSpot.time, PauseSpot.scenes, PauseSpot.cast]);

      // At the start of a film there is nothing between them.
      reached.clear();
      screen.attachSpot(PauseSpot.scenes, () => false);
      expect(screen.focusRightOf(PauseSpot.cast), isTrue);
      expect(screen.focusLeftOf(PauseSpot.time), isTrue);
      expect(reached, [PauseSpot.time, PauseSpot.cast]);
    });
  });

  test('a remote goes up from the scenes, past what is not there', () {
    run((time) {
      final reached = <PauseSpot>[];
      bool Function() spot(PauseSpot spot, {bool takes = true}) => () {
        if (takes) reached.add(spot);
        return takes;
      };
      final scenes = spot(PauseSpot.scenes);
      screen
        ..attachSpot(PauseSpot.scenes, scenes)
        ..attachSpot(PauseSpot.cast, spot(PauseSpot.cast, takes: false))
        ..attachSpot(PauseSpot.time, spot(PauseSpot.time));
      expect(screen.requestFocus(), isFalse, reason: 'not open');

      sync(paused: true);
      time.elapse(PauseScreenController.delay);
      expect(screen.requestFocus(), isTrue);
      expect(screen.focusAbove(PauseSpot.scenes), isTrue);
      expect(screen.focusAbove(PauseSpot.time), isFalse);
      expect(screen.focusBelow(PauseSpot.time), isTrue);
      expect(screen.focusBelow(PauseSpot.scenes), isFalse);
      expect(reached, [PauseSpot.scenes, PauseSpot.time, PauseSpot.scenes]);

      screen.detachSpot(PauseSpot.scenes, scenes);
      reached.clear();
      expect(screen.requestFocus(), isTrue);
      expect(reached, [PauseSpot.time], reason: 'the lowest one that is there');

      var panel = 0;
      screen
        ..attachPanel(() => panel++)
        ..showCast();
      expect(screen.requestFocus(), isTrue);
      expect(panel, 1);
      expect(screen.focusSpot(PauseSpot.time), isFalse);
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
