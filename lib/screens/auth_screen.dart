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
import '../theme/aurora.dart';
import '../theme/mono_tokens.dart';
import '../utils/navigation_transitions.dart';
import '../widgets/language_choice.dart';
import '../widgets/poster_wall.dart';
import 'profile/profile_switch_screen.dart';
import 'profile/viewer_accounts.dart';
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
  ///
  /// Signing in leads to the profiles first: the account may already have
  /// several, and otherwise this is where the others get added.
  Future<void> _openSession() async {
    await syncViewerProfiles(context).timeout(const Duration(seconds: 8), onTimeout: () {});
    if (!mounted) return;
    await Navigator.push(context, fadeRoute(const ProfileSwitchScreen(requireSelection: true)));
    if (!mounted) return;
    unawaited(Navigator.pushReplacement(context, fadeRoute(const ProfileSessionScreen(initialPromptHandled: true))));
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final wide = size.width > 860;
    final tk = tokens(context);
    final content = _Entrance(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .start,
          children: [
            Row(
              children: [
                SvgPicture.asset('assets/lgscobra.svg', height: 40, excludeFromSemantics: true),
                const SizedBox(width: 12),
                Text(t.app.title, style: const TextStyle(fontSize: 17, fontWeight: .w700, letterSpacing: -0.2)),
              ],
            ),
            SizedBox(height: size.height < 700 ? 28 : 44),
            Text(
              t.cinema.welcomeTitle,
              style: TextStyle(
                fontSize: wide ? 46 : 34,
                height: 1.08,
                fontWeight: .w800,
                letterSpacing: -1.2,
                color: tk.text,
              ),
            ),
            const SizedBox(height: 14),
            Text(t.cinema.welcomeSubtitle, style: TextStyle(fontSize: 16, height: 1.45, color: tk.textMuted)),
            const SizedBox(height: 30),
            _buildAuthBody(),
            const SizedBox(height: 28),
            // There is no profile card to change the language from yet.
            const LanguageChoice(height: 52),
          ],
        ),
      ),
    );

    // The posters stay dark all over and sink into the page where the form is.
    final veil = LinearGradient(
      begin: wide ? Alignment.centerLeft : Alignment.bottomCenter,
      end: wide ? Alignment.centerRight : Alignment.topCenter,
      colors: [
        tk.bg.withValues(alpha: 0.97),
        tk.bg.withValues(alpha: 0.90),
        tk.bg.withValues(alpha: 0.55),
        tk.bg.withValues(alpha: 0.38),
      ],
      stops: wide ? const [0, 0.36, 0.62, 1] : const [0, 0.48, 0.74, 1],
    );
    final edges = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [tk.bg.withValues(alpha: 0.75), tk.bg.withValues(alpha: 0), tk.bg.withValues(alpha: 0), tk.bg],
      stops: const [0, 0.22, 0.72, 1],
    );

    return Focus(
      canRequestFocus: false,
      onKeyEvent: (_, event) => handleBackKeyNavigation(context, event),
      child: Scaffold(
        body: Stack(
          fit: StackFit.expand,
          children: [
            const AuroraGlow(),
            const PosterWall(),
            DecoratedBox(decoration: BoxDecoration(gradient: veil)),
            DecoratedBox(decoration: BoxDecoration(gradient: edges)),
            SafeArea(
              child: Align(
                alignment: wide ? Alignment.centerLeft : Alignment.bottomCenter,
                child: SingleChildScrollView(
                  padding: wide
                      ? EdgeInsets.symmetric(horizontal: (size.width * 0.075).clamp(48.0, 150.0), vertical: 32)
                      : const EdgeInsets.fromLTRB(24, 56, 24, 32),
                  child: content,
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

/// Lifts the form into place once, as the page opens.
class _Entrance extends StatelessWidget {
  const _Entrance({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 900),
      curve: Easing.emphasizedDecelerate,
      child: child,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(offset: Offset(0, 40 * (1 - value)), child: child),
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
