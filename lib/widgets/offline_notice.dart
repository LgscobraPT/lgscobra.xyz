import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../i18n/strings.g.dart';
import '../theme/mono_tokens.dart';
import 'app_icon.dart';

/// Says why the films are gone while the server cannot be reached, next to a
/// button that tries again now.
class OfflineNotice extends StatelessWidget {
  const OfflineNotice({super.key, required this.isReconnecting, required this.onReconnect});

  final bool isReconnecting;
  final VoidCallback onReconnect;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return Semantics(
      liveRegion: true,
      child: Material(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(tk.radiusLg),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 10, 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppIcon(Symbols.wifi_off_rounded, size: 22, color: tk.textMuted),
              const SizedBox(width: 14),
              Flexible(
                child: Text(t.cinema.serverAway, style: TextStyle(fontSize: 14, height: 1.35, color: tk.text)),
              ),
              const SizedBox(width: 12),
              TextButton(
                onPressed: isReconnecting ? null : onReconnect,
                child: isReconnecting
                    ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : Text(t.common.reconnect),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
