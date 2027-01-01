import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../i18n/strings.g.dart';
import '../media/media_item.dart';
import '../media/media_server_client.dart';
import '../theme/mono_tokens.dart';
import '../utils/platform_detector.dart';
import '../widgets/app_icon.dart';
import '../widgets/home_stage.dart' show kBackdropFocus;
import '../widgets/music/mini_player.dart';
import '../widgets/optimized_media_image.dart';

/// What was on the screen when someone came back: moving the mouse to ask for
/// it is what made it go. Stays a moment where its name was.
class ScreensaverNote extends StatefulWidget {
  const ScreensaverNote({
    super.key,
    required this.item,
    required this.client,
    required this.onOpen,
    required this.onGone,
  });

  final MediaItem item;
  final MediaServerClient? client;
  final VoidCallback onOpen;
  final VoidCallback onGone;

  @override
  State<ScreensaverNote> createState() => _ScreensaverNoteState();
}

class _ScreensaverNoteState extends State<ScreensaverNote> with SingleTickerProviderStateMixin {
  static const _stays = Duration(seconds: 8);
  static const _again = Duration(seconds: 2);

  late final _shown = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 460),
    reverseDuration: const Duration(milliseconds: 240),
  );
  late final _move = CurvedAnimation(parent: _shown, curve: Curves.easeOutCubic, reverseCurve: Curves.easeIn);
  late Timer _timer = Timer(_stays, _goUnlessHovered);
  bool _hovered = false;

  @override
  void initState() {
    super.initState();
    _timer;
    unawaited(_shown.forward());
  }

  @override
  void dispose() {
    _timer.cancel();
    _move.dispose();
    _shown.dispose();
    super.dispose();
  }

  void _goUnlessHovered() {
    if (_hovered) {
      _timer = Timer(_again, _goUnlessHovered);
    } else {
      unawaited(_go());
    }
  }

  Future<void> _go() async {
    _timer.cancel();
    await _shown.reverse();
    if (mounted) widget.onGone();
  }

  void _open() {
    widget.onOpen();
    unawaited(_go());
  }

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final item = widget.item;
    final narrow = !PlatformDetector.shouldUseSideNavigation(context) && PlatformDetector.isPhone(context);
    final padding = MediaQuery.paddingOf(context);
    final (navBar, navRail, player) = context.select<MiniPlayerInsetController?, (double, double, double)>(
      (c) => (c?.bottomInset ?? 0, c?.startInset ?? 0, c?.overlayHeight ?? 0),
    );
    const height = 54.0;
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        PlatformDetector.pageGutter(context, narrow: 24) + navRail,
        12,
        24,
        player + (navBar > 0 ? navBar + 12 : padding.bottom + 24),
      ),
      child: Align(
        alignment: narrow ? Alignment.bottomCenter : AlignmentDirectional.bottomStart,
        child: FadeTransition(
          opacity: _move,
          child: SlideTransition(
            position: Tween(begin: const Offset(0, 0.25), end: Offset.zero).animate(_move),
            child: Semantics(
              button: true,
              label: '${t.screensaver.youSaw}: ${item.displayTitle}',
              excludeSemantics: true,
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                onEnter: (_) => setState(() => _hovered = true),
                onExit: (_) => setState(() => _hovered = false),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _open,
                  child: AnimatedContainer(
                    duration: tk.fast,
                    constraints: const BoxConstraints(maxWidth: 420),
                    decoration: BoxDecoration(
                      color: _hovered ? Color.alphaBlend(tk.text.withValues(alpha: 0.07), tk.surface) : tk.surface,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: tk.text.withValues(alpha: _hovered ? 0.24 : 0.12)),
                      boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 30, offset: Offset(0, 12))],
                    ),
                    padding: const EdgeInsets.all(8),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(11),
                          child: OptimizedMediaImage.thumb(
                            client: widget.client,
                            imagePath: item.heroBackdropPaths.firstOrNull,
                            width: height * 16 / 9,
                            height: height,
                            alignment: kBackdropFocus,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Flexible(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                t.screensaver.youSaw,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: tk.textMuted, fontSize: 12.5, fontWeight: FontWeight.w600),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                item.displayTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: tk.text,
                                  fontSize: 16.5,
                                  height: 1.25,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.2,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        AppIcon(Symbols.chevron_right_rounded, size: 24, color: tk.textMuted),
                        const SizedBox(width: 4),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
