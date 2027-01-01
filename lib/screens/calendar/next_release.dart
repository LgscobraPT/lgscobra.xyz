import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../calendar/airing.dart';
import '../../focus/focusable_wrapper.dart';
import '../../i18n/strings.g.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/media_image_helper.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/optimized_media_image.dart';
import 'airing_cards.dart';
import 'calendar_words.dart';

/// The next episode of anything on the calendar, before its own picture.
class NextRelease extends StatelessWidget {
  const NextRelease({super.key, required this.view, this.onNavigateLeft, this.onNavigateUp, this.onBack});

  final AiringView view;
  final VoidCallback? onNavigateLeft;
  final VoidCallback? onNavigateUp;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final anime = view.airing.anime;
    return FocusableWrapper(
      semanticLabel: [anime.isMovie ? t.calendar.nextFilm : t.calendar.next, view.semantics(context)].join(', '),
      borderRadius: tk.radiusLg,
      disableScale: true,
      onSelect: view.onOpen,
      onNavigateLeft: onNavigateLeft,
      onNavigateUp: onNavigateUp,
      onBack: onBack,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: view.onOpen,
          child: ExcludeSemantics(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final compact = constraints.maxWidth < 640;
                return Container(
                  height: compact ? null : 236,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(tk.radiusLg),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color.alphaBlend(tk.auroraColors.last.withValues(alpha: 0.42), tk.bg),
                        Color.alphaBlend(tk.auroraColors.first.withValues(alpha: 0.42), tk.bg),
                      ],
                    ),
                  ),
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: _Scenery(anime: anime, compact: compact),
                      ),
                      Padding(
                        padding: EdgeInsets.all(compact ? 14 : 22),
                        child: Row(
                          children: [
                            SizedBox(
                              width: compact ? 92 : 128,
                              height: compact ? 138 : 192,
                              child: AnimeCover(anime: anime),
                            ),
                            SizedBox(width: compact ? 16 : 26),
                            Expanded(child: _words(context, compact: compact)),
                            if (!compact) SizedBox(width: constraints.maxWidth * 0.28),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _words(BuildContext context, {required bool compact}) {
    final tk = tokens(context);
    final airing = view.airing;
    final elsewhere = view.clock.elsewhere(context, airing);
    final soft = TextStyle(color: tk.text.withValues(alpha: 0.74), fontSize: compact ? 13 : 15, height: 1.4);
    return Column(
      crossAxisAlignment: .start,
      mainAxisAlignment: .center,
      mainAxisSize: .min,
      children: [
        Row(
          children: [
            AppIcon(
              airing.hasHour ? Symbols.schedule_rounded : Symbols.local_activity_rounded,
              size: compact ? 15 : 17,
              color: tk.auroraLine.colors.last,
            ),
            const SizedBox(width: 6),
            Flexible(
              // The end of it is the news, so it gets smaller rather than cut.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  [
                    anime.isMovie ? t.calendar.nextFilm : t.calendar.next,
                    if (airing.hasHour) untilThen(airing.at, view.now),
                  ].join(' '),
                  maxLines: 1,
                  style: TextStyle(color: tk.text, fontSize: compact ? 13 : 14.5, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ),
        SizedBox(height: compact ? 6 : 10),
        Text(
          anime.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: tk.text,
            fontSize: compact ? 19 : 32,
            height: 1.12,
            fontWeight: FontWeight.w800,
            letterSpacing: compact ? -0.3 : -0.8,
          ),
        ),
        SizedBox(height: compact ? 6 : 10),
        Text(
          [
            episodesOf(airing),
            [
              compact ? capital(longDay(airing.day)) : longDay(airing.day),
              if (airing.hasHour) view.clock.hour(context, airing.at),
            ].join(', '),
          ].join(compact ? '\n' : ' · '),
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: soft.copyWith(color: tk.text, fontWeight: FontWeight.w600),
        ),
        if (elsewhere != null) Text(elsewhere, maxLines: 1, overflow: TextOverflow.ellipsis, style: soft),
      ],
    );
  }

  CalendarAnime get anime => view.airing.anime;
}

/// The wide picture of an anime, out of the way of the words on the left.
class _Scenery extends StatelessWidget {
  const _Scenery({required this.anime, required this.compact});

  final CalendarAnime anime;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final banner = anime.banner;
    final cover = anime.cover;
    if (banner == null && cover == null) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth * (compact ? 1 : 0.78);
        final picture = banner != null
            ? OptimizedMediaImage(
                imagePath: banner,
                width: width,
                height: constraints.maxHeight,
                imageType: ImageType.art,
              )
            // Without a wide picture, the colours of the cover.
            : blurArtwork(
                OptimizedMediaImage(
                  imagePath: cover,
                  width: width,
                  height: constraints.maxHeight,
                  imageType: ImageType.art,
                ),
                sigma: 40,
              );
        return Align(
          alignment: Alignment.centerRight,
          child: SizedBox(
            width: width,
            height: constraints.maxHeight,
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (bounds) => LinearGradient(
                colors: compact
                    ? const [Color(0x30000000), Color(0x59000000)]
                    : const [Colors.transparent, Color(0x66000000), Colors.black],
                stops: compact ? null : const [0, 0.42, 0.85],
              ).createShader(bounds),
              child: picture,
            ),
          ),
        );
      },
    );
  }
}
