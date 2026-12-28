import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../i18n/strings.g.dart';
import '../profiles/active_profile_provider.dart';
import '../providers/multi_server_provider.dart';
import '../screens/profile/viewer_accounts.dart';
import '../services/jellyfin_client.dart';
import '../services/sign_in_posters.dart';
import '../utils/app_logger.dart';
import '../utils/dialogs.dart';
import '../utils/snackbar_helper.dart';
import 'app_icon.dart';
import 'focusable_list_tile.dart';

/// The live client of the open profile, if its account runs the server.
JellyfinClient? administratorClient(BuildContext context) {
  final account = accountOf(context.read<ActiveProfileProvider>());
  if (account == null) return null;
  final client = context.read<MultiServerProvider>().serverManager.getJellyfinClientByCompoundId(account.id);
  return client != null && client.connection.isAdministrator ? client : null;
}

Future<bool> _share(BuildContext context, JellyfinClient client, {required bool shared}) async {
  try {
    await client.shareSignInPosters(shared ? await client.fetchPosterIds() : const []);
    return true;
  } catch (error, stackTrace) {
    appLogger.w('Sign-in posters not shared', error: error, stackTrace: stackTrace);
    if (context.mounted) showErrorSnackBar(context, t.cinema.postersFailed);
    return false;
  }
}

/// Asks the server's administrator, once, whether the sign-in page may show
/// the library's posters to people who have not signed in.
Future<void> offerSignInPosters(BuildContext context) async {
  final client = administratorClient(context);
  if (client == null || !await SignInPosters.claimOffer()) return;
  if (!context.mounted) return;
  final accepted = await showConfirmDialog(
    context,
    title: t.cinema.postersTitle,
    message: t.cinema.postersOffer,
    confirmText: t.cinema.postersShow,
    cancelText: t.common.notNow,
  );
  if (accepted && context.mounted) await _share(context, client, shared: true);
}

/// Turns the shared sign-in posters on and off. For administrators.
class SignInPostersTile extends StatefulWidget {
  const SignInPostersTile({super.key});

  @override
  State<SignInPostersTile> createState() => _SignInPostersTileState();
}

class _SignInPostersTileState extends State<SignInPostersTile> {
  bool? _shared;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final shared = (await SignInPosters.shared()).isNotEmpty;
    if (mounted) setState(() => _shared = shared);
  }

  Future<void> _toggle() async {
    final shared = _shared;
    final client = administratorClient(context);
    if (shared == null || client == null) return;
    setState(() => _shared = null);
    final changed = await _share(context, client, shared: !shared);
    if (mounted) setState(() => _shared = changed ? !shared : shared);
  }

  @override
  Widget build(BuildContext context) {
    final shared = _shared;
    return FocusableListTile(
      leading: const AppIcon(Symbols.gallery_thumbnail_rounded, fill: 1),
      title: Text(t.cinema.postersTitle),
      subtitle: Text(t.cinema.postersHint),
      trailing: IgnorePointer(
        child: ExcludeFocus(
          child: Switch(value: shared ?? false, onChanged: shared == null ? null : (_) {}),
        ),
      ),
      onTap: _toggle,
    );
  }
}
