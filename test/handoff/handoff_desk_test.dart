import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/handoff/handoff_desk.dart';
import 'package:plezy/handoff/spot.dart';

import '../test_helpers/handoff_house.dart';
import '../test_helpers/prefs.dart';

void main() {
  setUp(resetSharedPreferencesForTest);

  const minute = Duration(minutes: 1);
  late HandoffHouse home;
  setUp(() => home = HandoffHouse());
  tearDown(() {
    for (final device in home.devices.values) {
      device.desk.dispose();
    }
  });

  Future<void> settle() async {
    for (var i = 0; i < 5; i++) {
      await pumpEventQueue();
      await HandoffDesk.settle();
    }
  }

  Future<(HouseDevice pc, HouseDevice phone)> pcAndPhone({bool socket = true}) async => (
    await home.add('pc', SpotDeviceKind.pc, socket: socket),
    await home.add('phone', SpotDeviceKind.phone, socket: socket),
  );

  test('a film stopped on the PC is offered on the open phone, at the same moment', () async {
    final (pc, phone) = await pcAndPhone();
    pc.plays('film', minute * 20);
    await settle();
    expect(phone.desk.offer, isNull, reason: 'a film that starts elsewhere disturbs nobody');

    const left = Duration(minutes: 23, seconds: 41, milliseconds: 380);
    home.now = home.now.add(minute * 3 + const Duration(seconds: 41));
    pc.stops('film', left);
    await settle();
    final offer = phone.desk.offer!;
    expect(offer.spot.device.kind, SpotDeviceKind.pc);
    expect(offer.spot.isStopped, isTrue);
    expect(await phone.desk.take(offer), left);
    expect(phone.desk.offer, isNull);
    expect(pc.desk.offer, isNull);
  });

  test('a phone opened later finds it too, without having heard of it', () async {
    final (pc, phone) = await pcAndPhone();
    phone.online = false;
    pc.plays('film', minute * 20);
    pc.stops('film', minute * 21);
    await settle();
    pc.online = false;
    phone.online = true;

    home.now = home.now.add(const Duration(hours: 2));
    await phone.desk.look();
    expect(phone.desk.offer?.spot.position, minute * 21);

    phone.desk.dismiss();
    await phone.desk.look();
    expect(phone.desk.offer, isNull, reason: 'a no is a no');
  });

  test('a day later it is no longer offered', () async {
    final (pc, phone) = await pcAndPhone();
    phone.online = false;
    pc.plays('film', minute * 20);
    pc.stops('film', minute * 21);
    await settle();
    phone.online = true;
    home.now = home.now.add(const Duration(hours: 24));
    await phone.desk.look();
    expect(phone.desk.offer, isNull);
  });

  test('neither the start nor the credits of a film are worth carrying on', () async {
    final (pc, phone) = await pcAndPhone();
    pc.plays('film', const Duration(seconds: 30));
    pc.stops('film', const Duration(seconds: 40));
    await settle();
    expect(phone.desk.offer, isNull);
    pc.plays('film', minute * 96);
    pc.stops('film', minute * 97);
    await settle();
    expect(phone.desk.offer, isNull);
  });

  test('taking a film that still plays stops it there, at the exact moment', () async {
    final (pc, phone) = await pcAndPhone();
    pc.plays('film', minute * 20);
    await settle();
    home.now = home.now.add(const Duration(seconds: 12));
    await phone.desk.look();
    final offer = phone.desk.offer!;
    expect(offer.spot.isPlaying, isTrue);
    expect(offer.spot.positionAt(home.now), minute * 20 + const Duration(seconds: 12));

    // The film did not run evenly, as after a pause to load.
    pc.player.position = const Duration(minutes: 20, seconds: 9, milliseconds: 250);
    expect(await phone.desk.take(offer), const Duration(minutes: 20, seconds: 9, milliseconds: 250));
    await settle();
    expect(pc.player.left, 1);
    expect(pc.player.isOpen, isFalse);
    expect(phone.desk.offer, isNull);
    expect(pc.desk.offer, isNull);

    // Once it plays on the phone, the PC says where it went, and can have it back.
    phone.plays('film', const Duration(minutes: 20, seconds: 9, milliseconds: 250));
    await settle();
    final back = pc.desk.offer!;
    expect(back.leftHere, isTrue);
    expect(back.spot.device.id, 'phone');
    phone.player.position = minute * 22;
    expect(await pc.desk.take(back), minute * 22);
    await settle();
    expect(phone.player.isOpen, isFalse);
    pc.plays('film', minute * 22);
    await settle();
    expect(phone.desk.offer?.leftHere, isTrue);
    expect(pc.player.isOpen, isTrue);
  });

  test('without notes the PC finds out by itself that the phone went on', () async {
    final (pc, phone) = await pcAndPhone(socket: false);
    pc.plays('film', minute * 20);
    await settle();
    home.now = home.now.add(const Duration(seconds: 10));
    await phone.desk.look();
    final offer = phone.desk.offer!;
    final position = await phone.desk.take(offer);
    expect(position, minute * 20 + const Duration(seconds: 10));
    home.now = home.now.add(const Duration(seconds: 1));
    phone.plays('film', position);
    await settle();
    expect(pc.player.isOpen, isTrue);

    home.now = home.now.add(const Duration(seconds: 20));
    pc.plays('film', minute * 20 + const Duration(seconds: 31));
    await settle();
    expect(pc.player.isOpen, isFalse);
    expect(pc.desk.offer?.leftHere, isTrue);
    phone.desk.dispose();
    home.devices.remove('phone');
    final tv = await home.add('tv', SpotDeviceKind.tv);
    await tv.desk.look();
    expect(tv.desk.offer?.spot.device.id, 'phone', reason: 'the PC left the row to the phone');
  });

  test('a PC that went away without a word has stopped', () async {
    final (pc, phone) = await pcAndPhone();
    pc.plays('film', minute * 20);
    await settle();
    pc.online = false;
    home.now = home.now.add(const Duration(seconds: 40));
    await phone.desk.look();
    final offer = phone.desk.offer!;
    expect(offer.spot.isStopped, isTrue);
    expect(await phone.desk.take(offer), minute * 20);
  });

  test('a change of quality does not count as a stop', () async {
    final (pc, phone) = await pcAndPhone();
    pc.plays('film', minute * 20);
    pc.plays('film', minute * 21, state: SpotState.stopped);
    await settle();
    expect(phone.desk.offer, isNull);
    pc.plays('film', minute * 21);
    await settle();
    expect(phone.desk.offer, isNull);
    expect(pc.desk.own?.isPlaying, isTrue);
    expect(home.store.rows['handoff-viewer-1']!['spot'], contains('"playing"'));
  });

  test('a jump and a pause are told at once, and a quiet film only now and then', () async {
    final (pc, phone) = await pcAndPhone();
    for (var second = 0; second <= 60; second += 10) {
      pc.plays('film', minute * 20 + Duration(seconds: second));
      await settle();
      home.now = home.now.add(const Duration(seconds: 10));
    }
    expect(phone.heard, hasLength(1));
    expect(home.store.writes, 3);
    pc.plays('film', minute * 60);
    await settle();
    expect(phone.heard, hasLength(2));
    pc.plays('film', minute * 60, state: SpotState.paused);
    await settle();
    expect(phone.heard, hasLength(3));
  });

  test('a clock that is off changes nothing for devices that talk', () async {
    final (pc, phone) = await pcAndPhone();
    pc.clockIsOff = const Duration(hours: -20);
    pc.plays('film', minute * 20);
    pc.stops('film', minute * 21);
    await settle();
    expect(phone.desk.offer?.spot.at, home.now.millisecondsSinceEpoch);
  });

  test('another profile of the account hears nothing of it', () async {
    final pc = await home.add('pc', SpotDeviceKind.pc);
    final phone = await home.add('phone', SpotDeviceKind.phone, profileId: 'viewer-2');
    pc.plays('film', minute * 20);
    pc.stops('film', minute * 21);
    await settle();
    await phone.desk.look();
    expect(phone.desk.offer, isNull);
  });

  test('a Watch Together room is kept to itself', () async {
    final (pc, phone) = await pcAndPhone();
    pc.plays('film', minute * 20);
    await settle();
    pc.desk.keepToSelf();
    await settle();
    await phone.desk.look();
    expect(phone.desk.offer, isNull);
  });

  test('turned off, it neither tells nor offers', () async {
    final (pc, phone) = await pcAndPhone();
    pc.isOn = false;
    pc.plays('film', minute * 20);
    pc.stops('film', minute * 21);
    await settle();
    expect(home.store.writes, 0);
    pc.isOn = true;
    phone.isOn = false;
    pc.plays('film', minute * 20);
    pc.stops('film', minute * 21);
    await settle();
    await phone.desk.look();
    expect(phone.desk.offer, isNull);
  });

  test('whoever starts something else is not asked again', () async {
    final (pc, phone) = await pcAndPhone();
    pc.plays('film', minute * 20);
    pc.stops('film', minute * 21);
    await settle();
    expect(phone.desk.offer, isNotNull);
    phone.plays('other', Duration.zero);
    await settle();
    expect(phone.desk.offer, isNull);
  });
}
