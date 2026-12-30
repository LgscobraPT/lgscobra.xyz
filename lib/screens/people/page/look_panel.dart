import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../focus/focusable_button.dart';
import '../../../focus/focusable_text_field.dart';
import '../../../focus/key_event_utils.dart';
import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../../media/media_kind.dart';
import '../../../media/media_server_client.dart';
import '../../../people/person_look.dart';
import '../../../theme/aurora.dart';
import '../../../theme/mono_tokens.dart';
import '../../../utils/app_logger.dart';
import '../../../utils/media_image_helper.dart';
import '../../../widgets/app_icon.dart';
import '../../../widgets/growing_card.dart';
import '../../../widgets/optimized_media_image.dart';
import '../../../widgets/pill_input_decoration.dart';
import 'person_light.dart';
import 'reveal.dart';

/// Lets someone make their page theirs: a line about them, a colour, and the
/// titles they put up. The page behind follows with [onPreview].
///
/// Answers with what is to be saved, or null.
Future<PersonLook?> showLookPanel(
  BuildContext context, {
  required PersonLook look,
  required MediaServerClient? client,
  required List<MediaItem> suggestions,
  required MediaItem? Function(String id) titleOf,
  required ValueChanged<PersonLook> onPreview,
  @visibleForTesting Future<List<MediaItem>> Function(String words)? search,
}) {
  final move = canMove(context) ? const Duration(milliseconds: 360) : Duration.zero;
  return Navigator.of(context, rootNavigator: true).push(
    PageRouteBuilder<PersonLook>(
      opaque: false,
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: 0.28),
      barrierLabel: t.common.close,
      transitionDuration: move,
      reverseTransitionDuration: move * 0.7,
      pageBuilder: (_, _, _) => _LookPanel(
        look: look,
        client: client,
        suggestions: suggestions,
        titleOf: titleOf,
        onPreview: onPreview,
        search: search ?? (words) async => client == null ? const [] : client.searchItems(words, limit: 24),
      ),
      transitionsBuilder: (_, animation, _, child) => SlideTransition(
        position: Tween(
          begin: const Offset(1, 0),
          end: Offset.zero,
        ).animate(CurvedAnimation(parent: animation, curve: Easing.emphasizedDecelerate, reverseCurve: Curves.easeIn)),
        child: child,
      ),
    ),
  );
}

class _LookPanel extends StatefulWidget {
  const _LookPanel({
    required this.look,
    required this.client,
    required this.suggestions,
    required this.titleOf,
    required this.onPreview,
    required this.search,
  });

  final PersonLook look;
  final MediaServerClient? client;
  final List<MediaItem> suggestions;
  final MediaItem? Function(String id) titleOf;
  final ValueChanged<PersonLook> onPreview;
  final Future<List<MediaItem>> Function(String words) search;

  @override
  State<_LookPanel> createState() => _LookPanelState();
}

class _LookPanelState extends State<_LookPanel> {
  static const _width = 440.0;

  late PersonLook _look = widget.look;
  late final TextEditingController _line = TextEditingController(text: widget.look.line)..addListener(_wrote);
  final TextEditingController _words = TextEditingController();
  final Map<String, MediaItem> _found = {};
  Timer? _soon;
  List<MediaItem>? _results;
  int _asked = 0;

  /// Choosing a title rather than looking at the whole.
  bool _choosing = false;

  @override
  void dispose() {
    _soon?.cancel();
    _line.dispose();
    _words.dispose();
    super.dispose();
  }

  void _change(PersonLook look) {
    setState(() => _look = look);
    widget.onPreview(look);
  }

  void _wrote() {
    if (_line.text != _look.line) _change(_look.copyWith(line: _line.text));
  }

  void _search(String words) {
    _soon?.cancel();
    final asked = ++_asked;
    if (words.trim().length < 2) {
      setState(() => _results = null);
      return;
    }
    _soon = Timer(const Duration(milliseconds: 280), () async {
      try {
        final found = await widget.search(words.trim());
        if (!mounted || asked != _asked) return;
        setState(
          () => _results = [
            for (final title in found)
              if (title.kind == MediaKind.movie || title.kind == MediaKind.show) title,
          ],
        );
      } catch (error, stackTrace) {
        appLogger.w('Titles could not be searched', error: error, stackTrace: stackTrace);
        if (mounted && asked == _asked) setState(() => _results = const []);
      }
    });
  }

