import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/ids.dart';
import '../../../media/media_item.dart';
import '../../../media/media_item_types.dart';
import '../../../media/media_server_client.dart';
import '../../../providers/discover_provider.dart';
import '../../../services/settings_service.dart';
import '../../../smart_downloads/smart_downloads.dart';
import '../../../theme/aurora.dart';
import '../../../theme/mono_tokens.dart';
import '../../../utils/provider_extensions.dart';
import '../../../widgets/app_icon.dart';
import '../../swipe/swipe_page.dart' show stillOf;
import 'episode_belt.dart';
import 'smart_contents.dart';
import 'smart_downloads_screen.dart';
import 'space_line.dart';

/// One picture of each series under way, none of an episode not seen yet.
List<MediaItem> seriesPicturesOf(BuildContext context) {
  final names = <String>{};
  return [
    for (final item in context.select<DiscoverProvider?, List<MediaItem>>((discover) => discover?.onDeck ?? const []))
      if (item.isEpisode && stillOf(item) != null && names.add(item.grandparentId ?? item.id)) item,
  ];
}

MediaServerClient? smartClientOf(BuildContext context, MediaItem item) =>
    context.tryGetMediaClientForServer(serverIdOrNull(item.serverId));

/// The smart downloads on top of all others: an offer while they are off,
/// what is ready once they are on.
class SmartDownloadsCard extends StatelessWidget {
  const SmartDownloadsCard({super.key});

  static const _offered = SettingsService.smartDownloadsOffer;

  @override
  Widget build(BuildContext context) {
    final isOn = context.select<SmartDownloads, bool>((smart) => smart.isOn || smart.held.isNotEmpty);
    return AnimatedSize(
      duration: tokens(context).expressive,
      curve: Easing.emphasizedDecelerate,
      alignment: Alignment.topCenter,
      child: isOn
          ? const _Ready()
          : ValueListenableBuilder(
              valueListenable: SettingsService.instance.listenable(_offered),
              builder: (context, offered, _) => offered ? const _Offer() : const SizedBox(width: double.infinity),
            ),
    );
  }
}

class _Frame extends StatelessWidget {
  const _Frame({required this.child, this.onTap});

  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(tk.radiusMd),
      side: BorderSide(color: tk.text.withValues(alpha: 0.07)),
    );
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Material(
            color: tk.text.withValues(alpha: 0.055),
            shape: shape,
            clipBehavior: Clip.antiAlias,
            child: InkWell(onTap: onTap, customBorder: shape, child: child),
          ),
        ),
      ),
    );
  }
}

class _Offer extends StatelessWidget {
  const _Offer();

  void _turnOn(BuildContext context) {
    unawaited(context.read<SmartDownloads>().turnOn());
    openSmartDownloads(context);
  }

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return _Frame(
      onTap: () => openSmartDownloads(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 0, 0),
            child: EpisodeBelt(titles: seriesPicturesOf(context), clientFor: (item) => smartClientOf(context, item)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  t.smartDownloads.invite,
                  style: TextStyle(
                    color: tk.text,
                    fontSize: 20,
                    height: 1.2,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.4,
                  ),
                ),
                const SizedBox(height: 6),
                Text(t.smartDownloads.hint, style: TextStyle(color: tk.textMuted, fontSize: 14, height: 1.4)),
                const SizedBox(height: 14),
                Row(
                  children: [
                    AuroraButton(height: 42, onPressed: () => _turnOn(context), child: Text(t.smartDownloads.turnOn)),
                    const SizedBox(width: 6),
                    Flexible(
                      child: TextButton(
                        onPressed: () => unawaited(SettingsService.instance.write(SmartDownloadsCard._offered, false)),
                        child: Text(
                          t.smartDownloads.notNow,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: tk.textMuted),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Ready extends StatelessWidget {
  const _Ready();

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final smart = context.watch<SmartDownloads>();
    final contents = SmartContents.watch(context);
    final (head, under) = contents.textFor(smart);
    return _Frame(
      onTap: () => openSmartDownloads(context),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 10, 16),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        head,
                        style: TextStyle(
                          color: tk.text,
                          fontSize: 18,
                          height: 1.2,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.3,
                        ),
                      ),
                      if (under != null) ...[
                        const SizedBox(height: 4),
                        Text(under, style: TextStyle(color: tk.textMuted, fontSize: 14, height: 1.35)),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                AppIcon(Symbols.chevron_right_rounded, color: tk.textMuted),
              ],
            ),
            if (!contents.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 14, right: 6),
                child: SpaceLine(episodes: contents.episodes.toList(), limit: smartLimitOf(smart)),
              ),
          ],
        ),
      ),
    );
  }
}
