import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import '../services/fullscreen_state_manager.dart';
import '../theme/mono_tokens.dart';
import '../utils/interactive_hit_test.dart';

/// The app's own window bar on Windows and Linux, in place of the system one.
///
/// The bar floats over the page and announces its height as top padding, as a
/// phone status bar does, so artwork runs under it while controls stay clear.
/// Its empty space drags the window and double-click maximizes it; clicks on
/// whatever the page put there pass straight through.
class WindowFrame extends StatefulWidget {
  const WindowFrame({super.key, required this.child});

  final Widget child;

  static const double barHeight = 40;
  static const double buttonWidth = 46;

  /// Room the three window buttons take at the top right.
  static const double controlsWidth = buttonWidth * 3;

  static bool get enabled => Platform.isWindows || Platform.isLinux;

  /// Off while something full-bleed, such as the player with its controls
  /// hidden, wants no window buttons on top of it.
  static final ValueNotifier<bool> controlsVisible = ValueNotifier(true);

  /// Whether the mouse is on a window button or on the resize grip. Those lie
  /// over the page, so the page sees the mouse leave although it is still in
  /// the window.
  static ValueListenable<bool> get pointerOnFrame => _pointerOnFrame;
  static final ValueNotifier<bool> _pointerOnFrame = ValueNotifier(false);

  @override
  State<WindowFrame> createState() => _WindowFrameState();
}

class _WindowFrameState extends State<WindowFrame> with WindowListener {
  final GlobalKey _pageKey = GlobalKey();
  bool _maximized = false;
  Duration _lastDown = Duration.zero;
  Offset _lastDownPosition = Offset.zero;

  @override
  void initState() {
    super.initState();
    if (!WindowFrame.enabled) return;
    windowManager.addListener(this);
    unawaited(_syncMaximized());
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    super.dispose();
  }

  Future<void> _syncMaximized() async {
    try {
      final maximized = await windowManager.isMaximized();
      if (mounted && maximized != _maximized) setState(() => _maximized = maximized);
    } catch (_) {
      // Before the window plugin is ready the events below keep it current.
    }
  }

  @override
  void onWindowMaximize() => setState(() => _maximized = true);

  @override
  void onWindowUnmaximize() => setState(() => _maximized = false);

  Future<void> _toggleMaximized() => _maximized ? windowManager.unmaximize() : windowManager.maximize();

  /// Whether the page has something clickable or typable at [position].
  bool _pageIsInteractiveAt(Offset position) => hasControlAt(_pageKey.currentContext?.findRenderObject(), position);

  void _handleDown(PointerDownEvent event) {
    if (event.buttons != kPrimaryButton) return;
    final isDouble =
        event.timeStamp - _lastDown < kDoubleTapTimeout && (event.position - _lastDownPosition).distance < 12;
    _lastDown = isDouble ? Duration.zero : event.timeStamp;
    _lastDownPosition = event.position;
    if (isDouble && !_pageIsInteractiveAt(event.position)) unawaited(_toggleMaximized());
  }

