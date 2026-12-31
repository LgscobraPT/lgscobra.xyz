import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../focus/focusable_button.dart';
import '../../../focus/focusable_wrapper.dart';
import '../../../focus/key_event_utils.dart';
import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../../media/media_kind.dart';
import '../../../media/media_server_client.dart';
import '../../../people/people.dart';
import '../../../people/scene_film.dart';
import '../../../people/scene_sheet.dart';
import '../../../people/scenes.dart';
import '../../../profiles/scene_cut.dart';
import '../../../theme/aurora.dart';
import '../../../theme/mono_tokens.dart';
import '../../../utils/app_logger.dart';
import '../../../utils/formatters.dart';
import '../../../widgets/app_icon.dart';
import '../people_screen.dart';
import '../person_face.dart';
import '../person_status.dart';
import 'episode_chooser.dart';
import 'reveal.dart';
import 'scene_strip.dart';
import 'scene_view.dart';
import 'title_chooser.dart';

/// Lets someone choose the scene at the top of their page: from which title,
/// then from which moment of it on. Null when they left it.
Future<Scene?> pickScene(
  BuildContext context, {
  required SceneSource source,
  required MediaServerClient? client,
  required Person person,
  required List<MediaItem> suggestions,
  required ValueChanged<MediaItem> onMeet,
  Scene? now,
  MediaItem? title,
}) {
  final move = canMove(context) ? const Duration(milliseconds: 320) : Duration.zero;
  return Navigator.of(context, rootNavigator: true).push(
    PageRouteBuilder<Scene>(
      transitionDuration: move,
      reverseTransitionDuration: move,
      pageBuilder: (_, _, _) => ScenePicker(
        source: source,
        client: client,
        person: person,
        suggestions: suggestions,
        onMeet: onMeet,
        now: now,
        title: title,
      ),
      transitionsBuilder: (_, animation, _, child) => FadeTransition(opacity: animation, child: child),
    ),
  );
}

class ScenePicker extends StatefulWidget {
  const ScenePicker({
    super.key,
    required this.source,
    required this.client,
    required this.person,
    required this.suggestions,
    required this.onMeet,
    this.now,
    this.title,
    @visibleForTesting this.load = loadSceneFile,
  });

  final SceneSource source;
  final MediaServerClient? client;
  final Person person;
  final List<MediaItem> suggestions;

  /// Told of the title a scene was chosen from.
  final ValueChanged<MediaItem> onMeet;

  /// The scene they have, and the title it is from.
  final Scene? now;
  final MediaItem? title;
  final Future<Uint8List> Function(String url) load;

  @override
  State<ScenePicker> createState() => _ScenePickerState();
}

class _ScenePickerState extends State<ScenePicker> {
  /// The series an episode is being chosen from.
  MediaItem? _series;
  late MediaItem? _title = widget.now == null ? null : widget.title;

  void _pick(MediaItem title) => setState(() {
    if (title.kind == MediaKind.show) {
      _series = title;
    } else {
      _title = title;
    }
  });

