import 'package:flutter/material.dart';

import '../i18n/strings.g.dart';
import '../services/discord_rpc_service.dart';
import '../services/settings_mutation_service.dart';
import '../services/settings_service.dart';
import '../utils/dialogs.dart';

/// Asks, once on each computer, whether Discord may show what is on: everyone
/// on a shared Discord server can see it, so nobody gets it unasked.
Future<void> offerDiscordStatus(BuildContext context) async {
  if (!await DiscordRPCService.claimOffer() || !context.mounted) return;
  final accepted = await showConfirmDialog(
    context,
    title: t.discord.offerTitle,
    message: t.discord.offer,
    confirmText: t.discord.offerAccept,
    cancelText: t.common.notNow,
  );
  if (accepted && context.mounted) {
    await const SettingsMutationService().write(context, SettingsService.enableDiscordRPC, true);
  }
}
