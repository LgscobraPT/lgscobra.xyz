import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:provider/provider.dart';
import '../connection/connection.dart';
import '../database/app_database.dart';
import '../profiles/plex_home_service.dart';
import '../profiles/profile.dart';
import '../i18n/strings.g.dart';
import '../focus/key_event_utils.dart';
import '../navigation/profile_session_screen.dart';
import '../utils/navigation_transitions.dart';
import 'settings/add_jellyfin_screen.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({
    super.key,
    this.initialErrorMessage,
    this.initializeServices = true,
    this.databaseRecoveryRequired = false,
  });

  final String? initialErrorMessage;
  final bool initializeServices;
  final bool databaseRecoveryRequired;
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  String? _errorMessage;
  Future<void>? _recoveryAcknowledgement;
  bool _recoveryAcknowledged = false;

  @override
  void initState() {
    super.initState();
    _errorMessage = widget.initialErrorMessage;
  }

  Future<bool> _prepareDatabaseRecoveryForSignIn() async {
    if (!widget.databaseRecoveryRequired || _recoveryAcknowledged) return true;
    final acknowledgement = _recoveryAcknowledgement ??= context
        .read<AppDatabase>()
        .acknowledgeTvosDatabaseRecoveryRequired();
    try {
      await acknowledgement;
      _recoveryAcknowledged = true;
      if (mounted) setState(() => _errorMessage = null);
      return mounted;
    } catch (_) {
      _recoveryAcknowledgement = null;
      if (mounted) setState(() => _errorMessage = t.auth.localDataRecoveryRequired);
      return false;
    }
  }

  /// The connection persisted and the manager registered the client;
  /// [MainScreen] reads the active client from the server provider.
  void _openSession() {
    if (!mounted) return;
    unawaited(Navigator.pushReplacement(context, fadeRoute(const ProfileSessionScreen())));
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final wide = size.width > 700;
    final compact = size.height < 640;
    final form = ConstrainedBox(constraints: const BoxConstraints(maxWidth: 400), child: _buildAuthBody());

    return Focus(
      canRequestFocus: false,
      onKeyEvent: (_, event) => handleBackKeyNavigation(context, event),
      child: Scaffold(
        body: Stack(
          fit: StackFit.expand,
          children: [
            const _CobraBackdrop(),
            SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: wide
                      ? Row(
                          mainAxisAlignment: .center,
                          children: [
                            Flexible(child: _Brand(markHeight: compact ? 160 : 260)),
                            const SizedBox(width: 72),
                            Flexible(child: form),
                          ],
                        )
                      : Column(
                          mainAxisSize: .min,
                          children: [
                            _Brand(markHeight: compact ? 90 : 150),
                            SizedBox(height: compact ? 24 : 40),
                            form,
                          ],
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAuthBody() {
    return Column(
      mainAxisSize: .min,
      crossAxisAlignment: .stretch,
      children: [
        AddJellyfinScreen(embedded: true, beforeSignIn: _prepareDatabaseRecoveryForSignIn, onSignedIn: _openSession),
        if (_errorMessage != null) ...[
          const SizedBox(height: 16),
          Text(
            _errorMessage!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
            textAlign: TextAlign.center,
          ),
        ],
      ],
    );
  }
}

/// The logo, lit from behind, over the app name.
class _Brand extends StatelessWidget {
  final double markHeight;

  const _Brand({required this.markHeight});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: .min,
      children: [
        SvgPicture.asset('assets/lgscobra.svg', height: markHeight, excludeFromSemantics: true),
        const SizedBox(height: 20),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            t.app.title,
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: .w800, letterSpacing: -0.5),
          ),
        ),
      ],
    );
  }
}

/// Theme background with two accent glows and the logo struck across it,
/// oversized and faint. Built from theme colours so every theme suits it.
class _CobraBackdrop extends StatelessWidget {
  const _CobraBackdrop();

  @override
  Widget build(BuildContext context) {
    // Turned a little towards violet: the raw accent over navy reads as teal.
    final base = HSLColor.fromColor(Theme.of(context).colorScheme.primary);
    final accent = base.withHue((base.hue + 22) % 360).toColor();
    final clear = accent.withValues(alpha: 0);
    final height = MediaQuery.sizeOf(context).height;
    return ExcludeSemantics(
      child: ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(-0.7, -0.8),
                  radius: 1.3,
                  colors: [accent.withValues(alpha: 0.20), clear],
                ),
              ),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(1, 1.1),
                  radius: 1.1,
                  colors: [accent.withValues(alpha: 0.12), clear],
                ),
              ),
            ),
            Positioned(
              right: -height * 0.18,
              top: -height * 0.2,
              child: Opacity(opacity: 0.06, child: SvgPicture.asset('assets/lgscobra.svg', height: height * 1.4)),
            ),
          ],
        ),
      ),
    );
  }
}

@visibleForTesting
/// The profile to auto-select after sign-in: the account's only Plex Home
/// user, unless it is PIN-protected. A bare activation skips the PIN check
/// the picker performs, and the first bind of the session may reuse a cached
/// user token — after an in-app logout, the one the previous session minted —
/// so a protected user must be picked (and its PIN entered) explicitly.
Profile? initialPlexHomeProfileFromCache(PlexHomeService plexHome, PlexAccountConnection accountConn) {
  final users = plexHome.current[accountConn.id];
  if (users == null || users.length != 1 || users.single.protected) return null;
  return Profile.virtualPlexHome(connectionId: accountConn.id, homeUser: users.single);
}

@visibleForTesting
bool shouldPromptForInitialProfileSelection({
  required Profile? activeProfile,
  required bool hasProfiles,
  required bool accountHasHomeUsers,
  required bool requireProfileSelectionOnOpen,
}) {
  return requireProfileSelectionOnOpen || (activeProfile == null && (hasProfiles || accountHasHomeUsers));
}
