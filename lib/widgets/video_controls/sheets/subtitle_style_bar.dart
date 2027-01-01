import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../focus/input_mode_tracker.dart';
import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../../mpv/mpv.dart';
import '../../../services/settings_service.dart';
import '../../../services/subtitle_look.dart';
import '../../../services/subtitle_scale.dart';
import '../../../theme/mono_tokens.dart';
import '../../app_icon.dart';
import '../../growing_card.dart';
import '../../horizontal_scroll_with_arrows.dart';
import '../../overlay_sheet.dart';
import '../../settings_builder.dart';
import '../../subtitle_sample.dart';
import '../../subtitle_style_gallery.dart';

/// Opens the gallery of subtitle styles at the top of the screen, which leaves
/// the subtitles of the film in sight: they take each style that is pointed
/// at, and keep the one that is pressed.
///
/// With [styled], the subtitles on show bring a look of their own.
/// [onOpenChanged] is told when the gallery opens and when it is gone.
void showSubtitleStyleBar(
  BuildContext context, {
  required Player player,
  MediaItem? film,
  bool styled = false,
  ValueChanged<bool>? onOpenChanged,
}) {
  final controller = OverlaySheetController.maybeOf(context);
  if (controller == null) return;
  final chosen = FocusNode(debugLabel: 'SubtitleStyleChosen');
  onOpenChanged?.call(true);
  unawaited(
    controller
        .show<void>(
          alignment: Alignment.topCenter,
          card: const SheetCard(width: 1240, dim: 0),
          initialFocusNode: chosen,
          builder: (_) => _SubtitleStyleBar(player: player, film: film, styled: styled, chosenFocusNode: chosen),
        )
        .whenComplete(() {
          chosen.dispose();
          onOpenChanged?.call(false);
        }),
  );
}

class _SubtitleStyleBar extends StatefulWidget {
  const _SubtitleStyleBar({
    required this.player,
    required this.film,
    required this.styled,
    required this.chosenFocusNode,
  });

  final Player player;
  final MediaItem? film;
  final bool styled;
  final FocusNode chosenFocusNode;

  @override
  State<_SubtitleStyleBar> createState() => _SubtitleStyleBarState();
}

class _SubtitleStyleBarState extends State<_SubtitleStyleBar> {
  static const double _gap = 12;
  static const double _side = 18;

  final _settings = SettingsService.instance;
  late final _onFilm = _LooksOnFilm(widget.player, _settings);
  late final List<SubtitleLook> _gallery = subtitleGallery(_settings);
  late final int _first = math.max(0, _gallery.indexOf(SubtitleLook.read(_settings)));
  ScrollController? _scroll;

  /// The look that is pointed at, or null for the chosen one.
  final _tried = ValueNotifier<SubtitleLook?>(null);
  Timer? _letGo;

  @override
  void dispose() {
    _letGo?.cancel();
    _tried.dispose();
    _scroll?.dispose();
    _onFilm.show(SubtitleLook.read(_settings));
    super.dispose();
  }

  void _try(SubtitleLook look, bool lit) {
    _letGo?.cancel();
    if (lit) {
      _tried.value = look;
      _onFilm.show(look);
    } else if (_tried.value == look) {
      // Not at once: the next one is usually only a few pixels away.
      _letGo = Timer(const Duration(milliseconds: 180), () {
        _tried.value = null;
        _onFilm.show(SubtitleLook.read(_settings));
      });
    }
  }

  Future<void> _choose(SubtitleLook look) async {
    _letGo?.cancel();
    _tried.value = look;
    _onFilm.show(look);
    await look.choose(_settings);
  }

  /// Where the strip has to be for a look to stand in its middle.
  double _middleOf(int index, {required double width, required double strip}) {
    final whole = 2 * _side + _gallery.length * (width + _gap) - _gap;
    return (_side + index * (width + _gap) + (width - strip) / 2).clamp(0.0, math.max(0.0, whole - strip));
  }

