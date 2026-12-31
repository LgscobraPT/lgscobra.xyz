import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../mixins/disposable_change_notifier_mixin.dart';
import '../profiles/viewer_history.dart';
import '../utils/app_logger.dart';
import 'device_link.dart';
import 'spot.dart';

/// What plays on this device, as far as handing it over needs to know.
abstract interface class PlayingHere {
  bool get isOpen;

  /// Where the picture is right now. Null when that is not known.
  Duration? get position;

  /// Stops and leaves the player. False when it could not.
  Future<bool> leave();
}

/// A title of another device that this one can go on with.
@immutable
class HandoffOffer {
  const HandoffOffer(this.spot, {this.leftHere = false});

  final Spot spot;

  /// It was on here until that device took it, and can come back.
  final bool leftHere;
}

/// Lets one profile stop on one device and go on, from the same moment, on
/// another.
///
/// Where a device is goes two ways. A row on the server ([ViewerStore]) keeps
/// the latest, for a device that is opened later. A note to the devices that
/// have the app open right now ([DeviceLink.tellDevices]) makes it known at
/// once, and lets the one that goes on ask for the exact moment and have the
/// other one stop. Without notes, as behind a proxy that lets no socket
/// through, the row does for both, only later.
class HandoffDesk extends ChangeNotifier with DisposableChangeNotifierMixin {
  HandoffDesk({
    required this.profileId,
    required this._prefs,
    required this._link,
    required this._playing,
    required this._isOn,
    required this._deviceKind,
    Stream<Map<String, dynamic>>? notes,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    _notes = (notes ?? DeviceNotes().stream).listen(_hear);
  }

  final String profileId;
  final SharedPreferencesWithCache _prefs;
  final DeviceLink? Function() _link;
  final PlayingHere _playing;
  final bool Function() _isOn;
  final SpotDeviceKind Function() _deviceKind;
  final DateTime Function() _clock;
  late final StreamSubscription<Map<String, dynamic>> _notes;

  static const _prefsPrefix = 'handoff_seen_';
  static const _rowKey = 'spot';

  /// Offered for this long. After that "Continue watching" is the place.
  static const _keepFor = Duration(hours: 12);

  /// A stop in the middle can be a change of quality or version, which opens
  /// the title again right away.
  static const _untilStopCounts = Duration(seconds: 5);

  /// How long to wait for the other device to say where it was.
  static const _answerWithin = Duration(milliseconds: 2500);

  /// Going on elsewhere shows a player within this time.
  static const _untilPlaying = Duration(minutes: 2);

  /// Further from where it should be by now than this, someone jumped.
  static const _jump = Duration(seconds: 4);

  /// The profile made at sign-in has another id on every device.
  String get _profile => ViewerHistory.isViewer(profileId) ? profileId : 'main';
  String get _rowId => 'handoff-$_profile';

  int get _now => _clock().millisecondsSinceEpoch;

  @override
  void dispose() {
    unawaited(_notes.cancel());
    // The profile is left with the player still open.
    if (_stopCounts case final timer? when timer.isActive) {
      timer.cancel();
      _send(_own, tell: true);
    }
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // What plays here

  Spot? _own;
  Timer? _stopCounts;

  /// The player here is on its way out, because another device goes on.
  bool _leaving = false;

  /// What was given to another device, until that one plays it.
  Spot? _given;

  /// The last title taken from another device, until it plays here.
  ({Spot spot, int at})? _taken;

  Spot? get own => _own;

  /// Follows the player. [leaving]: with this stop the player closes, so no
  /// other is about to open in its place.
  void report({
    required String itemId,
    required SpotState state,
    required Duration position,
    required Duration duration,
    double rate = 1,
    bool leaving = false,
  }) {
    if (_leaving) return;
    final link = _link();
    if (link == null || !_isOn()) return;
    final before = _own;
    final goesOn = before != null && before.itemId == itemId && (!before.isStopped || _stopCounts != null);
    // Nothing of it was told, so nothing has ended.
    if (!goesOn && state == SpotState.stopped) return;

    final taken = _taken;
    final spot = Spot(
      itemId: itemId,
      position: position,
      duration: duration,
      state: state,
      at: _now,
      began: goesOn ? before.began : _now,
      device: SpotDevice(id: link.ownDeviceId, kind: _deviceKind()),
      rate: rate,
      takenFrom: goesOn
          ? before.takenFrom
          : taken != null && taken.spot.itemId == itemId && _now - taken.at < _untilPlaying.inMilliseconds
          ? taken.spot.device.id
          : null,
    );
    if (!goesOn) {
      _taken = _given = null;
      // Whoever starts something here has decided.
      dismiss();
    }
    _stopCounts?.cancel();
    _stopCounts = null;
    _own = spot;

    if (spot.isStopped && !leaving) {
      _stopCounts = Timer(_untilStopCounts, () {
        _stopCounts = null;
        _send(spot, tell: true);
      });
      return;
    }
    final last = _lastSent;
    final changed =
        last == null ||
        !spot.isSameViewingAs(last) ||
        spot.state != last.state ||
        (position - _expected(last)).abs() > _jump;
    if (changed) {
      _send(spot, tell: true);
    } else if (spot.at - last.at >= (spot.isPlaying ? Spot.whilePlaying : Spot.whilePaused).inMilliseconds - 1000) {
      _send(spot, tell: false);
    }
  }

  Duration _expected(Spot last) =>
      last.isPlaying ? last.position + Duration(milliseconds: _now - last.at) * last.rate : last.position;

  /// What plays here now is not for one device alone, as in a Watch Together
  /// room. What was told of it before is taken back.
  void keepToSelf() {
    _stopCounts?.cancel();
    _stopCounts = null;
    if (_own == null) return;
    _own = null;
    if (_lastSent case final last? when !last.isStopped) _send(null, tell: false);
  }

  Spot? _lastSent;
  ({Spot? spot, bool tell})? _next;
  bool _sending = false;

  /// Sends of any desk that are still under way.
  static final Set<Future<void>> _underWay = {};

  /// Waits for what is on its way to the server, as before the app closes.
  static Future<void> settle() => Future.wait(_underWay.toList());

  void _send(Spot? spot, {required bool tell}) {
    _lastSent = spot;
    // Only the latest matters, but a change that waits still has to be told.
    _next = (spot: spot, tell: tell || (_next?.tell ?? false));
    if (_sending) return;
    _sending = true;
    late final Future<void> run;
    run = _drain().whenComplete(() {
      _sending = false;
      _underWay.remove(run);
    });
    _underWay.add(run);
  }

  Future<void> _drain() async {
    while (_next != null) {
      final (:spot, :tell) = _next!;
      _next = null;
      final link = _link();
      if (link == null) return;
      try {
        // A sign of life is also the moment to notice, without notes, that
        // another device has gone on with it.
        if (spot != null && !tell && _noticeTaken(await _readRow(link))) return;
        await Future.wait([
          link.writeViewerRow(_rowId, {_rowKey: spot?.encode() ?? ''}),
          if (spot != null && tell) link.tellDevices(_note('at', {'spot': spot.toJson()})),
        ]);
      } catch (error) {
        appLogger.d('Other devices not told what plays here', error: error);
      }
    }
  }

  Future<Spot?> _readRow(DeviceLink link) async => Spot.decode((await link.readViewerRow(_rowId))[_rowKey]);

  Map<String, Object?> _note(String what, Map<String, Object?> more) => {
    'what': what,
    'profile': _profile,
    'by': _link()?.ownDeviceId,
    ...more,
  };

  // ---------------------------------------------------------------------------
  // What plays elsewhere

  HandoffOffer? _offer;

  /// The title to go on with here, if there is one.
  HandoffOffer? get offer => _offer;

  void _setOffer(HandoffOffer? offer) {
    if (identical(offer, _offer)) return;
    _offer = offer;
    safeNotifyListeners();
  }

  /// Asks the server where the other devices are: when the app opens, and each
  /// time it comes back to the front. False when the server did not answer.
  Future<bool> look() async {
    final link = _link();
    if (link == null || !_isOn()) return true;
    try {
      var spot = await _readRow(link);
      if (isDisposed || spot == null || spot.device.id == link.ownDeviceId) return true;
      if (_noticeTaken(spot)) return true;
      if (!spot.isStopped) {
        final silent = spot.age(_clock()) > (spot.isPlaying ? Spot.whilePlaying * 3 : Spot.whilePaused * 2);
        if (silent || !(await link.otherDevices()).contains(spot.device.id)) {
          // Gone without a word, as when its battery ran out.
          spot = spot.copyWith(state: SpotState.stopped);
        }
        if (isDisposed) return true;
      }
      _consider(spot);
      return true;
    } catch (error) {
      appLogger.d('Could not ask what plays on other devices', error: error);
      return false;
    }
  }

  /// [asItHappens]: the other device says so this very moment.
  void _consider(Spot spot, {bool asItHappens = false}) {
    final current = _offer;
    if (current != null && spot.isSameViewingAs(current.spot)) {
      // It stopped only to open again.
      final wentOn = current.spot.isStopped && !spot.isStopped && !current.leftHere;
      _setOffer(wentOn || !spot.isUnderWay ? null : HandoffOffer(spot, leftHere: current.leftHere));
      return;
    }
    if (_playing.isOpen || !spot.isUnderWay || _isSeen(spot)) return;
    if (spot.age(_clock()) > _keepFor) return;
    // Something starting elsewhere is no reason to disturb whoever is here.
    if (asItHappens && !spot.isStopped) return;
    _setOffer(HandoffOffer(spot));
  }

  String _mark(Spot spot) => [spot.device.id, spot.itemId, spot.began, spot.isStopped ? 'stopped' : 'on'].join('/');

  bool _isSeen(Spot spot) => _prefs.getString('$_prefsPrefix$profileId') == _mark(spot);

  /// The offer was turned down or let go. It does not come back, except once
  /// more when what was still playing there has stopped.
  void dismiss() {
    if (_offer case final offer?) {
      unawaited(_prefs.setString('$_prefsPrefix$profileId', _mark(offer.spot)));
    }
    _setOffer(null);
  }

  ({Spot spot, Completer<Duration> answer})? _asked;

  /// Goes on here with [offer]: has the other device stop, and returns the
  /// moment to start at.
  Future<Duration> take(HandoffOffer offer) async {
    final spot = offer.spot;
    var position = spot.positionAt(_clock());
    if (!spot.isStopped) {
      final answer = Completer<Duration>();
      _asked = (spot: spot, answer: answer);
      try {
        final reached = await _link()
            ?.tellDevices(_note('take', {'spot': spot.toJson()}), only: spot.device.id)
            .timeout(_answerWithin);
        if ((reached ?? 0) > 0) position = await answer.future.timeout(_answerWithin);
      } catch (error) {
        appLogger.d('The other device did not say where it was', error: error);
        position = spot.positionAt(_clock());
      } finally {
        _asked = null;
      }
    }
    _taken = (spot: spot, at: _now);
    // Whatever comes of it, it was answered.
    if (identical(_offer?.spot, spot) || (_offer?.spot.isSameViewingAs(spot) ?? false)) dismiss();
    return position;
  }

  void _hear(Map<String, dynamic> note) {
    if (isDisposed || note['profile'] != _profile || !_isOn()) return;
    final spot = Spot.fromJson(note['spot']);
    final sender = note['by'];
    if (spot == null || sender is! String || sender == _link()?.ownDeviceId) return;
    switch (note['what']) {
      case 'at':
        // It is now, whatever the clock over there says.
        final now = spot.copyWith(at: _now);
        if (_noticeTaken(now)) return;
        if (_given case final given? when now.takenFrom == given.device.id && now.itemId == given.itemId) {
          _sayWhereItWent(now);
        } else {
          _consider(now, asItHappens: true);
        }
      case 'take':
        unawaited(_give(spot, to: sender));
      case 'gave':
        final asked = _asked;
        if (asked != null && spot.isSameViewingAs(asked.spot) && !asked.answer.isCompleted) {
          asked.answer.complete(spot.position);
        }
    }
  }

  /// Another device wants to go on with [wanted].
  Future<void> _give(Spot wanted, {required String to}) async {
    final own = _own;
    if (own == null || !own.isSameViewingAs(wanted)) return;
    final position = own.isStopped ? own.position : _playing.position ?? own.positionAt(_clock());
    final given = _given = own.copyWith(position: position, state: SpotState.stopped, at: _now);
    final leaving = own.isStopped ? null : _leaveHere();
    try {
      await _link()?.tellDevices(_note('gave', {'spot': given.toJson()}), only: to);
    } catch (error) {
      appLogger.d('Could not say where it was', error: error);
    }
    await leaving;
  }

  /// Whether [spot] goes on with what plays here, in which case it stops here.
  bool _noticeTaken(Spot? spot) {
    final own = _own;
    if (spot == null || own == null || own.isStopped) return false;
    if (spot.takenFrom != own.device.id || spot.itemId != own.itemId || spot.began <= own.began) return false;
    unawaited(_leaveHere().then((_) => _sayWhereItWent(spot)));
    return true;
  }

  Future<void> _leaveHere() async {
    if (_leaving) return;
    _leaving = true;
    _stopCounts?.cancel();
    _stopCounts = null;
    // What waits to be sent would hide the device that goes on.
    _next = null;
    _own = _own?.copyWith(state: SpotState.stopped);
    try {
      if (!await _playing.leave()) appLogger.w('The player stays open, though another device goes on');
    } finally {
      _leaving = false;
    }
  }

  void _sayWhereItWent(Spot spot) {
    _given = null;
    if (isDisposed || spot.isStopped || _playing.isOpen) return;
    _setOffer(HandoffOffer(spot, leftHere: true));
  }

  static Future<void> forget(SharedPreferencesWithCache prefs, String profileId) =>
      prefs.remove('$_prefsPrefix$profileId');

  /// Drops what is kept on this device, as on signing out.
  static Future<void> forgetAll(SharedPreferencesWithCache prefs) async {
    for (final key in prefs.keys.where((key) => key.startsWith(_prefsPrefix)).toList()) {
      await prefs.remove(key);
    }
  }
}