  @override
  Widget build(BuildContext context) {
    if (!WindowFrame.enabled) return widget.child;
    return ListenableBuilder(
      listenable: FullscreenStateManager(),
      builder: (context, _) {
        final framed = !FullscreenStateManager().isFullscreen;
        final media = MediaQuery.of(context);
        const inset = EdgeInsets.only(top: WindowFrame.barHeight);
        return Stack(
          fit: StackFit.expand,
          children: [
            MediaQuery(
              key: _pageKey,
              data: framed
                  ? media.copyWith(padding: media.padding + inset, viewPadding: media.viewPadding + inset)
                  : media,
              child: widget.child,
            ),
            if (framed) ...[
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: WindowFrame.barHeight,
                child: Listener(
                  behavior: HitTestBehavior.translucent,
                  onPointerDown: _handleDown,
                  child: RawGestureDetector(
                    behavior: HitTestBehavior.translucent,
                    excludeFromSemantics: true,
                    gestures: {
                      _WindowDragRecognizer: GestureRecognizerFactoryWithHandlers<_WindowDragRecognizer>(
                        _WindowDragRecognizer.new,
                        (drag) => drag
                          ..pageIsInteractiveAt = _pageIsInteractiveAt
                          ..onStart = (_) => unawaited(windowManager.startDragging()),
                      ),
                    },
                  ),
                ),
              ),
              // The client area reaches the window's top edge, so the resize
              // grip there is ours to provide.
              if (!_maximized)
                Positioned(
                  top: 0,
                  left: 0,
                  right: WindowFrame.controlsWidth,
                  height: 4,
                  child: _FrameRegion(
                    cursor: SystemMouseCursors.resizeUpDown,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      excludeFromSemantics: true,
                      onPanStart: (_) => unawaited(windowManager.startResizing(ResizeEdge.top)),
                    ),
                  ),
                ),
              Positioned(
                top: 0,
                right: 0,
                child: ValueListenableBuilder<bool>(
                  valueListenable: WindowFrame.controlsVisible,
                  builder: (context, visible, child) => IgnorePointer(
                    ignoring: !visible,
                    child: AnimatedOpacity(
                      opacity: visible ? 1 : 0,
                      duration: const Duration(milliseconds: 200),
                      child: child,
                    ),
                  ),
                  child: _FrameRegion(
                    child: _WindowControls(maximized: _maximized, onToggleMaximized: _toggleMaximized),
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// A part of the bar that takes the mouse away from the page, kept in
/// [WindowFrame.pointerOnFrame].
class _FrameRegion extends StatefulWidget {
  const _FrameRegion({this.cursor = MouseCursor.defer, required this.child});

  final MouseCursor cursor;
  final Widget child;

  @override
  State<_FrameRegion> createState() => _FrameRegionState();
}

class _FrameRegionState extends State<_FrameRegion> {
  bool _inside = false;

  void _setInside(bool inside) {
    _inside = inside;
    WindowFrame._pointerOnFrame.value = inside;
  }

  @override
  void dispose() {
    // A region that goes away under the mouse, as in fullscreen, gets no exit.
    // After the frame: listeners must not rebuild while this tree is torn down.
    if (_inside) {
      WidgetsBinding.instance.addPostFrameCallback((_) => WindowFrame._pointerOnFrame.value = false);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: widget.cursor,
    onEnter: (_) => _setInside(true),
    onExit: (_) => _setInside(false),
    child: widget.child,
  );
}

/// Drags the window by the empty part of its bar. A press on something the page
/// put there stays the page's: a mouse drag starts after 2 px, so following it
/// would turn a slightly slipping click on a button into a moved window.
class _WindowDragRecognizer extends PanGestureRecognizer {
  _WindowDragRecognizer()
    : super(supportedDevices: const {PointerDeviceKind.mouse, PointerDeviceKind.touch, PointerDeviceKind.stylus});

  late bool Function(Offset globalPosition) pageIsInteractiveAt;

  @override
  bool isPointerAllowed(PointerEvent event) => super.isPointerAllowed(event) && !pageIsInteractiveAt(event.position);
}

enum _ControlGlyph { minimize, maximize, restore, close }

class _WindowControls extends StatelessWidget {
  const _WindowControls({required this.maximized, required this.onToggleMaximized});

  final bool maximized;
  final AsyncCallback onToggleMaximized;

  @override
  Widget build(BuildContext context) {
    final labels = MaterialLocalizations.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _WindowControl(glyph: _ControlGlyph.minimize, onPressed: windowManager.minimize),
        _WindowControl(glyph: maximized ? _ControlGlyph.restore : _ControlGlyph.maximize, onPressed: onToggleMaximized),
        _WindowControl(
          glyph: _ControlGlyph.close,
          onPressed: windowManager.close,
          semanticLabel: labels.closeButtonLabel,
        ),
      ],
    );
  }
}

class _WindowControl extends StatefulWidget {
  const _WindowControl({required this.glyph, required this.onPressed, this.semanticLabel});

  final _ControlGlyph glyph;
  final AsyncCallback onPressed;
  final String? semanticLabel;

  @override
  State<_WindowControl> createState() => _WindowControlState();
}

class _WindowControlState extends State<_WindowControl> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final t = tokens(context);
    final isClose = widget.glyph == _ControlGlyph.close;
    final fill = isClose ? const Color(0xFFE5484D) : t.text.withValues(alpha: 0.14);
    return Semantics(
      button: true,
      label: widget.semanticLabel ?? widget.glyph.name,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          // No drag here, not even an empty one: a mouse drag starts after 2 px
          // and would swallow every click that slips. The bar below never sees
          // a press on a button, so it cannot move the window either.
          onTap: () => unawaited(widget.onPressed()),
          child: AnimatedContainer(
            duration: t.fast,
            width: WindowFrame.buttonWidth,
            height: WindowFrame.barHeight,
            color: _hovered ? fill : fill.withValues(alpha: 0),
            child: CustomPaint(
              painter: _GlyphPainter(widget.glyph, isClose && _hovered ? Colors.white : t.text.withValues(alpha: 0.86)),
            ),
          ),
        ),
      ),
    );
  }
}

class _GlyphPainter extends CustomPainter {
  const _GlyphPainter(this.glyph, this.color);

  final _ControlGlyph glyph;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.2;
    final box = Rect.fromCenter(center: size.center(Offset.zero), width: 10, height: 10);
    switch (glyph) {
      case _ControlGlyph.minimize:
        canvas.drawLine(box.centerLeft, box.centerRight, paint);
      case _ControlGlyph.maximize:
        canvas.drawRRect(RRect.fromRectAndRadius(box, const Radius.circular(2)), paint);
      case _ControlGlyph.restore:
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(box.left, box.top + 2, 8, 8), const Radius.circular(2)),
          paint,
        );
        canvas.drawPath(
          Path()
            ..moveTo(box.left + 3, box.top)
            ..lineTo(box.right - 1.5, box.top)
            ..quadraticBezierTo(box.right, box.top, box.right, box.top + 1.5)
            ..lineTo(box.right, box.bottom - 3),
          paint,
        );
      case _ControlGlyph.close:
        canvas.drawLine(box.topLeft, box.bottomRight, paint);
        canvas.drawLine(box.topRight, box.bottomLeft, paint);
    }
  }

  @override
  bool shouldRepaint(_GlyphPainter oldDelegate) => oldDelegate.glyph != glyph || oldDelegate.color != color;
}
