import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../focus/focusable_button.dart';
import '../../focus/focusable_wrapper.dart';
import '../../i18n/strings.g.dart';
import '../../profiles/active_profile_provider.dart';
import '../../profiles/builtin_avatar.dart';
import '../../profiles/profile.dart';
import '../../profiles/profile_avatar.dart';
import '../../profiles/profile_registry.dart';
import '../../profiles/viewer_history.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/app_logger.dart';
import '../../utils/navigation_transitions.dart';
import '../../utils/snackbar_helper.dart';
import '../../widgets/app_icon.dart';
import 'add_local_profile_screen.dart';
import 'avatar_picker_screen.dart';
import 'pin_entry_dialog.dart';
import 'pin_status_row.dart';
import 'profile_name_field.dart';
import 'profile_teardown.dart';
import 'viewer_accounts.dart';

/// Makes a profile, or changes [profile]: picture, name and PIN.
class ProfileEditorScreen extends StatefulWidget {
  const ProfileEditorScreen({super.key, this.profile});

  final Profile? profile;

  @override
  State<ProfileEditorScreen> createState() => _ProfileEditorScreenState();
}

class _ProfileEditorScreenState extends State<ProfileEditorScreen> {
  late final TextEditingController _name = TextEditingController(text: widget.profile?.displayName);
  final _nameFocus = FocusNode(debugLabel: 'ProfileEditor:Name');
  final _pinFocus = FocusNode(debugLabel: 'ProfileEditor:Pin');
  final _saveFocus = FocusNode(debugLabel: 'ProfileEditor:Save');
  late String? _avatar = widget.profile?.avatarThumbUrl;
  late String? _pinHash = widget.profile?.pinHash;
  bool _saving = false;

  bool get _isNew => widget.profile == null;
  bool get _canSave => !_saving && _name.text.trim().isNotEmpty;

  @override
  void dispose() {
    _name.dispose();
    _nameFocus.dispose();
    _pinFocus.dispose();
    _saveFocus.dispose();
    super.dispose();
  }

  Future<void> _changePhoto() async {
    final picked = await Navigator.of(context).push<String>(fadeRoute(AvatarPickerScreen(profile: widget.profile)));
    if (picked != null && mounted) setState(() => _avatar = picked);
  }

  Future<void> _setPin() async {
    final pin = await captureAndConfirmPin(
      context,
      onMismatch: (context) => showErrorSnackBar(context, t.profiles.pinsDontMatch),
    );
    if (pin == null || !mounted) return;
    setState(() => _pinHash = computePinHash(pin));
    _keepPinFocus();
  }

  void _clearPin() {
    setState(() => _pinHash = null);
    _keepPinFocus();
  }

