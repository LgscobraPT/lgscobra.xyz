import 'dart:async';

import 'package:flutter/material.dart';

import '../../i18n/strings.g.dart';
import '../../media/media_item.dart';
import '../../media/media_item_types.dart';
import '../../media/media_server_client.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/media_image_helper.dart';
import '../../widgets/home_stage.dart';
import '../../widgets/optimized_media_image.dart';
import 'swipe_page.dart';
import 'swipe_screen.dart';

/// Asks on the home page to come and swipe, with a few pictures that already
/// do.
class SwipeInvite extends StatefulWidget {
  const SwipeInvite({super.key, required this.titles, required this.clientFor});

  /// What the home page shows anyway, so that its pictures cost nothing new.
  final Iterable<MediaItem> titles;
  final MediaServerClient? Function(MediaItem title) clientFor;

  @override
  State<SwipeInvite> createState() => _SwipeInviteState();
}

class _SwipeInviteState extends State<SwipeInvite> {
  static const _most = 6;
  static const _stay = Duration(milliseconds: 2600);
  static const _height = 124.0;

  final PageController _reel = PageController(viewportFraction: 0.74, initialPage: _most * 100);
  late List<MediaItem> _titles = _choose();
  Timer? _turns;

  /// Different from the pictures right below on the page: one from each row
  /// would be the first of it, so they are taken from further in.
  List<MediaItem> _choose() {
    final names = <String>{};
    final titles = [
      for (final title in widget.titles)
        if ((title.isMovie || title.isShow) && stillOf(title) != null && names.add(title.globalKey)) title,
    ];
    final step = (titles.length / _most).ceil();
    return [for (var i = step ~/ 2; i < titles.length; i += step) titles[i]];
  }

  @override
  void didUpdateWidget(SwipeInvite oldWidget) {
    super.didUpdateWidget(oldWidget);
    final titles = _choose();
    // Home refreshes often; the pictures only change with the titles.
    if (!titles.every((title) => _titles.any((known) => known.globalKey == title.globalKey))) _titles = titles;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Still while nobody sees it, and for those who like it still.
    final moves = TickerMode.valuesOf(context).enabled && !MediaQuery.disableAnimationsOf(context);
    if (moves) {
      _turns ??= Timer.periodic(_stay, (_) => _turn());
    } else {
      _turns?.cancel();
      _turns = null;
    }
  }

  void _turn() {
    if (!mounted || !_reel.hasClients || _titles.length < 2) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return;
    final top = box.localToGlobal(Offset.zero).dy;
    if (top > MediaQuery.sizeOf(context).height || top + box.size.height < 0) return;
    unawaited(_reel.nextPage(duration: const Duration(milliseconds: 620), curve: Easing.emphasizedDecelerate));
  }

  @override
  void dispose() {
    _turns?.cancel();
    _reel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    if (_titles.isEmpty) return const SizedBox.shrink();
    return Container(
      alignment: AlignmentDirectional.centerStart,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Semantics(
        button: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => unawaited(openSwipe(context)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: _height, maxWidth: 560),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: tk.text.withValues(alpha: 0.055),
                borderRadius: BorderRadius.circular(tk.radiusMd),
                border: Border.all(color: tk.text.withValues(alpha: 0.07)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(18, 14, 14, 14),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            t.swipe.title,
                            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                              fontSize: 21,
                              height: 1.15,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.4,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(t.swipe.homeHint, style: TextStyle(color: tk.textMuted, fontSize: 14, height: 1.35)),
                        ],
                      ),
                    ),
                  ),
                  ExcludeSemantics(child: IgnorePointer(child: _buildReel(tk))),
                  const SizedBox(width: 14),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildReel(MonoTokens tk) {
    const width = 152.0;
    const height = width * 9 / 16;
    return SizedBox(
      width: width,
      height: _height,
      child: ShaderMask(
        blendMode: BlendMode.dstIn,
        // Comes out of the dark below and goes back into it above.
        shaderCallback: (bounds) => LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            tk.text.withValues(alpha: 0),
            tk.text.withValues(alpha: 1),
            tk.text.withValues(alpha: 1),
            tk.text.withValues(alpha: 0),
          ],
          stops: const [0, 0.17, 0.83, 1],
        ).createShader(bounds),
        child: PageView.builder(
          controller: _reel,
          scrollDirection: Axis.vertical,
          physics: const NeverScrollableScrollPhysics(),
          itemBuilder: (context, index) {
            final title = _titles[index % _titles.length];
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(tk.radiusSm),
                child: OptimizedMediaImage(
                  client: widget.clientFor(title),
                  imagePath: stillOf(title),
                  width: width,
                  height: height,
                  alignment: kBackdropFocus,
                  imageType: ImageType.art,
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
