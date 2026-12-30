import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../media/media_role.dart';

/// When the pause screen is up, and whom it shows.
///
/// It opens a moment after a pause, so pausing itself stays as quick as it was
/// and a quick pause and play never flickers. Once closed by hand it stays
/// away until the next pause.
class PauseScreenController extends ChangeNotifier {
  static const Duration delay = Duration(milliseconds: 450);

  /// How far the picture has stepped aside, 0 to 1. Zero where it stays.
  final ValueNotifier<double> aside = ValueNotifier(0);

  Timer? _timer;
  bool _paused = false;
  bool _allowed = false;
  bool _waited = false;
  bool _dismissed = false;
  bool _wasOpen = false;
  List<MediaRole> _cast = const [];
  List<String> _directors = const [];
  MediaRole? _person;
  VoidCallback? _focusPanel;

  bool get isAside => aside.value > 0;

  bool get isOpen => _paused && _allowed && _waited && !_dismissed && _cast.isNotEmpty;

  /// Whether a pause is on, open or not yet.
  bool get isPaused => _paused;

  List<MediaRole> get cast => _cast;

  /// The person whose other titles are shown, or null for the whole cast.
  MediaRole? get person => _person;

  List<String> get directors => _directors;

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
      notifyListeners();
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

  void showPerson(MediaRole person) {
    if (!isOpen || person.id == null) return;
    _person = person;
    notifyListeners();
  }

  /// Back from a person to the cast. Returns whether there was one.
  bool closePerson() {
    if (!isOpen || _person == null) return false;
    _person = null;
    notifyListeners();
    return true;
  }

  /// Hands a remote or keyboard to the cast. Returns whether it is on screen.
  bool requestFocus() {
    final focus = _focusPanel;
    if (!isOpen || focus == null) return false;
    focus();
    return true;
  }

  // ignore: use_setters_to_change_properties
  void attachPanel(VoidCallback focus) => _focusPanel = focus;

  void detachPanel(VoidCallback focus) {
    if (_focusPanel == focus) _focusPanel = null;
  }

  void _update() {
    if (isOpen == _wasOpen) return;
    _wasOpen = isOpen;
    if (!_wasOpen) _person = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    aside.dispose();
    super.dispose();
  }
}