  /// The PIN row swaps its button; the new one takes the focus over.
  void _keepPinFocus() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) _pinFocus.requestFocus();
  });

  Future<void> _save() async {
    if (!_canSave) return;
    final profile = widget.profile;
    final account = accountOf(context.read<ActiveProfileProvider>(), profile);
    if (account == null) {
      showErrorSnackBar(context, t.profiles.saveFailed);
      return;
    }
    setState(() => _saving = true);
    final viewers = viewerProfilesOf(context);
    final name = _name.text.trim();
    try {
      if (profile == null) {
        await viewers.create(connection: account, name: name, avatar: _avatar, pinHash: _pinHash);
      } else {
        // From the stored row: it may have changed since this page opened.
        final stored = (await context.read<ProfileRegistry>().list()).where((p) => p.id == profile.id).firstOrNull;
        if (stored is! LocalProfile) throw StateError('The profile is gone');
        await viewers.save(
          stored.copyWith(displayName: name, avatarThumbUrl: _avatar, pinHash: _pinHash),
          connection: account,
        );
      }
      if (!mounted) return;
      unawaited(syncViewerProfiles(context));
      Navigator.of(context).pop();
    } catch (error, stackTrace) {
      appLogger.w('Profile not saved', error: error, stackTrace: stackTrace);
      if (!mounted) return;
      setState(() => _saving = false);
      showErrorSnackBar(context, t.profiles.saveFailed);
    }
  }

  Future<void> _delete(Profile profile) async {
    final deleted = await confirmAndDeleteProfile(
      context,
      profile: profile,
      title: t.profiles.deleteProfileTitle,
      message: t.profiles.deleteViewerMessage(displayName: profile.displayName),
      confirmText: t.common.delete,
    );
    if (deleted && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final provider = context.watch<ActiveProfileProvider>();
    final profile = widget.profile;
    final compact = MediaQuery.sizeOf(context).width < 600;
    final name = _name.text.trim();
    // The first profile of an account goes with the account, by signing out.
    final canDelete =
        profile != null &&
        (ViewerHistory.isViewer(profile.id) ||
            provider.profiles.any((p) => p.id != profile.id && !ViewerHistory.isViewer(p.id)));

    // A stand-in drawn from the fields as they are typed.
    final preview = Profile.local(
      id: profile?.id ?? 'new',
      displayName: name.isEmpty ? '?' : name,
      avatarThumbUrl: _avatar ?? (_isNew ? BuiltinAvatar.forName(name).value : null),
      createdAt: DateTime.fromMillisecondsSinceEpoch(0),
    );
    final previewUrl = _avatar ?? (profile == null ? null : provider.avatarUrlFor(profile.id));

    return Scaffold(
      body: AuroraBackground(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: EdgeInsets.symmetric(horizontal: compact ? 24 : 48, vertical: 32),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Column(
                  mainAxisSize: .min,
                  crossAxisAlignment: .stretch,
                  children: [
                    Text(
                      _isNew ? t.profiles.createProfile : t.profiles.editProfile,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: compact ? 28 : 36, fontWeight: .w700, letterSpacing: -0.6),
                    ),
                    if (_isNew) ...[
                      const SizedBox(height: 10),
                      Text(
                        t.profiles.createHint,
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 15, height: 1.4, color: tk.textMuted),
                      ),
                    ],
                    const SizedBox(height: 32),
                    Center(
                      child: _PhotoButton(
                        onPressed: _changePhoto,
                        child: ProfileAvatar(profile: preview, avatarUrl: previewUrl, size: 136, showLockBadge: false),
                      ),
                    ),
                    const SizedBox(height: 32),
                    ProfileNameField(
                      controller: _name,
                      focusNode: _nameFocus,
                      hintText: t.profiles.profileNameLabel,
                      onChanged: () => setState(() {}),
                      onNavigateDown: _pinFocus.requestFocus,
                    ),
                    const SizedBox(height: 14),
                    _PinCard(
                      child: _pinHash == null
                          ? FocusableButton(
                              focusNode: _pinFocus,
                              useBackgroundFocus: true,
                              onPressed: _setPin,
                              child: TextButton(onPressed: _setPin, child: Text(t.profiles.setPin)),
                            )
                          : PinStatusRow(onChange: _setPin, onRemove: _clearPin, changeFocusNode: _pinFocus),
                    ),
                    const SizedBox(height: 30),
                    FocusableButton(
                      focusNode: _saveFocus,
                      onPressed: _canSave ? _save : null,
                      child: Opacity(
                        opacity: _canSave ? 1 : 0.45,
                        child: AuroraButton(
                          onPressed: _canSave ? _save : null,
                          expand: true,
                          child: Text(_isNew ? t.profiles.createProfile : t.common.save),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    FocusableButton(
                      useBackgroundFocus: true,
                      onPressed: _saving ? null : () => Navigator.of(context).pop(),
                      child: TextButton(
                        onPressed: _saving ? null : () => Navigator.of(context).pop(),
                        child: Text(t.common.cancel),
                      ),
                    ),
                    if (_isNew)
                      FocusableButton(
                        useBackgroundFocus: true,
                        onPressed: _useOtherAccount,
                        child: TextButton(
                          onPressed: _useOtherAccount,
                          child: Text(t.profiles.otherAccount, style: TextStyle(color: tk.textMuted)),
                        ),
                      )
                    else if (canDelete)
                      FocusableButton(
                        useBackgroundFocus: true,
                        onPressed: () => _delete(profile),
                        child: TextButton(
                          onPressed: () => _delete(profile),
                          child: Text(
                            t.profiles.deleteProfileButton,
                            style: TextStyle(color: Theme.of(context).colorScheme.error),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Someone with a login of their own keeps their history on the server.
  Future<void> _useOtherAccount() async {
    await Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => const AddLocalProfileScreen()));
  }
}

class _PinCard extends StatelessWidget {
  const _PinCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 14, 10, 10),
      decoration: BoxDecoration(
        color: tk.surface.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tk.outline),
      ),
      child: Column(
        crossAxisAlignment: .start,
        children: [
          Row(
            children: [
              AppIcon(Symbols.lock_rounded, fill: 1, size: 20, color: tk.accent),
              const SizedBox(width: 10),
              Text(
                t.profiles.pinProtectionLabel,
                style: TextStyle(fontSize: 15, fontWeight: .w600, color: tk.text),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(t.profiles.pinExplain, style: TextStyle(fontSize: 13, color: tk.textMuted)),
          const SizedBox(height: 4),
          Align(alignment: Alignment.centerRight, child: child),
        ],
      ),
    );
  }
}

/// The picture with a pencil at its edge.
class _PhotoButton extends StatelessWidget {
  const _PhotoButton({required this.onPressed, required this.child});

  final VoidCallback onPressed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return FocusableWrapper(
      autofocus: true,
      borderRadius: 100,
      descendantsAreFocusable: false,
      semanticLabel: t.profiles.changePhoto,
      onSelect: onPressed,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: onPressed,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              child,
              Positioned(
                right: 0,
                bottom: 0,
                child: Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: tk.aurora,
                    border: Border.all(color: tk.bg, width: 3),
                  ),
                  child: AppIcon(Symbols.edit_rounded, fill: 1, size: 19, color: tk.onAurora),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
