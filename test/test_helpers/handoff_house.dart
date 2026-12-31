import 'dart:async';
import 'dart:convert';

import 'package:plezy/handoff/device_link.dart';
import 'package:plezy/handoff/handoff_desk.dart';
import 'package:plezy/handoff/spot.dart';
import 'package:plezy/services/storage_service.dart';

import 'viewer_store.dart';

/// One account with several devices around the same server.
class HandoffHouse {
  final store = MemoryViewerStore();
  final Map<String, HouseDevice> devices = {};
  DateTime now = DateTime.fromMillisecondsSinceEpoch(1_800_000_000_000);

  Future<HouseDevice> add(String id, SpotDeviceKind kind, {String profileId = 'viewer-1', bool socket = true}) async {
    final device = devices[id] = HouseDevice._(this, id, socket: socket);
    device.desk = HandoffDesk(
      profileId: profileId,
      prefs: (await StorageService.getInstance()).prefs,
      link: () => device.online ? device : null,
      playing: device.player,
      isOn: () => device.isOn,
      deviceKind: () => kind,
      notes: device._notes.stream,
      clock: () => now.add(device.clockIsOff),
    );
    return device;
  }
}

class HouseDevice implements DeviceLink {
  HouseDevice._(this.house, this.ownDeviceId, {required this.socket});

  final HandoffHouse house;
  @override
  final String ownDeviceId;

  /// Whether notes get through to it.
  final bool socket;
  final player = HousePlayer();
  late final HandoffDesk desk;
  bool isOn = true;

  /// The app is open and reaches the server.
  bool online = true;
  Duration clockIsOff = Duration.zero;
  final heard = <Map<String, dynamic>>[];
  // ignore: close_sinks
  final _notes = StreamController<Map<String, dynamic>>.broadcast();

  /// Reports as the player does, with the player itself in the same state.
  void plays(
    String itemId,
    Duration position, {
    SpotState state = SpotState.playing,
    Duration duration = const Duration(minutes: 100),
    bool leaving = false,
  }) {
    player
      ..isOpen = !leaving
      ..position = leaving ? null : position;
    player.onLeave = () => desk.report(
      itemId: itemId,
      state: SpotState.stopped,
      position: player.position ?? position,
      duration: duration,
      leaving: true,
    );
    desk.report(itemId: itemId, state: state, position: position, duration: duration, leaving: leaving);
  }

  void stops(String itemId, Duration position) => plays(itemId, position, state: SpotState.stopped, leaving: true);

  @override
  Future<Set<String>> otherDevices() async => {
    for (final device in house.devices.values)
      if (device != this && device.online) device.ownDeviceId,
  };

  @override
  Future<int> tellDevices(Map<String, Object?> note, {String? only}) async {
    final sent = jsonEncode(note);
    var reached = 0;
    for (final device in house.devices.values) {
      if (device == this || !device.online || (only != null && device.ownDeviceId != only)) continue;
      reached++;
      if (!device.socket) continue;
      final note = jsonDecode(sent) as Map<String, dynamic>;
      device.heard.add(note);
      device._notes.add(note);
    }
    return reached;
  }

  @override
  Future<Map<String, String>> readViewerRow(String rowId) => house.store.readViewerRow(rowId);

  @override
  Future<void> writeViewerRow(String rowId, Map<String, String> values) => house.store.writeViewerRow(rowId, values);
}

class HousePlayer implements PlayingHere {
  @override
  bool isOpen = false;
  @override
  Duration? position;
  void Function()? onLeave;
  int left = 0;

  @override
  Future<bool> leave() async {
    left++;
    onLeave?.call();
    isOpen = false;
    position = null;
    return true;
  }
}