  void _pick(MediaItem title) {
    _found[title.id] = title;
    _words.clear();
    _results = null;
    _choosing = false;
    _change(_look.copyWith(picks: [..._look.picks, title.id]));
  }

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final padding = MediaQuery.paddingOf(context);
    return Align(
      alignment: Alignment.centerRight,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: (_, event) => handleBackKeyAction(event, () {
          if (_choosing) {
            setState(() => _choosing = false);
          } else {
            Navigator.of(context).pop();
          }
        }),
        child: SizedBox(
          width: MediaQuery.sizeOf(context).width < 560 ? double.infinity : _width,
          child: Material(
            color: tk.surface,
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border(left: BorderSide(color: tk.text.withValues(alpha: 0.10))),
              ),
              child: Padding(
                padding: EdgeInsets.only(
                  top: padding.top + 34,
                  bottom: MediaQuery.viewInsetsOf(context).bottom + padding.bottom,
                ),
                child: AnimatedSwitcher(
                  duration: canMove(context) ? tk.slow : Duration.zero,
                  child: _choosing ? _buildChoice(context) : _buildWhole(context),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildWhole(BuildContext context) => Column(
    key: const ValueKey('whole'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _head(context, t.people.look.title, Symbols.close_rounded, t.common.close, () => Navigator.of(context).pop()),
      Expanded(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 6, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _label(context, t.people.look.line),
              FocusableTextField(
                controller: _line,
                inputFormatters: [LengthLimitingTextInputFormatter(PersonLook.longestLine)],
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.done,
                decoration: pillInputDecoration(context, hintText: t.people.look.lineHint),
              ),
              const SizedBox(height: 28),
              _label(context, t.people.look.light),
              Wrap(
                spacing: 3,
                runSpacing: 6,
                children: [
                  _swatch(context, null, t.people.look.appLight),
                  for (final light in PersonLight.values) _swatch(context, light, light.label),
                ],
              ),
              const SizedBox(height: 28),
              _label(context, t.people.look.picks),
              LayoutBuilder(
                builder: (context, constraints) {
                  const gap = 12.0;
                  const most = PersonLook.mostPicks;
                  final width = (constraints.maxWidth - gap * (most - 1)) / most;
                  return Row(
                    children: [
                      for (var i = 0; i < most; i++) ...[
                        if (i > 0) const SizedBox(width: gap),
                        _slot(context, i, width),
                      ],
                    ],
                  );
                },
              ),
              const SizedBox(height: 10),
              Text(
                t.people.look.picksHint,
                style: TextStyle(color: tokens(context).textMuted, fontSize: 13.5, height: 1.4),
              ),
              if (_look.removed.isNotEmpty) ...[
                const SizedBox(height: 28),
                _label(context, t.people.look.removed(n: _look.removed.length)),
                FocusableButton(
                  useBackgroundFocus: true,
                  onPressed: () => _change(_look.copyWith(removed: const {})),
                  child: GlassButton(
                    size: 42,
                    onPressed: () => _change(_look.copyWith(removed: const {})),
                    child: Text(t.people.look.putBack),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
        child: FocusableButton(
          onPressed: () => Navigator.of(context).pop(_look),
          child: AuroraButton(
            expand: true,
            onPressed: () => Navigator.of(context).pop(_look),
            child: Text(t.common.save),
          ),
        ),
      ),
    ],
  );

  Widget _buildChoice(BuildContext context) {
    final tk = tokens(context);
    final titles = [
      for (final title in _results ?? widget.suggestions)
        if (!_look.picks.contains(title.id)) title,
    ];
    return Column(
      key: const ValueKey('choice'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _head(
          context,
          t.people.look.choose,
          Symbols.arrow_back_rounded,
          t.common.back,
          () => setState(() => _choosing = false),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 6, 24, 16),
          child: FocusableTextField(
            controller: _words,
            autofocus: true,
            onChanged: _search,
            textInputAction: TextInputAction.search,
            decoration: pillInputDecoration(
              context,
              hintText: t.people.look.search,
              prefixIcon: const AppIcon(Symbols.search_rounded),
            ),
          ),
        ),
        Expanded(
          child: titles.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(t.people.look.nothingFound, style: TextStyle(color: tk.textMuted, fontSize: 15)),
                )
              : GridView.builder(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    crossAxisSpacing: 14,
                    mainAxisSpacing: 14,
                    childAspectRatio: 2 / 3,
                  ),
                  itemCount: titles.length,
                  itemBuilder: (context, i) => CardPressable(
                    key: ValueKey(titles[i].id),
                    label: titles[i].displayTitle,
                    radius: 12,
                    onTap: () => _pick(titles[i]),
                    builder: (context, lit) => _poster(context, titles[i], 122, lit: lit),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _head(BuildContext context, String title, IconData icon, String tooltip, VoidCallback onPressed) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 0, 24, 18),
    child: Row(
      children: [
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: tokens(context).text,
              fontSize: 25,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.5,
            ),
          ),
        ),
        FocusableButton(
          useBackgroundFocus: true,
          onPressed: onPressed,
          child: GlassButton(size: 40, round: true, tooltip: tooltip, onPressed: onPressed, child: AppIcon(icon)),
        ),
      ],
    ),
  );

  static Widget _label(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 11),
    child: Text(
      text,
      style: TextStyle(color: tokens(context).text, fontSize: 15, fontWeight: FontWeight.w600),
    ),
  );

  Widget _swatch(BuildContext context, PersonLight? light, String label) {
    final tk = tokens(context);
    final chosen = PersonLight.of(_look.light) == light;
    final tone = LightTone.of(context, light?.name);
    return Tooltip(
      message: label,
      child: CardPressable(
        label: label,
        checked: chosen,
        radius: 23,
        onTap: () => _change(_look.copyWith(light: () => light?.name)),
        builder: (context, lit) => AnimatedContainer(
          duration: tk.normal,
          width: 46,
          height: 46,
          padding: EdgeInsets.all(chosen ? 5 : 3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: tk.text.withValues(
                alpha: chosen
                    ? 1
                    : lit
                    ? 0.5
                    : 0,
              ),
              width: 2,
            ),
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.bottomLeft,
                end: Alignment.topRight,
                colors: [tone.dim, tone.mark],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _slot(BuildContext context, int i, double width) {
    final tk = tokens(context);
    final id = _look.picks.elementAtOrNull(i);
    final title = id == null ? null : _found[id] ?? widget.titleOf(id);
    if (id != null) {
      return CardPressable(
        key: ValueKey(id),
        label: t.people.look.takeDown(title: title?.displayTitle ?? ''),
        radius: 12,
        onTap: () => _change(_look.copyWith(picks: [..._look.picks]..remove(id))),
        builder: (context, lit) => Stack(
          children: [
            _poster(context, title, width, lit: lit),
            Positioned.fill(
              child: AnimatedOpacity(
                opacity: lit ? 1 : 0,
                duration: tk.fast,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Center(child: AppIcon(Symbols.close_rounded, color: Colors.white, size: 28)),
                ),
              ),
            ),
          ],
        ),
      );
    }
    // Only the next free one can be filled.
    final next = i == _look.picks.length;
    return CardPressable(
      key: ValueKey('free $i'),
      label: t.people.look.choose,
      radius: 12,
      onTap: next ? () => setState(() => _choosing = true) : null,
      builder: (context, lit) => AnimatedContainer(
        duration: tk.fast,
        width: width,
        height: width * 1.5,
        decoration: BoxDecoration(
          color: tk.text.withValues(alpha: lit ? 0.12 : 0.05),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: tk.text.withValues(alpha: next ? 0.22 : 0.08)),
        ),
        child: next ? Center(child: AppIcon(Symbols.add_rounded, color: tk.text, size: 28)) : null,
      ),
    );
  }

  Widget _poster(BuildContext context, MediaItem? title, double width, {required bool lit}) {
    final tk = tokens(context);
    return Container(
      width: width,
      height: width * 1.5,
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tk.text.withValues(alpha: lit ? 0.6 : 0.12), width: 1.5),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: OptimizedMediaImage(
          client: widget.client,
          imagePath: title?.thumbPath,
          width: width,
          height: width * 1.5,
          imageType: ImageType.poster,
        ),
      ),
    );
  }
}
