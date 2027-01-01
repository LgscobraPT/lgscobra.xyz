import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../services/device_performance.dart';
import '../services/settings_service.dart';
import '../swipe/film_light.dart';
import '../utils/platform_detector.dart';
import 'title_look.dart';
import 'title_looks.dart';
import 'title_mood.dart';

/// Gives the page of a title the look of that title: everything below takes
/// its colours from there, without knowing.
///
/// The page says which title it is with [TitleLookScopeState.describe] as soon
/// as it knows, and again when it knows more. Until the colours are read, and
/// for a title without pictures, it looks like the rest of the app.
class TitleLookScope extends StatefulWidget {
  const TitleLookScope({super.key, required this.child});

  final Widget child;

  /// The scope a page stands in; null for a page shown without one.
  static TitleLookScopeState? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_ScopeMarker>()?.state;

  @override
  State<TitleLookScope> createState() => TitleLookScopeState();
}

class TitleLookScopeState extends State<TitleLookScope> {
  static const _turning = Duration(milliseconds: 800);

  TitleColours? _colours;
  LightField? _newLight;
  String? _key;
  TitleKind? _kind;

  final ValueNotifier<TitleLook?> _look = ValueNotifier(null);
  final ValueNotifier<LightField?> _light = ValueNotifier(null);
  ValueListenable<bool>? _isOn;

  ThemeData? _base, _dressed;
  TitleLook? _dressedIn;

  /// Whether the page came with its look: then there is nothing to turn from.
  bool _isReady = false;

  /// How the title looks; null while that is not known, or not wanted.
  ValueListenable<TitleLook?> get look => _look;

  /// The light of the picture the page shows right now.
  ValueListenable<LightField?> get light => _light;

  @override
  void initState() {
    super.initState();
    _isOn = SettingsService.instanceOrNull?.listenable(SettingsService.titleLooks)?..addListener(_refresh);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final base = Theme.of(context);
    if (!identical(base, _base)) {
      _base = base;
      _dressedIn = null;
    }
  }

  @override
  void dispose() {
    _isOn?.removeListener(_refresh);
    _look.dispose();
    _light.dispose();
    super.dispose();
  }

  /// Says which title the page is of. [key] stands for its pictures: the same
  /// ones are read once. [still] is the big picture of the page. [kind] is null
  /// while it is not certain: letters that change in front of one's eyes are
  /// worse than letters that come a moment later.
  void describe({
    required String key,
    required ImageProvider? still,
    required ImageProvider? poster,
    required TitleKind? kind,
  }) {
    if (kind != null) TitleLooks.rememberKind(key, kind);
    _kind = kind ?? TitleLooks.kindOf(key) ?? _kind;
    if (key != _key && (still != null || poster != null)) {
      _key = key;
      if (TitleLooks.knownOf(key) case final known?) {
        _isReady = _colours == null;
        _take(known);
      } else if (_isOn?.value ?? false) {
        unawaited(_read(key, still, poster));
      }
    }
    _refresh();
  }

  Future<void> _read(String key, ImageProvider? still, ImageProvider? poster) async {
    final colours = await TitleLooks.read(key, still: still, poster: poster);
    if (!mounted || key != _key || colours == null) return;
    _take(colours);
    _refresh();
  }

  void _take(TitleColours colours) {
    _colours = colours;
    _newLight = colours.light;
  }

  /// The page shows another picture of the title now: [still]. Its light
  /// changes with it; the colours of the page stay.
  Future<void> shine(ImageProvider still) async {
    if (_look.value == null) return;
    final light = await TitleLooks.lightOfStill(still);
    if (mounted && light != null) _light.value = light;
  }

  void _refresh() {
    // A page says who it is while it is being built, and the scope stands above
    // it.
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _refresh();
      });
      return;
    }
    if (_newLight case final light?) {
      _newLight = null;
      _light.value = light;
    }
    final colours = _colours, kind = _kind;
    final look = colours == null || kind == null || !(_isOn?.value ?? false)
        ? null
        : TitleLook(
            tones: colours.tones,
            light: colours.light,
            mood: TitleMood.of(kind.genres, isAnime: kind.isAnime, tones: colours.tones),
            lettering: kind.isAnime ? TitleMood.anime : null,
          );
    if (look == _look.value) return;
    setState(() => _look.value = look);
  }

  ThemeData _themeOver(ThemeData base) {
    final look = _look.value;
    if (look == null) return base;
    if (look != _dressedIn) {
      // [base] has its texts filled in already, and only then do the two have
      // a way from one to the other.
      final theme = look.themeOver(base);
      final script = Localizations.of<MaterialLocalizations>(context, MaterialLocalizations)?.scriptCategory;
      _dressed = ThemeData.localize(theme, theme.typography.geometryThemeFor(script ?? ScriptCategory.englishLike));
      _dressedIn = look;
    }
    return _dressed!;
  }

  @override
  Widget build(BuildContext context) {
    // A page on a TV has hundreds of things that take colours: it turns at
    // once, behind the fade it opens with.
    final atOnce =
        _isReady || PlatformDetector.isTV() || DevicePerformance.isReduced || MediaQuery.disableAnimationsOf(context);
    return _ScopeMarker(
      state: this,
      child: AnimatedTheme(
        data: _themeOver(Theme.of(context)),
        duration: atOnce ? Duration.zero : _turning,
        curve: Curves.easeInOutCubic,
        child: widget.child,
      ),
    );
  }
}

class _ScopeMarker extends InheritedWidget {
  const _ScopeMarker({required this.state, required super.child});

  final TitleLookScopeState state;

  @override
  bool updateShouldNotify(_ScopeMarker oldWidget) => oldWidget.state != state;
}
