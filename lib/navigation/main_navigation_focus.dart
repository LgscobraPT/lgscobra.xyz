/// What the shell asks of its navigation, whichever form it takes: the side
/// rail on TV, the top bar on desktop.
abstract interface class MainNavigationFocus {
  String? get lastFocusedKey;
  void focusActiveItem({String? targetKey});
  void focusHomeItem();
  void reloadLibraries();
}
