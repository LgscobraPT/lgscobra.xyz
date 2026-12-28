import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../connection/connection.dart';
import '../../exceptions/media_server_exceptions.dart';
import '../../focus/focusable_button.dart';
import '../../focus/focusable_text_field.dart';
import '../../i18n/strings.g.dart';
import '../../profiles/active_profile_provider.dart';
import '../../profiles/profile.dart';
import '../../profiles/profile_connection_registry.dart';
import '../../profiles/profile_registry.dart';
import '../../profiles/viewer_profiles.dart';
import '../../providers/multi_server_provider.dart';
import '../../services/jellyfin_auth_service.dart';
import '../../services/jellyfin_client.dart';
import '../../services/multi_server_manager.dart';
import '../../services/sign_in_posters.dart';
import '../../services/storage_service.dart';
import '../../utils/app_logger.dart';
import '../../utils/app_version.dart';
import '../../utils/device_identity.dart';
import '../../utils/snackbar_helper.dart';
import '../../services/jellyfin_auth_header.dart';
import 'profile_teardown.dart';

/// The server account [profile] watches with; without a profile, or when it
/// has none, the account of any profile on this device.
JellyfinConnection? accountOf(ActiveProfileProvider profiles, [Profile? profile]) {
  for (final id in [?profile?.id, ?profiles.activeId, ...profiles.profiles.map((p) => p.id)]) {
    for (final link in profiles.connectionsByProfile[id] ?? const []) {
      if (profiles.connectionsById[link.connectionId] case final JellyfinConnection account) return account;
    }
    if (id == profile?.id && profiles.connectionsByProfile[id]?.isNotEmpty == true) break;
  }
  return null;
}

ViewerProfiles viewerProfilesOf(BuildContext context) => ViewerProfiles(
  registry: context.read<ProfileRegistry>(),
  links: context.read<ProfileConnectionRegistry>(),
  prefs: context.read<StorageService>().prefs,
);

/// The client for [account], connecting it first if no profile is open yet.
Future<JellyfinClient?> clientFor(BuildContext context, JellyfinConnection account) =>
    _connect(context.read<MultiServerProvider>().serverManager, account);

Future<JellyfinClient?> _connect(MultiServerManager servers, JellyfinConnection account) async {
  final live = servers.getJellyfinClientByCompoundId(account.id);
  if (live != null) return live;
  await servers.addJellyfinConnection(account);
  return servers.getJellyfinClientByCompoundId(account.id);
}

/// Brings profiles made or changed on the account's other devices here, and
/// sends the edits made here. Being offline only postpones it.
Future<void> syncViewerProfiles(BuildContext context) async {
  final profiles = context.read<ActiveProfileProvider>();
  final account = accountOf(profiles);
  if (account == null) return;
  final viewers = viewerProfilesOf(context);
  try {
    // Read now: the page that asked may be gone before the answer is here.
    final servers = context.read<MultiServerProvider>().serverManager;
    Future<List<Profile>> exchange() async {
      final client = await _connect(servers, account);
      if (client == null) return const [];
      unawaited(SignInPosters.refresh(client));
      return viewers.sync(client, account);
    }

    List<Profile> removed;
    try {
      removed = await exchange();
    } on MediaServerHttpException catch (error) {
      if (error.type != MediaServerHttpErrorType.cancelled) rethrow;
      // Before a profile is open, an edit to one makes the servers reconnect
      // and closes the client under the request that was sending it.
      await Future<void>.delayed(const Duration(milliseconds: 500));
      removed = await exchange();
    }
    for (final profile in removed) {
      // Someone is watching with it here; it goes the next time.
      if (profile.id == profiles.activeId) continue;
      if (!context.mounted) return;
      await deleteProfile(context, profile);
    }
  } catch (error, stackTrace) {
    appLogger.w('Profiles not synced with the server', error: error, stackTrace: stackTrace);
  }
}

/// Clears [profile]'s PIN for whoever knows the account's password. Returns
/// the unlocked profile, or null if they gave up.
Future<Profile?> resetForgottenPin(BuildContext context, Profile profile) async {
  final account = accountOf(context.read<ActiveProfileProvider>(), profile);
  if (account == null || profile is! LocalProfile) return null;
  final viewers = viewerProfilesOf(context);
  final confirmed = await showDialog<bool>(
    context: context,
    useRootNavigator: true,
    builder: (_) => _AccountPasswordDialog(account: account),
  );
  if (confirmed != true) return null;
  final unlocked = profile.copyWith(pinHash: null);
  await viewers.save(unlocked, connection: account);
  if (context.mounted) {
    showSuccessSnackBar(context, t.profiles.pinRemoved);
    unawaited(syncViewerProfiles(context));
  }
  return unlocked;
}

class _AccountPasswordDialog extends StatefulWidget {
  const _AccountPasswordDialog({required this.account});

  final JellyfinConnection account;

  @override
  State<_AccountPasswordDialog> createState() => _AccountPasswordDialogState();
}

class _AccountPasswordDialogState extends State<_AccountPasswordDialog> {
  final _password = TextEditingController();
  final _passwordFocus = FocusNode(debugLabel: 'AccountPassword:Field');
  final _confirmFocus = FocusNode(debugLabel: 'AccountPassword:Confirm');
  bool _checking = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    _passwordFocus.dispose();
    _confirmFocus.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    if (_checking) return;
    setState(() {
      _checking = true;
      _error = null;
    });
    String? error;
    try {
      final identity = await DeviceIdentityService.resolve();
      final auth = JellyfinConnectionAuthService(
        clientName: jellyfinClientName(identity),
        clientVersion: (await AppVersion.current()).versionOrUnknown,
        deviceName: jellyfinDeviceName(identity),
      );
      if (!await auth.verifyPassword(widget.account, _password.text)) error = t.profiles.wrongPassword;
    } catch (e, stackTrace) {
      appLogger.w('Account password could not be checked', error: e, stackTrace: stackTrace);
      error = t.profiles.passwordCheckFailed;
    }
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _checking = false;
      _error = error;
    });
    _password.selection = TextSelection(baseOffset: 0, extentOffset: _password.text.length);
    // The field was disabled during the check, which took its focus.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _passwordFocus.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(t.profiles.forgotPin),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .start,
          children: [
            Text(t.profiles.forgotPinMessage(user: widget.account.userName)),
            const SizedBox(height: 16),
            FocusableTextField(
              controller: _password,
              focusNode: _passwordFocus,
              autofocus: true,
              obscureText: true,
              enabled: !_checking,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(hintText: t.profiles.accountPassword, errorText: _error),
              onSubmitted: (_) => _check(),
              onNavigateDown: _confirmFocus.requestFocus,
            ),
          ],
        ),
      ),
      actions: [
        FocusableButton(
          useBackgroundFocus: true,
          onPressed: _checking ? null : () => Navigator.of(context).pop(false),
          child: TextButton(
            onPressed: _checking ? null : () => Navigator.of(context).pop(false),
            child: Text(t.common.cancel),
          ),
        ),
        FocusableButton(
          focusNode: _confirmFocus,
          useBackgroundFocus: true,
          onPressed: _checking ? null : _check,
          child: FilledButton(onPressed: _checking ? null : _check, child: Text(t.profiles.removePinAction)),
        ),
      ],
    );
  }
}