  Future<void> _setOnStyled(bool on) async {
    await _settings.write(SettingsService.subtitleStyleOnStyled, on);
    _onFilm.show(_tried.value ?? SubtitleLook.read(_settings));
  }

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final screen = MediaQuery.sizeOf(context);
    // Two thirds of the height stay with the film, and on an upright phone a
    // part of the third one shows that there are more.
    final width = math.max(
      112.0,
      math.min(172.0, math.min((screen.height / 3 - 90) * 16 / 9, (screen.width - 40) / 2.4 - _gap)),
    );

    // The name of the style needs the room beside it there.
    final narrow = screen.width < 600;

    final title = SettingsBuilder(
      prefs: subtitleLookPrefs,
      builder: (context) => ValueListenableBuilder(
        valueListenable: _tried,
        builder: (context, tried, _) => Text.rich(
          TextSpan(
            text: t.subtitleStyles.title,
            children: [
              TextSpan(
                text: '   ${subtitleLookLabel(tried ?? SubtitleLook.read(_settings))}',
                style: TextStyle(fontWeight: FontWeight.w500, color: tk.textMuted),
              ),
            ],
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5, color: tk.text),
        ),
      ),
    );

    return _WordsForSilence(
      player: widget.player,
      tried: _tried,
      child: Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: _side + 2, right: 12),
              child: Row(
                children: [
                  AppIcon(Symbols.style_rounded, color: tk.text, size: 22),
                  const SizedBox(width: 10),
                  Expanded(child: title),
                  if (widget.styled && !narrow) _OnStyledSwitch(onChanged: _setOnStyled),
                  const SizedBox(width: 6),
                  CardPressable(
                    label: t.common.close,
                    radius: 18,
                    onTap: () => OverlaySheetController.of(context).close(),
                    builder: (context, lit) => AnimatedContainer(
                      duration: tk.fast,
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: tk.text.withValues(alpha: lit ? 0.18 : 0.07),
                      ),
                      child: AppIcon(Symbols.close_rounded, color: tk.text, size: 20),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: SubtitleLookTile.heightFor(width),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final strip = constraints.maxWidth;
                  return HorizontalScrollWithArrows(
                    controller: _scroll ??= ScrollController(
                      initialScrollOffset: _middleOf(_first, width: width, strip: strip),
                    ),
                    builder: (controller) => ListView.separated(
                      controller: controller,
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: _side),
                      itemCount: _gallery.length,
                      separatorBuilder: (_, _) => const SizedBox(width: _gap),
                      itemBuilder: (context, index) {
                        final look = _gallery[index];
                        return SizedBox(
                          width: width,
                          child: SubtitleLookTile(
                            look: look,
                            width: width,
                            scene: widget.film,
                            focusNode: index == _first ? widget.chosenFocusNode : null,
                            onLit: (lit) {
                              _try(look, lit);
                              // A mouse stays where it is, so the strip does too.
                              if (!lit || InputModeTracker.currentMode != InputMode.keyboard) return;
                              unawaited(
                                controller.animateTo(
                                  _middleOf(index, width: width, strip: strip),
                                  duration: tk.normal,
                                  curve: Curves.easeOutCubic,
                                ),
                              );
                            },
                            onTap: () => unawaited(_choose(look)),
                          ),
                        );
                      },
                    ),
                  );
                },
              ),
            ),
            if (widget.styled && narrow) _OnStyledSwitch(onChanged: _setOnStyled),
          ],
        ),
      ),
    );
  }
}

/// Shows one look after another on the film, and skips those that were let go
/// of before their turn.
class _LooksOnFilm {
  _LooksOnFilm(this._player, this._settings);

  final Player _player;
  final SettingsService _settings;
  SubtitleLook? _wanted;
  bool _busy = false;

  void show(SubtitleLook look) {
    _wanted = look;
    if (!_busy) unawaited(_work());
  }

