import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../media/media_role.dart';

/// The parts of the pause screen that a remote or keyboard can stand on, from
/// the player's buttons upwards.
enum PauseSpot { scenes, cast, time }

/// When the pause screen is up, and what of it.
///
/// It opens a moment after a pause, so pausing itself stays as quick as it was
/// and a quick pause and play never flickers. Once closed by hand it stays
/// away until the next pause.
class PauseScreenController extends ChangeNotifier {
  static const Duration delay = Duration(milliseconds: 140);

  /// Closer than this to where the viewer was, there is nothing to go back to.
  static const Duration _there = Duration(seconds: 10);

  /// How much of the bottom edge it takes on top of the player's buttons, in
  /// logical pixels.
  final ValueNotifier<double> covered = ValueNotifier(0);

  /// From left to right, where they share one line.
  static const List<PauseSpot> _line = [PauseSpot.cast, PauseSpot.scenes, PauseSpot.time];

  final Map<PauseSpot, bool Function()> _spots = {};
  Timer? _timer;
  bool _paused = false;
  bool _allowed = false;
  bool _waited = false;
  bool _dismissed = false;
  bool _wasOpen = false;
  bool _wasComing = false;
  bool _castShown = false;
  List<MediaRole> _cast = const [];
  List<String> _directors = const [];
  MediaRole? _person;
  VoidCallback? _focusPanel;
  bool _panelAwaited = false;
  Duration? _cameFrom;

  /// Whether the film has left [_cameFrom] already: a jump takes a moment.
  bool _hasLeft = false;

  bool get isOpen => isComing && _waited;

  /// Open, or about to be.
  bool get isComing => _paused && _allowed && !_dismissed;

  List<MediaRole> get cast => _cast;

  List<String> get directors => _directors;

  /// Whether everybody in the film is listed, instead of the scenes.
  bool get castShown => isOpen && _castShown && _cast.isNotEmpty;

  /// The person whose other titles are shown, or null for the whole cast.
  MediaRole? get person => _person;

  /// Where the viewer was before going back to an earlier scene. Null once the
  /// film is there again.
  Duration? get cameFrom => _cameFrom;

  void setCast(List<MediaRole> cast, {List<String> directors = const []}) {
    if (listEquals(_cast, cast) && listEquals(_directors, directors)) return;
    _cast = cast;
    _directors = directors;
    _person = null;
    notifyListeners();
    _update();
  }

  /// Another film or episode is on.
  void forget() {
    _cameFrom = null;
    setCast(const []);
  }

  /// [paused] is a pause somebody asked for; [allowed] is false while something
  /// else needs the picture. [position] is where the film stands.
  void sync({required bool paused, required bool allowed, Duration position = Duration.zero}) {
    _allowed = allowed;
    if (_cameFrom case final place?) {
      final there = position >= place - _there;
      if (there && _hasLeft) _cameFrom = null;
      if (!there) _hasLeft = true;
    }
    if (paused != _paused) {
      _paused = paused;
      _dismissed = false;
      _waited = false;
      _timer?.cancel();
      if (paused) {
        _timer = Timer(delay, () {
          _waited = true;
          _update();
        });
      }
    }
    _update();
  }

  /// The viewer goes from [position] to [scene]. With that the pause is over:
  /// everything goes now, and not only once the film is there. The furthest
  /// place counts: looking for a scene can take more than one try.
  void leaveFor(Duration scene, {required Duration position}) {
    final place = _cameFrom;
    if (scene >= position) {
      _cameFrom = null;
    } else if (place == null || place < position) {
      _cameFrom = position - scene > _there ? position : null;
      _hasLeft = false;
    }
    dismiss();
  }

  /// Closes it for the rest of this pause. Returns whether it was open.
  bool dismiss() {
    if (!isOpen) return false;
    _dismissed = true;
    _update();
    return true;
  }

  /// With [focus] a remote or keyboard goes on in the list, once that is there.
  void showCast({bool focus = false}) {
    if (!isOpen || _castShown || _cast.isEmpty) return;
    _castShown = true;
    _panelAwaited = focus;
    notifyListeners();
  }

  /// Whether the list, there now, was asked for with a remote or keyboard.
  /// Tells it once.
  bool takePanelFocus() {
    final awaited = _panelAwaited && castShown;
    _panelAwaited = false;
    return awaited;
  }

  void showPerson(MediaRole person) {
    if (!castShown || person.id == null) return;
    _person = person;
    notifyListeners();
  }

  /// From a person to the cast, and from there to the scenes. Returns whether
  /// there was anything to go back from.
  bool goBack() {
    if (!castShown) return false;
    if (_person != null) {
      _person = null;
    } else {
      _castShown = false;
    }
    notifyListeners();
    return true;
  }

  /// Hands a remote or keyboard to the pause screen, coming from the player's
  /// buttons. Returns whether it is on screen.
  bool requestFocus() {
    if (!isOpen) return false;
    if (castShown) {
      final focus = _focusPanel;
      focus?.call();
      return focus != null;
    }
    return PauseSpot.values.any(focusSpot);
  }

  /// Whether [spot] is on screen and took the focus.
  bool focusSpot(PauseSpot spot) => isOpen && !castShown && (_spots[spot]?.call() ?? false);

  /// The next spot further up. Returns whether there is one.
  bool focusAbove(PauseSpot spot) => PauseSpot.values.skip(spot.index + 1).any(focusSpot);

  /// The next spot further down; below the last one are the player's buttons.
  bool focusBelow(PauseSpot spot) => PauseSpot.values.take(spot.index).toList().reversed.any(focusSpot);

  /// The next spot at its left or right. Returns whether there is one.
  bool focusLeftOf(PauseSpot spot) => _line.take(_line.indexOf(spot)).toList().reversed.any(focusSpot);

  bool focusRightOf(PauseSpot spot) => _line.skip(_line.indexOf(spot) + 1).any(focusSpot);

  void attachSpot(PauseSpot spot, bool Function() focus) => _spots[spot] = focus;

  void detachSpot(PauseSpot spot, bool Function() focus) {
    if (_spots[spot] == focus) _spots.remove(spot);
  }

  // ignore: use_setters_to_change_properties
  void attachPanel(VoidCallback focus) => _focusPanel = focus;

  void detachPanel(VoidCallback focus) {
    if (_focusPanel == focus) _focusPanel = null;
  }

  void _update() {
    if (isOpen == _wasOpen && isComing == _wasComing) return;
    _wasOpen = isOpen;
    _wasComing = isComing;
    if (!_wasOpen) {
      _castShown = false;
      _person = null;
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    covered.dispose();
    super.dispose();
  }
}
