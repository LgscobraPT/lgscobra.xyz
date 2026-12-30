import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../media/media_role.dart';

/// The parts of the pause screen that a remote or keyboard can stand on, the
/// first one for who comes from the player's buttons.
enum PauseSpot { cast, time }

/// When the pause screen is up, and what of it.
///
/// It opens a moment after a pause, so pausing itself stays as quick as it was
/// and a quick pause and play never flickers. Once closed by hand it stays
/// away until the next pause.
class PauseScreenController extends ChangeNotifier {
  static const Duration delay = Duration(milliseconds: 140);

  /// How far up from the bottom edge the time reaches, in logical pixels.
  /// Subtitles and the skip button stay above it.
  final ValueNotifier<double> covered = ValueNotifier(0);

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

  bool get isOpen => isComing && _waited;

  /// Open, or about to be.
  bool get isComing => _paused && _allowed && !_dismissed;

  List<MediaRole> get cast => _cast;

  List<String> get directors => _directors;

  /// Whether everybody in the film is listed, instead of the time.
  bool get castShown => isOpen && _castShown && _cast.isNotEmpty;

  /// The person whose other titles are shown, or null for the whole cast.
  MediaRole? get person => _person;

  void setCast(List<MediaRole> cast, {List<String> directors = const []}) {
    if (listEquals(_cast, cast) && listEquals(_directors, directors)) return;
    _cast = cast;
    _directors = directors;
    _person = null;
    notifyListeners();
    _update();
  }

  /// [paused] is a pause somebody asked for; [allowed] is false while something
  /// else needs the picture.
  void sync({required bool paused, required bool allowed}) {
    _allowed = allowed;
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

  /// From a person to the cast, and from there to the time. Returns whether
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
