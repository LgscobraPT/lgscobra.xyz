import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/people/people.dart';
import 'package:plezy/people/people_board.dart';
import 'package:plezy/people/person_look.dart';
import 'package:plezy/people/scenes.dart';

import '../test_helpers/people_fakes.dart';
import '../test_helpers/viewer_store.dart';

void main() {
  late FakePeopleSource source;
  late MemoryViewerStore store;
  setUp(() {
    source = FakePeopleSource();
    store = MemoryViewerStore();
  });

  final boards = <PeopleBoard>[];
  PeopleBoard open(String profileId) {
    final board = PeopleBoard(profileId: profileId, source: () => source, store: () => store);
    boards.add(board);
    return board;
  }

  // Closed inside the test: a board still open has a timer running.
  void boardTest(String what, Future<void> Function(WidgetTester tester) body) => testWidgets(what, (tester) async {
    boards.clear();
    await body(tester);
    for (final board in boards) {
      board.dispose();
    }
  });

  boardTest('asks once on its own, then only while someone looks', (tester) async {
    final board = open('local-main');
    await tester.pump(const Duration(seconds: 3));
    expect(source.asked, 0);
    await tester.pump(const Duration(seconds: 2));
    expect(source.asked, 1);
    await tester.pump(const Duration(minutes: 5));
    expect(source.asked, 1);

    final stop = board.watch(const Duration(seconds: 15));
    await tester.pump(const Duration(seconds: 16));
    expect(source.asked, 2);
    await tester.pump(const Duration(seconds: 15));
    expect(source.asked, 3);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pump(const Duration(minutes: 2));
    expect(source.asked, 3, reason: 'nobody sees it');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 1));
    expect(source.asked, 4, reason: 'looking again');

    stop();
    await tester.pump(const Duration(minutes: 2));
    expect(source.asked, 4);
  });

  boardTest('stops asking a server without the add-on', (tester) async {
    source.people = null;
    final board = open('local-main')..watch(const Duration(seconds: 15));
    await tester.pump();
    await tester.pump(const Duration(minutes: 5));
    expect(board.isAvailable, isFalse);
    expect(board.people, isNull);
    expect(source.asked, 1);

    source.people = [const Person(id: 'a', name: 'Alex', isMe: true)];
    board.watch(const Duration(seconds: 15));
    await tester.pump(const Duration(milliseconds: 1));
    expect(board.isAvailable, isTrue, reason: 'opening the page asks again');
    expect(board.me!.name, 'Alex');
  });

  boardTest('keeps what it knew when the server does not answer', (tester) async {
    source.people = [const Person(id: 'a', name: 'Alex', isMe: true)];
    final board = open('local-main');
    await board.refresh();
    source.broken = true;
    await board.refresh();
    expect(board.hasFailed, isTrue);
    expect(board.people, hasLength(1));
  });

  boardTest('the others who watch, those who paused last', (tester) async {
    source.people = [
      const Person(
        id: 'i',
        name: 'Ines',
        now: NowWatching(itemId: 'e1', isPaused: true),
      ),
      const Person(
        id: 'a',
        name: 'Alex',
        isMe: true,
        now: NowWatching(itemId: 'e1'),
      ),
      const Person(id: 'd', name: 'Duarte'),
      const Person(
        id: 'r',
        name: 'Rita',
        now: NowWatching(itemId: 'gone'),
      ),
    ];
    final board = open('local-main');
    await board.refresh();
    expect([for (final person in board.watching) person.name], ['Rita', 'Ines']);
    expect(board.titleOf('e1')!.title, 'Chapter 1');
    expect(board.titleOf('gone'), isNull);
    await board.refresh();
    expect(source.titlesAsked, [
      {'e1', 'gone'},
    ], reason: 'neither the found nor the missing are asked for again');
  });

  boardTest('an episode that was watched stands for its series', (tester) async {
    source.profile = PersonProfile(
      person: const Person(id: 'r', name: 'Rita'),
      recent: [
        LastWatched(itemId: 'e1', finished: true, at: DateTime(2026)),
        LastWatched(itemId: 'f1', finished: true, at: DateTime(2026)),
      ],
    );
    final board = open('local-main');
    await board.profileOf('r');
    expect(board.wholeTitleOf('e1')!.kind, MediaKind.show);
    expect(board.wholeTitleOf('f1')!.title, 'Film');
  });

  boardTest('the choice to hide is kept with the account, one per profile', (tester) async {
    await open('local-main').setPublic(false);
    await open('viewer-7').setPublic(true);
    expect(store.rows, {
      'privacy-main': {'public': 'false'},
      'privacy-viewer-7': {'public': 'true'},
    });
    expect(source.asked, 2, reason: 'to show what others now see');
  });

  boardTest('a title is taken off the page, and put back, without losing the rest', (tester) async {
    store.rows['look-viewer-7'] = {'line': 'Hello', 'light': 'teal', 'picks': 'f1,g0'};
    final board = open('viewer-7');
    await board.takeOff('f1');
    await board.takeOff('s1');
    var look = await board.look();
    expect(look.line, 'Hello');
    expect(look.light, 'teal');
    expect(look.picks, ['f1', 'g0']);
    expect(look.removed.keys, ['f1', 's1']);
    await board.putBack(['f1', 's1']);
    look = await board.look();
    expect(look.removed, isEmpty);
    expect(store.rows['look-viewer-7'], {'line': 'Hello', 'light': 'teal', 'picks': 'f1,g0'});
    expect(store.rows, isNot(contains('look-main')));
  });

  test('a look that cannot be read is an empty one', () {
    for (final removed in ['', 'nonsense', '[1]', '{"a":"b"}']) {
      expect(PersonLook.fromRow({'removed': removed, 'picks': ','}).toRow(), isEmpty);
    }
  });

  boardTest('knows an add-on older than the app', (tester) async {
    final board = open('local-main');
    for (final (version, outdated) in [
      (null, false),
      ('1.0.0.0', true),
      ('1.1.9', true),
      ('1.2.0.0', true),
      ('1.3.0.0', false),
      ('1.3', false),
      ('1.10.0.0', false),
      ('2.0.0.0', false),
    ]) {
      source.peopleVersion = version;
      await board.refresh();
      expect(board.isOutdated, outdated, reason: '$version');
      expect(board.keepsLooks, version != '1.0.0.0', reason: '$version');
    }
  });

  boardTest('scenes come from an add-on that cuts them', (tester) async {
    source.people = [const Person(id: 'a', name: 'Alex', isMe: true)];
    final board = open('local-main');
    expect(board.scenes, isNull, reason: 'nothing is known of the server yet');
    source.peopleVersion = '1.2.0.0';
    await board.refresh();
    expect(board.scenes, isNull);
    source.peopleVersion = '1.3.0.0';
    await board.refresh();
    expect(board.scenes, same(source));
  });

  boardTest('knows the title a banner is from', (tester) async {
    source.profile = const PersonProfile(
      person: Person(
        id: 'r',
        name: 'Rita',
        banner: Scene(itemId: 'e1', at: Duration(minutes: 3)),
      ),
    );
    final board = open('local-main');
    await board.profileOf('r');
    expect(board.titleOf('e1')!.title, 'Chapter 1');
    expect(board.titleOf('f1'), isNull);
    board.meet(source.titles['f1']!);
    expect(board.titleOf('f1')!.title, 'Film');
  });

  boardTest('a banner is kept with the look, and taken away again', (tester) async {
    store.rows['look-main'] = {'line': 'Hello', 'picks': 'f1'};
    final board = open('local-main');
    const scene = Scene(itemId: 'f1', at: Duration(minutes: 3), focus: 0.25);
    await board.changeLook((look) => look.copyWith(banner: () => scene));
    expect(store.rows['look-main'], {'line': 'Hello', 'picks': 'f1', 'banner': 'f1@180000@25'});
    expect((await board.look()).banner, scene);
    await board.changeLook((look) => look.copyWith(line: 'Bye'));
    expect(store.rows['look-main']!['banner'], 'f1@180000@25');
    await board.changeLook((look) => look.copyWith(banner: () => null));
    expect(store.rows['look-main'], {'line': 'Bye', 'picks': 'f1'});
  });

  boardTest('says so when the server could not be told', (tester) async {
    store = MemoryViewerStore(broken: true);
    await expectLater(open('local-main').setPublic(false), throwsStateError);
  });
}
