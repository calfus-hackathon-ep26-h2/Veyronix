import 'package:flutter/material.dart';

import 'core/auth/auth_service.dart';
import 'core/auth/session_controller.dart';
import 'core/realtime/realtime.dart';
import 'data/app_state.dart';
import 'data/sample_data.dart';
import 'models/models.dart';
import 'screens/auth/auth_screens.dart';
import 'screens/home_shell.dart';
import 'screens/splash_screen.dart';
import 'theme/colors.dart';
import 'theme/theme.dart';

/// Chat server. `--dart-define=HMS_REALTIME_URL=wss://…`; without it the
/// chat runs against an on-device simulation.
const realtimeUrl = String.fromEnvironment('HMS_REALTIME_URL');

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(HoldMyScopeApp(
    session: SessionController(
      auth: DemoAuthService(),
      store: SecureTokenStore(),
    ),
    realtime: (state, session) => realtimeUrl.isNotEmpty
        ? WebSocketRealtime(Uri.parse(realtimeUrl), token: () async {
            await session.ensureFresh();
            return session.bearer;
          })
        : DemoRealtime(
            peers: (wid) => [
              for (final p in state.ws(wid).participants)
                if (!p.isMe && !p.invited) DemoPeer(p.name, p.org),
            ],
          ),
  ));
}

class HoldMyScopeApp extends StatefulWidget {
  const HoldMyScopeApp(
      {super.key,
      required this.session,
      this.showSplash = true,
      this.realtime});
  final SessionController session;
  final bool showSplash;

  /// Opens the live chat channel for a signed-in account. Null in tests.
  final RealtimeTransport Function(AppState, SessionController)? realtime;

  @override
  State<HoldMyScopeApp> createState() => _HoldMyScopeAppState();
}

class _HoldMyScopeAppState extends State<HoldMyScopeApp> {
  final _nav = GlobalKey<NavigatorState>();

  /// Data for the signed-in account. Replaced on every sign-in and wiped on
  /// sign-out, so one account never sees another's data.
  AppState _state = _blank();
  String? _stateOwner;

  String? _pendingCode;
  List<String> _pendingTeammates = const [];

  static AppState _blank() => buildEmptyState(
        UserProfile(name: '', email: ''),
        const Company('—', '', '', '—', Hms.paper),
      );

  @override
  void initState() {
    super.initState();
    widget.session.addListener(_onSession);
    widget.session.restore();
  }

  @override
  void dispose() {
    widget.session.removeListener(_onSession);
    _state.detachRealtime();
    super.dispose();
  }

  void _onSession() {
    final s = widget.session;
    if (s.status == SessionStatus.signedOut && _stateOwner != null) {
      _state.detachRealtime();
      _state = _blank();
      _stateOwner = null;
      _nav.currentState?.popUntil((r) => r.isFirst);
    }
    if (s.status == SessionStatus.signedIn &&
        s.org != null &&
        !s.needsProfile &&
        _stateOwner != s.user!.id) {
      _state.detachRealtime();
      _state = _stateFor(s.user!, s.org!);
      _stateOwner = s.user!.id;
      final rt = widget.realtime;
      if (rt != null) _state.attachRealtime(rt(_state, s));
    }
    setState(() {});
  }

  AppState _stateFor(AuthUser user, OrgChoice org) {
    if (user.email == demoEmail) return AppState.sample();
    final state = buildEmptyState(
      UserProfile(
          name: user.name,
          email: user.email,
          title: user.title,
          phone: formatPhone(user.phone)),
      Company(org.name, org.industry, 'Organization',
          org.name.isEmpty ? '?' : org.name[0].toUpperCase(), Hms.orange),
    );
    if (_pendingCode != null) state.joinWorkspace(_pendingCode!);
    for (final e in _pendingTeammates) {
      state.inviteToOrg(e, OrgRole.member);
    }
    _pendingCode = null;
    _pendingTeammates = const [];
    return state;
  }

  Future<void> _onboard(
      OrgChoice org, String? code, List<String> teammates) async {
    if (code != null && !knownInviteCodes.contains(code.toUpperCase())) {
      throw 'We could not find invite code ${code.toUpperCase()}. Check it with whoever sent it, or leave it empty for now.';
    }
    _pendingCode = code;
    _pendingTeammates = teammates;
    await widget.session.chooseOrganization(org);
  }

  @override
  Widget build(BuildContext context) {
    final gate = AuthGate(onOnboard: _onboard);
    return SessionScope(
      session: widget.session,
      child: AppScope(
        state: _state,
        child: MaterialApp(
          title: 'HoldMyScope',
          debugShowCheckedModeBanner: false,
          theme: buildTheme(),
          navigatorKey: _nav,
          builder: (context, child) => Stack(
            children: [
              child!,
              if (widget.session.status == SessionStatus.expired)
                Overlay(initialEntries: [
                  OverlayEntry(builder: (_) => const ReauthOverlay()),
                ]),
            ],
          ),
          home: widget.showSplash ? SplashScreen(next: gate) : gate,
        ),
      ),
    );
  }
}

/// Shows sign-in, profile setup, onboarding or the app, depending on the
/// session. Pushed sign-in pages sit above this and close once it switches.
class AuthGate extends StatelessWidget {
  const AuthGate({super.key, required this.onOnboard});
  final Future<void> Function(OrgChoice, String?, List<String>) onOnboard;

  @override
  Widget build(BuildContext context) {
    final s = SessionScope.of(context);
    return switch (s.status) {
      SessionStatus.restoring => const Scaffold(
          backgroundColor: Hms.ink,
          body: Center(child: CircularProgressIndicator(color: Hms.orange)),
        ),
      SessionStatus.signedOut => const WelcomeScreen(),
      _ when s.needsProfile => const ProfileSetupScreen(),
      _ when s.needsOrganization => OnboardingScreen(onDone: onOnboard),
      // Expired keeps the app on screen; the overlay asks to sign in again.
      _ => const HomeShell(),
    };
  }
}