  Future<void> _work() async {
    _busy = true;
    while (_wanted != null) {
      final look = _wanted!;
      _wanted = null;
      await showSubtitleLook(_player, _settings, look);
    }
    _busy = false;
  }
}

/// Whether the styles also go on subtitles that bring a look of their own.
class _OnStyledSwitch extends StatelessWidget {
  const _OnStyledSwitch({required this.onChanged});

  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return SettingValueBuilder<bool>(
      pref: SettingsService.subtitleStyleOnStyled,
      builder: (context, on, _) => CardPressable(
        label: t.subtitleStyles.onStyled,
        checked: on,
        radius: 18,
        onTap: () => onChanged(!on),
        builder: (context, lit) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppIcon(
                on ? Symbols.check_circle_rounded : Symbols.circle_rounded,
                size: 20,
                fill: on ? 1 : 0,
                color: on ? tk.accent : tk.textMuted,
              ),
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.72),
                child: Text(
                  t.subtitleStyles.onStyled,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: lit ? tk.text : tk.textMuted),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Puts words where the subtitles go while nobody in the film is speaking, so
/// that there is always something to judge a look by.
class _WordsForSilence extends StatefulWidget {
  const _WordsForSilence({required this.player, required this.tried, required this.child});

  final Player player;
  final ValueNotifier<SubtitleLook?> tried;
  final Widget child;

  @override
  State<_WordsForSilence> createState() => _WordsForSilenceState();
}

class _WordsForSilenceState extends State<_WordsForSilence> {
  /// mpv's `sub-margin-y`, in parts of a screen 720 high.
  static const double _foot = 34;

  /// Short, so that the words are gone as soon as somebody speaks.
  static const _pause = Duration(milliseconds: 50);

  /// Times in a row without words before it counts as silence: one line often
  /// follows right behind another.
  static const _enough = 5;

  final _portal = OverlayPortalController();
  late final Timer _listening;
  bool _asking = false;
  int _quiet = _enough;
  bool _silent = false;
  double _place = 100;

  @override
  void initState() {
    super.initState();
    _portal.show();
    _listening = Timer.periodic(_pause, (_) => unawaited(_listen()));
    unawaited(_listen());
  }

  @override
  void dispose() {
    _listening.cancel();
    super.dispose();
  }

  Future<void> _listen() async {
    if (_asking) return;
    _asking = true;
    try {
      final words = await widget.player.getProperty('sub-text');
      final place = double.tryParse(await widget.player.getProperty('sub-pos') ?? '');
      // No words come as null, and so does everything from a player that does
      // not tell. That one has no place to tell either.
      _quiet = place != null && (words == null || words.trim().isEmpty) ? _quiet + 1 : 0;
      final silent = _quiet >= _enough;
      if (!mounted || (silent == _silent && (place ?? _place) == _place)) return;
      setState(() {
        _silent = silent;
        _place = place ?? _place;
      });
    } catch (_) {
      // The player is on its way out.
    } finally {
      _asking = false;
    }
  }

  @override
  Widget build(BuildContext context) => OverlayPortal(
    controller: _portal,
    overlayChildBuilder: (context) => Positioned.fill(
      child: IgnorePointer(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final height = constraints.maxHeight;
            final unit = height / 720;
            return AnimatedOpacity(
              opacity: _silent ? 1 : 0,
              duration: _silent ? tokens(context).fast : Duration.zero,
              child: Padding(
                padding: EdgeInsets.only(
                  left: 20,
                  right: 20,
                  bottom: math.max(0, height - (height - _foot * unit) * _place / 100),
                ),
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: SettingsBuilder(
                    prefs: subtitleLookPrefs,
                    builder: (context) => ValueListenableBuilder(
                      valueListenable: widget.tried,
                      builder: (context, tried, _) => SubtitleSample(
                        t.subtitleStyles.example,
                        look: tried ?? SubtitleLook.read(SettingsService.instance),
                        unit: unit,
                        size: SubtitleSample.sizeIn(SettingsService.instance),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    ),
    child: widget.child,
  );
}
