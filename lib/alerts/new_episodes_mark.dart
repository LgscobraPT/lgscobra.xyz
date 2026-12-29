import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../navigation/navigation_tabs.dart';
import '../theme/aurora.dart';
import '../theme/mono_tokens.dart';
import 'episode_alerts.dart';

/// Puts the number of new episodes nobody looked at yet on the watchlist's
/// entry in the navigation. Other tabs stay as they are.
class NewEpisodesMark extends StatelessWidget {
  const NewEpisodesMark({super.key, required this.tab, required this.child, this.offset});

  final NavigationTabId tab;
  final Widget child;

  /// Where the number sits, for a child it would cover otherwise.
  final Offset? offset;

  @override
  Widget build(BuildContext context) {
    if (tab != NavigationTabId.watchlist) return child;
    final unseen = context.select<EpisodeAlerts?, int>((alerts) => alerts?.unseen ?? 0);
    final tk = tokens(context);
    return Badge.count(
      count: unseen,
      isLabelVisible: unseen > 0,
      offset: offset,
      backgroundColor: tk.auroraColors.last,
      textColor: tk.onAurora,
      child: child,
    );
  }
}