  void _back() {
    if (_title != null) {
      setState(() => _title = null);
    } else if (_series != null) {
      setState(() => _series = null);
    } else {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final (title, series) = (_title, _series);
    final edge = peopleEdge(context);
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (_, event) => handleBackKeyAction(event, _back),
      child: Scaffold(
        backgroundColor: tokens(context).bg,
        body: AuroraBackground(
          child: Padding(
            padding: EdgeInsets.only(
              top: MediaQuery.paddingOf(context).top + 20,
              bottom: MediaQuery.viewPaddingOf(context).bottom,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildHead(context, edge, switch ((title, series)) {
                  (null, null) => (t.people.banner.which, null),
                  (null, final series?) => (t.people.banner.episode, series.displayTitle),
                  (final title?, _) => (t.people.banner.scene, titleInShort(title)),
                }),
                Expanded(
                  child: AnimatedSwitcher(
                    duration: canMove(context) ? tokens(context).slow : Duration.zero,
                    child: title != null
                        ? _SceneChoice(
                            key: ValueKey(title.id),
                            title: title,
                            source: widget.source,
                            person: widget.person,
                            now: widget.now?.itemId == title.id ? widget.now : null,
                            load: widget.load,
                            edge: edge,
                            onOther: _back,
                            onChosen: (scene) {
                              widget.onMeet(title);
                              Navigator.of(context).pop(scene);
                            },
                          )
                        : series != null
                        ? EpisodeChooser(
                            key: ValueKey(series.id),
                            series: series,
                            client: widget.client,
                            edge: edge,
                            onPick: _pick,
                          )
                        : TitleChooser(
                            key: const ValueKey('titles'),
                            client: widget.client,
                            suggestions: widget.suggestions,
                            onPick: _pick,
                            edge: edge,
                            fieldWidth: 520,
                            grid: const SliverGridDelegateWithMaxCrossAxisExtent(
                              maxCrossAxisExtent: 168,
                              crossAxisSpacing: 16,
                              mainAxisSpacing: 16,
                              childAspectRatio: 2 / 3,
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHead(BuildContext context, double edge, (String, String?) words) {
    final tk = tokens(context);
    final (title, about) = words;
    return Padding(
      padding: EdgeInsets.fromLTRB(edge, 0, edge, 18),
      child: Row(
        children: [
          FocusableButton(
            useBackgroundFocus: true,
            onPressed: _back,
            child: GlassButton(
              size: 44,
              round: true,
              tooltip: t.common.back,
              onPressed: _back,
              child: const AppIcon(Symbols.arrow_back_rounded, fill: 1),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: tk.text,
                    fontSize: 25,
                    height: 1.2,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.5,
                  ),
                ),
                if (about != null)
                  Text(
                    about,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: tk.textMuted, fontSize: 14.5, height: 1.35),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The moment itself: two strips of the film to find it on, and how the page
/// will look with it.
class _SceneChoice extends StatefulWidget {
  const _SceneChoice({
    super.key,
    required this.title,
    required this.source,
    required this.person,
    required this.now,
    required this.load,
    required this.edge,
    required this.onOther,
    required this.onChosen,
  });

  final MediaItem title;
  final SceneSource source;
  final Person person;
  final Scene? now;
  final Future<Uint8List> Function(String url) load;
  final double edge;
  final VoidCallback onOther;
  final ValueChanged<Scene> onChosen;

  @override
  State<_SceneChoice> createState() => _SceneChoiceState();
}

class _SceneChoiceState extends State<_SceneChoice> {
  /// A hand that rests this long has found something.
  static const _rest = Duration(milliseconds: 260);

  /// The shapes the top of a page has on a computer and on a phone.
  static const _wide = 1.95;
  static const _tall = 0.95;

  late final Duration _runtime = Duration(milliseconds: widget.title.durationMs ?? 0);
  late Duration _at = widget.now?.at ?? Duration.zero;
  late double _focus = widget.now?.focus ?? 0.5;

  /// Whether they moved the picture themselves.
  late bool _isFocused = widget.now != null;
  late Duration _nearStart = _nearFor(_at);
  SceneSheet? _whole;
  SceneSheet? _near;
  List<double>? _worth;
  SceneFilm? _film;
  Timer? _soon;
  int _nearTurn = 0;
  bool _failed = false;
  bool _dragging = false;
  final _chance = math.Random();
  final List<int> _shown = [];

  Duration get _last => _runtime > Scene.room ? _runtime - Scene.room : Duration.zero;
  Duration get _nearSpan => ScenePiece.span < _runtime ? ScenePiece.span : _runtime;

  @override
  void initState() {
    super.initState();
    if (widget.now != null) WidgetsBinding.instance.addPostFrameCallback((_) => _settle());
    unawaited(_open());
  }

  @override
  void dispose() {
    _soon?.cancel();
    _film?.dispose();
    _whole?.dispose();
    _near?.dispose();
    super.dispose();
  }

  Future<SceneSheet?> _fetchSheet(String piece, bool Function() isWanted, Duration start, Duration span) async {
    final url = await awaitScene(widget.source, widget.title.id, piece, isWanted: isWanted);
    if (url == null) return null;
    return SceneSheet.read(await widget.load(url), start: start, span: span);
  }

  Future<void> _open() async {
    SceneSheet? whole;
    try {
      whole = await _fetchSheet(ScenePiece.overview, () => mounted, Duration.zero, _runtime);
      _worth = await whole?.worth();
    } catch (error, stackTrace) {
      appLogger.w('No scenes from this title', error: error, stackTrace: stackTrace);
    }
    if (!mounted) return whole?.dispose();
    setState(() {
      _whole = whole;
      _failed = whole == null;
    });
    if (whole != null && widget.now == null) _surprise();
  }

  // Where it is.

  /// The minute around [at], in steps so that the strip rests while the scene
  /// moves on it.
  Duration _nearFor(Duration at) {
    const step = 20000;
    final start = (at.inMilliseconds / step).floor() * step - 20000;
    return Duration(milliseconds: start.clamp(0, math.max(0, (_runtime - _nearSpan).inMilliseconds)));
  }

  void _goTo(Duration at, {bool isNear = false}) {
    final step = Scene.step.inMilliseconds;
    final to = Duration(milliseconds: (at.inMilliseconds / step).round() * step);
    final next = to < Duration.zero
        ? Duration.zero
        : to > _last
        ? Duration(milliseconds: _last.inMilliseconds ~/ step * step)
        : to;
    if (next == _at && _film != null) return;
    final old = _film;
    setState(() {
      _at = next;
      _film = null;
    });
    old?.dispose();
    _soon?.cancel();
    _soon = Timer(_rest, () {
      if (!_dragging) _settle();
    });
  }

  void _onDragging(bool dragging) {
    _dragging = dragging;
    if (dragging || _film != null) return;
    _soon?.cancel();
    _soon = Timer(const Duration(milliseconds: 60), _settle);
  }

  /// Shows the scene from where they stopped.
  void _settle() {
    if (!mounted) return;
    final inside = _at >= _nearStart && _at + Scene.length <= _nearStart + _nearSpan;
    if (!inside || _near == null) unawaited(_fetchNear());
    if (_film?.scene.at == _at) return;
    final old = _film;
    final film = _film = SceneFilm(
      scene: Scene(itemId: widget.title.id, at: _at),
      source: widget.source,
      isDraft: true,
      moves: canMove(context),
      load: widget.load,
    );
    if (!_isFocused) {
      late final VoidCallback look;
      look = () {
        final image = film.image;
        if (image == null) return;
        film.removeListener(look);
        unawaited(_lookFor(image.clone(), film));
      };
      film.addListener(look);
    }
    setState(() {});
    old?.dispose();
  }

  Future<void> _fetchNear() async {
    final turn = ++_nearTurn;
    final start = _nearFor(_at);
    if (start != _nearStart || _near != null) {
      final old = _near;
      setState(() {
        _nearStart = start;
        _near = null;
      });
      // The strip fades away with its picture.
      if (old != null) Timer(const Duration(seconds: 1), old.dispose);
    }
    try {
      final near = await _fetchSheet(ScenePiece.near(start), () => mounted && turn == _nearTurn, start, _nearSpan);
      if (!mounted || turn != _nearTurn) return near?.dispose();
      setState(() => _near = near);
    } catch (error, stackTrace) {
      appLogger.d('A strip of film is missing', error: error, stackTrace: stackTrace);
    }
  }

  /// Keeps whoever is in the picture in sight on a phone.
  Future<void> _lookFor(ui.Image image, SceneFilm film) async {
    const height = 48;
    final width = math.max(1, (image.width * height / image.height).round());
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      Paint()..filterQuality = FilterQuality.medium,
    );
    final picture = recorder.endRecording();
    image.dispose();
    final small = await picture.toImage(width, height);
    picture.dispose();
    final pixels = await small.toByteData();
    small.dispose();
    if (pixels == null || !mounted || _film != film || _isFocused) return;
    final cut = SceneCut.find(pixels.buffer.asUint8List(), width, height);
    final shown = math.min(1, _tall * height / width);
    setState(() => _focus = shown >= 1 ? 0.5 : ((cut.x - shown / 2) / (1 - shown)).clamp(0, 1));
  }

  /// A moment by chance, among those with something to see.
  void _surprise() {
    final (whole, worth) = (_whole, _worth);
    if (whole == null || worth == null) return;
    // Neither the opening titles nor the end.
    final cells = [for (var i = 1; i < (ScenePiece.count * 0.86).floor(); i++) i]
      ..sort((a, b) => worth[b].compareTo(worth[a]));
    final good = cells.take(10).where((cell) => !_shown.contains(cell)).toList();
    if (good.isEmpty) {
      _shown.clear();
      return _surprise();
    }
    final cell = good[_chance.nextInt(math.min(3, good.length))];
    _shown.add(cell);
    _isFocused = false;
    _goTo(whole.timeOf(cell));
    _soon?.cancel();
    _settle();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return PeopleNote(
        icon: Symbols.movie_off_rounded,
        title: t.people.banner.noScenes,
        action: t.people.banner.other,
        onAction: widget.onOther,
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final isPhone = constraints.maxWidth < 700;
        final width = constraints.maxWidth - 2 * widget.edge;
        const gap = 24.0;
        final below = isPhone ? 350.0 : 292.0;
        final room = constraints.maxHeight - below;
        final height = isPhone
            ? math.max(200.0, math.min(width / _tall, room))
            : math.max(170.0, math.min((width - gap) / (_wide + _tall), room));
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(widget.edge, 0, widget.edge, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: gap,
                children: [
                  if (!isPhone) _buildPreview(context, Size(height * _wide, height), isPhone: false),
                  _buildPreview(context, Size(math.min(width, height * _tall), height), isPhone: true),
                ],
              ),
              const SizedBox(height: 20),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: isPhone ? width : height * (_wide + _tall) + gap),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildLabel(context, t.people.banner.whole, formatDurationTimestamp(_at)),
                    SceneStrip(
                      label: t.people.banner.whole,
                      sheet: _whole,
                      start: Duration.zero,
                      span: _runtime,
                      at: _at,
                      keyStep: _runtime * (1 / 60),
                      onChanged: _goTo,
                      onDragging: _onDragging,
                    ),
                    const SizedBox(height: 12),
                    _buildLabel(context, t.people.banner.minute, null),
                    SceneStrip(
                      label: t.people.banner.minute,
                      sheet: _near,
                      start: _nearStart,
                      span: _nearSpan,
                      at: _at,
                      keyStep: const Duration(milliseconds: 500),
                      onChanged: _goTo,
                      onDragging: _onDragging,
                    ),
                    const SizedBox(height: 22),
                    _buildActions(context, isPhone: isPhone),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildLabel(BuildContext context, String text, String? time) {
    final tk = tokens(context);
    return Row(
      children: [
        Expanded(
          child: Text(text, style: TextStyle(color: tk.textMuted, fontSize: 13.5, height: 1.4)),
        ),
        if (time != null)
          Text(
            time,
            style: TextStyle(
              color: tk.text,
              fontSize: 14,
              height: 1.4,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
      ],
    );
  }

  Widget _buildActions(BuildContext context, {required bool isPhone}) {
    final surprise = FocusableButton(
      useBackgroundFocus: true,
      onPressed: _surprise,
      child: GlassButton(
        expand: isPhone,
        onPressed: _surprise,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const AppIcon(Symbols.casino_rounded),
            const SizedBox(width: 9),
            Flexible(child: Text(t.people.banner.surprise, maxLines: 1, overflow: TextOverflow.ellipsis)),
          ],
        ),
      ),
    );
    void choose() => widget.onChosen(Scene(itemId: widget.title.id, at: _at, focus: _focus));
    final ready = _film?.image != null;
    final use = FocusableButton(
      onPressed: ready ? choose : null,
      child: AuroraButton(
        expand: isPhone,
        onPressed: ready ? choose : null,
        child: Text(t.people.banner.use, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    );
    return isPhone
        ? Column(spacing: 10, children: [use, surprise])
        : Row(
            mainAxisAlignment: MainAxisAlignment.end,
            spacing: 12,
            children: [
              Flexible(child: surprise),
              Flexible(child: use),
            ],
          );
  }

  /// The top of their page with the scene. On the one for phones it can be
  /// moved to what is to be seen.
  Widget _buildPreview(BuildContext context, Size size, {required bool isPhone}) {
    final tk = tokens(context);
    final film = _film;
    final isLarge = !isPhone && size.height > 300;
    final caption = isPhone ? t.people.banner.onPhone : t.people.banner.onComputer;
    final sheet = _near?.holds(_at) ?? false ? _near : _whole;
    final picture = Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: tk.text.withValues(alpha: 0.05)),
        if (sheet != null)
          CustomPaint(painter: _GlimpsePainter(sheet, sheet.cellAt(_at), SceneView.alignmentFor(_focus))),
        if (film != null) SceneView(key: ValueKey(film), film: film, focus: _focus),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.bottomCenter,
              end: Alignment.topCenter,
              colors: [
                Colors.black.withValues(alpha: 0.86),
                Colors.black.withValues(alpha: 0.4),
                Colors.black.withValues(alpha: 0),
              ],
              stops: const [0, 0.3, 0.6],
            ),
          ),
        ),
        Positioned(
          left: isLarge ? 22 : 14,
          right: 14,
          bottom: isLarge ? 20 : 14,
          child: Row(
            children: [
              PersonFace(person: widget.person, size: isLarge ? 58 : 42),
              SizedBox(width: isLarge ? 14 : 10),
              Expanded(
                child: Text(
                  widget.person.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: isLarge ? 30 : 21,
                    height: 1.1,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.6,
                  ),
                ),
              ),
            ],
          ),
        ),
        Positioned(
          left: 12,
          // Beside the sign that it is on its way.
          right: 44,
          top: 12,
          child: Align(
            alignment: Alignment.topLeft,
            child: _Tag(icon: isPhone ? Symbols.smartphone_rounded : Symbols.computer_rounded, text: caption),
          ),
        ),
        if (film != null)
          ListenableBuilder(
            listenable: film,
            builder: (context, _) => _Waiting(isWaiting: film.moves && !film.isMoving && !film.hasFailed),
          )
        else
          const _Waiting(isWaiting: true),
      ],
    );
    final card = SizedBox.fromSize(
      size: size,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: tk.text.withValues(alpha: 0.14)),
          ),
          child: picture,
        ),
      ),
    );
    if (!isPhone) return card;
    void moveBy(double part) => setState(() {
      _isFocused = true;
      _focus = (_focus + part).clamp(0, 1);
    });
    return FocusableWrapper(
      disableScale: true,
      borderRadius: 18,
      descendantsAreFocusable: false,
      semanticLabel: t.people.banner.moveHint,
      onNavigateLeft: () => moveBy(-0.1),
      onNavigateRight: () => moveBy(0.1),
      child: Tooltip(
        message: t.people.banner.moveHint,
        // Below the picture, not on it.
        verticalOffset: size.height / 2 + 4,
        child: MouseRegion(
          cursor: SystemMouseCursors.grab,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragUpdate: (details) {
              final image = film?.image;
              if (image == null) return;
              // As far as the picture sticks out: it goes with the finger.
              final hidden = size.height * image.width / image.height - size.width;
              if (hidden > 1) moveBy(-details.delta.dx / hidden);
            },
            child: card,
          ),
        ),
      ),
    );
  }
}

/// What there is of a moment before the scene itself: a picture out of a strip.
class _GlimpsePainter extends CustomPainter {
  _GlimpsePainter(this.sheet, this.cell, this.alignment);

  final SceneSheet sheet;
  final int cell;
  final Alignment alignment;

  @override
  void paint(Canvas canvas, Size size) {
    final source = sheet.sourceOf(cell);
    canvas.drawImageRect(
      sheet.image,
      alignment.inscribe(applyBoxFit(BoxFit.cover, source.size, size).source, source),
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.medium,
    );
  }

  @override
  bool shouldRepaint(_GlimpsePainter old) => old.sheet != sheet || old.cell != cell || old.alignment != alignment;
}

class _Tag extends StatelessWidget {
  const _Tag({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.5), borderRadius: BorderRadius.circular(14)),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(9, 5, 11, 5),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIcon(icon, size: 15, color: Colors.white),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 12.5, height: 1.3, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    ),
  );
}

/// A small wheel in the corner while the scene is on its way.
class _Waiting extends StatelessWidget {
  const _Waiting({required this.isWaiting});

  final bool isWaiting;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topRight,
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: AnimatedOpacity(
        opacity: isWaiting ? 1 : 0,
        duration: tokens(context).normal,
        child: isWaiting
            ? const SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
              )
            : const SizedBox.square(dimension: 20),
      ),
    ),
  );
}
