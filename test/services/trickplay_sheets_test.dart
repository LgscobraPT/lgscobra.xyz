import 'dart:async';
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/services/trickplay_sheets.dart';

void main() {
  late List<int> asked;
  late Map<int, Completer<Uint8List>> answers;

  setUp(() {
    asked = [];
    answers = {};
  });

  TrickplaySheets sheets({int count = 5}) => TrickplaySheets(
    count: count,
    fetch: (sheet) {
      asked.add(sheet);
      return (answers[sheet] = Completer<Uint8List>()).future;
    },
  );

  test('a mouse that runs along the bar brings only the sheet it stops on', () {
    fakeAsync((async) {
      final film = sheets();
      for (var sheet = 0; sheet < 5; sheet++) {
        film.look(sheet);
        async.elapse(const Duration(milliseconds: 20));
      }
      async.elapse(const Duration(milliseconds: 100));
      expect(asked, [4]);
    });
  });

  test('a sheet that was passed comes when somebody returns to it', () {
    fakeAsync((async) {
      final film = sheets()..look(1);
      Uint8List? got;
      unawaited(film.get(1).then((bytes) => got = bytes));
      film.look(2);
      async.elapse(const Duration(seconds: 1));
      expect(asked, [2]);
      film.look(1);
      async.elapse(const Duration(seconds: 1));
      expect(asked, [2, 1]);
      answers[1]!.complete(Uint8List(7));
      async.flushMicrotasks();
      expect(got, hasLength(7));
      expect(film.isHere(1), isTrue);
      film.look(3);
      film.look(1);
      async.elapse(const Duration(seconds: 1));
      expect(asked, [2, 1], reason: 'it is here');
    });
  });

  test('nothing is asked for while the film needs the line', () {
    fakeAsync((async) {
      final film = sheets()..look(1, mayLoad: false);
      async.elapse(const Duration(seconds: 1));
      expect(asked, isEmpty);
      film.look(1);
      async.elapse(const Duration(seconds: 1));
      expect(asked, [1]);
    });
  });

  test('the last one looked at does not queue behind all the others', () {
    fakeAsync((async) {
      final film = sheets();
      for (var sheet = 0; sheet < 5; sheet++) {
        film.look(sheet);
        async.elapse(const Duration(milliseconds: 200));
      }
      expect(asked, [0, 1], reason: 'two are on their way');
      answers[0]!.complete(Uint8List(1));
      async.flushMicrotasks();
      expect(asked, [0, 1, 4]);
      answers[1]!.completeError(StateError('offline'));
      async.elapse(const Duration(seconds: 1));
      expect(asked, [0, 1, 4]);
    });
  });

  test('sheets looked at together come one after the other, the first one first', () {
    fakeAsync((async) {
      final film = sheets()..lookAtAll({3, 2, 4, 1});
      async.elapse(const Duration(milliseconds: 100));
      expect(asked, [3, 2], reason: 'never more than two at once');
      answers[3]!.complete(Uint8List(1));
      async.flushMicrotasks();
      expect(asked, [3, 2, 4]);
      film.lookAtAll({0, 4});
      answers[2]!.completeError(StateError('offline'));
      async.flushMicrotasks();
      expect(asked, [3, 2, 4, 0], reason: 'nobody looks at 1 any more');
      film.lookAtAll(const {});
      answers[4]!.complete(Uint8List(1));
      answers[0]!.complete(Uint8List(1));
      async.elapse(const Duration(seconds: 1));
      expect(asked, [3, 2, 4, 0]);
      film.dispose();
    });
  });

  test('somebody who never comes to rest still gets sheets', () {
    fakeAsync((async) {
      final film = sheets();
      for (var sheet = 0; sheet < 5; sheet++) {
        film.lookAtAll({sheet});
        async.elapse(const Duration(milliseconds: 30));
      }
      expect(asked, [2]);
      film.dispose();
    });
  });

  test('a mouse that keeps moving over one sheet still gets it', () {
    fakeAsync((async) {
      final film = sheets();
      for (var move = 0; move < 10; move++) {
        film.look(1);
        async.elapse(const Duration(milliseconds: 20));
      }
      expect(asked, [1]);
    });
  });

  test('the rest comes one at a time, closest first and forwards before back', () {
    fakeAsync((async) {
      final film = sheets();
      final order = <int>[];
      for (var turn = 0; turn < 5; turn++) {
        bool? more;
        unawaited(film.loadAhead(2).then((value) => more = value));
        async.flushMicrotasks();
        order.add(asked.last);
        final running = asked.length;
        unawaited(film.loadAhead(2));
        async.flushMicrotasks();
        expect(asked, hasLength(running), reason: 'one is on its way');
        answers[asked.last]!.complete(Uint8List(1));
        async.flushMicrotasks();
        expect(more, isTrue);
      }
      expect(order, [2, 3, 1, 4, 0]);
      bool? more;
      unawaited(film.loadAhead(2).then((value) => more = value));
      async.flushMicrotasks();
      expect(more, isFalse);
    });
  });

  test('a sheet that cannot be had is left alone for a while, and then for good', () {
    fakeAsync((async) {
      final film = sheets(count: 1);
      var more = true;
      void next() {
        unawaited(film.loadAhead(0).then((value) => more = value));
        async.flushMicrotasks();
        if (!(answers[0]?.isCompleted ?? true)) answers[0]!.completeError(StateError('offline'));
        async.flushMicrotasks();
      }

      for (var second = 0; second < 300 && more; second += 2) {
        next();
        async.elapse(const Duration(seconds: 2));
      }
      expect(more, isFalse);
      expect(asked, [0, 0, 0]);

      // Somebody who looks at it gets another try.
      async.elapse(const Duration(minutes: 1));
      film.look(0);
      async.elapse(const Duration(seconds: 1));
      expect(asked, hasLength(4));
    });
  });

  test('nobody waits for a film that is over', () {
    fakeAsync((async) {
      final film = sheets()..look(1);
      Object? error;
      unawaited(film.get(1).then((_) {}, onError: (Object e) => error = e));
      film.dispose();
      async.elapse(const Duration(seconds: 1));
      expect(error, isStateError);
      expect(asked, isEmpty);
      expect(film.get(1), throwsStateError);
      async.flushMicrotasks();
    });
  });
}
