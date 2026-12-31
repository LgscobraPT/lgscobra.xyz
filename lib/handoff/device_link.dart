import '../profiles/viewer_history.dart';
import '../utils/base_notifier.dart';

/// Reaches the other devices that are signed in to the same account, through
/// its server.
abstract interface class DeviceLink implements ViewerStore {
  /// The id this device goes by on the server.
  String get ownDeviceId;

  /// The account's other devices with this app open, by their id.
  Future<Set<String>> otherDevices();

  /// Hands [note] to the account's other devices, or to [only] one of them,
  /// and returns how many of them the server knew. It arrives there as an
  /// event of [DeviceNotes].
  Future<int> tellDevices(Map<String, Object?> note, {String? only});
}

/// What the account's other devices have to say, as it arrives.
class DeviceNotes extends BaseNotifier<Map<String, dynamic>> {
  static final DeviceNotes _instance = DeviceNotes._internal();

  factory DeviceNotes() => _instance;

  DeviceNotes._internal();
}
