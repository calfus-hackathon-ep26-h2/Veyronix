import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'auth_service.dart';
import 'pkce.dart';

/// Where the session is kept between launches.
abstract class TokenStore {
  Future<String?> read();
  Future<void> write(String value);
  Future<void> delete();
}

/// Keychain (iOS) / Keystore-backed storage (Android).
class SecureTokenStore implements TokenStore {
  static const _key = 'hms.session';
  final _storage = const FlutterSecureStorage();

  @override
  Future<String?> read() async {
    try {
      return await _storage.read(key: _key);
    } catch (_) {
      return null; // Corrupt or unavailable storage: treat as signed out.
    }
  }

  @override
  Future<void> write(String value) => _storage.write(key: _key, value: value);

  @override
  Future<void> delete() => _storage.delete(key: _key);
}

/// For tests.
class MemoryTokenStore implements TokenStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String v) async => value = v;
  @override
  Future<void> delete() async => value = null;
}

enum SessionStatus { restoring, signedOut, signedIn, expired }

/// Steps of the secure sign-in after the SMS code is entered, in order.
/// The sign-in screen shows each one as it completes.
enum SignInStep {
  /// The provider accepted the SMS code and issued an authorization code.
  codeVerified,

  /// The `state` echoed by the provider matches the one this app sent.
  stateChecked,

  /// The authorization code was exchanged using the PKCE verifier.
  codeExchanged,

  /// Tokens are in secure storage and the session is running.
  tokensStored,
}

/// The organization chosen during onboarding.
class OrgChoice {
  const OrgChoice(this.name, this.industry);
  final String name;
  final String industry;
}

/// Owns sign-in state: restores it on launch, refreshes tokens before they
/// expire, and ends the session cleanly on sign-out or expiry.
class SessionController extends ChangeNotifier {
  SessionController({required this.auth, required this.store});

  final AuthService auth;
  final TokenStore store;

  SessionStatus status = SessionStatus.restoring;
  AuthUser? user;
  Tokens? _tokens;
  OrgChoice? org;

  /// Kept after sign-out or expiry so the phone screen can be pre-filled.
  String? lastPhone;

  /// The sign-in attempt in progress: number and its PKCE pair.
  String? _pendingPhone;
  PkcePair? _pkce;

  /// Number the last code was sent to (E.164), while a sign-in is open.
  String? get pendingPhone => _pendingPhone;

  Timer? _ticker;

  DateTime? get accessExpiresAt => _tokens?.accessExpiresAt;

  /// A brand-new phone account must add a name before anything else.
  bool get needsProfile =>
      status == SessionStatus.signedIn && !(user?.hasProfile ?? true);

  /// After the profile, a new account creates or joins an organization.
  bool get needsOrganization =>
      status == SessionStatus.signedIn && !needsProfile && org == null;

  /// Header value for API calls. Null when signed out.
  String? get bearer =>
      _tokens == null ? null : 'Bearer ${_tokens!.accessToken}';

  Future<void> restore() async {
    final raw = await store.read();
    if (raw == null) return _setSignedOut();
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final saved = Tokens.fromJson(j['tokens'] as Map<String, dynamic>);
      user = AuthUser.fromJson(j['user'] as Map<String, dynamic>);
      lastPhone = user!.phone.isEmpty ? null : user!.phone;
      final o = j['org'] as Map<String, dynamic>?;
      org = o == null
          ? null
          : OrgChoice(o['name'] as String, o['industry'] as String);
      if (saved.refreshExpiresAt.isBefore(DateTime.now())) {
        await store.delete();
        return _setSignedOut();
      }
      _tokens = await auth.refresh(saved.refreshToken);
      await _persist();
      _start();
    } catch (_) {
      await store.delete();
      _setSignedOut();
    }
  }

  /// Starts a sign-in for [phone] (E.164): creates a fresh PKCE pair and
  /// asks the provider to text a one-time code. Calling it again sends a new
  /// code and invalidates the previous attempt.
  Future<void> requestCode(String phone) async {
    final pkce = PkcePair.generate();
    await auth.startPhoneSignIn(
      phone: phone,
      challenge: pkce.challenge,
      state: pkce.state,
      nonce: pkce.nonce,
    );
    _pkce = pkce;
    _pendingPhone = phone;
    lastPhone = phone;
    notifyListeners();
  }

  /// Proves the SMS [code] and completes the sign-in: checks the returned
  /// `state`, exchanges the authorization code with the PKCE verifier, and
  /// stores the tokens. [onStep] reports each completed [SignInStep].
  ///
  /// Throws [AuthException] with a message safe to show.
  Future<void> verifyCode(String code,
      {void Function(SignInStep step)? onStep}) async {
    final phone = _pendingPhone;
    final pkce = _pkce;
    if (phone == null || pkce == null) {
      throw const AuthException('Start again: enter your number.');
    }
    final grant = await auth.verifyPhoneCode(phone: phone, code: code);
    onStep?.call(SignInStep.codeVerified);
    if (grant.state != pkce.state) {
      _pkce = null;
      throw const AuthException('Sign-in could not be verified. Start again.');
    }
    onStep?.call(SignInStep.stateChecked);
    final r =
        await auth.exchangeCode(code: grant.code, verifier: pkce.verifier);
    _pkce = null;
    _pendingPhone = null;
    onStep?.call(SignInStep.codeExchanged);
    await _begin(r, keepOrg: org != null && user?.id == r.user.id);
    onStep?.call(SignInStep.tokensStored);
  }

  /// Saves the name (and optional job title) of a new account.
  Future<void> completeProfile(
      {required String name, String title = ''}) async {
    final u = user;
    if (u == null) return;
    user = await auth
        .saveProfile(u.copyWith(name: name.trim(), title: title.trim()));
    await _persist();
    notifyListeners();
  }

  Future<void> _begin(AuthResult r, {required bool keepOrg}) async {
    final sameUser = user?.id == r.user.id;
    user = r.user;
    lastPhone = r.user.phone.isEmpty ? null : r.user.phone;
    _tokens = r.tokens;
    if (!keepOrg && !sameUser) org = null;
    // The demo account already belongs to an organization.
    if (r.user.email == 'demo@pixelco.in') {
      org ??= const OrgChoice('Pixel & Co', 'Digital agency');
    }
    await _persist();
    _start();
  }

  Future<void> chooseOrganization(OrgChoice o) async {
    org = o;
    await _persist();
    notifyListeners();
  }

  /// Call before an important request. Refreshes if the token is about to
  /// expire. Returns false when the session could not be kept.
  Future<bool> ensureFresh() async {
    final t = _tokens;
    if (t == null) return false;
    if (t.accessExpiresAt.difference(DateTime.now()) >
        const Duration(minutes: 1)) {
      return true;
    }
    try {
      _tokens = await auth.refresh(t.refreshToken);
      await _persist();
      return true;
    } on AuthException {
      expire();
      return false;
    }
  }

  /// The session can no longer be refreshed. The app keeps its screens
  /// and asks the same person to sign in again.
  void expire() {
    _ticker?.cancel();
    _tokens = null;
    store.delete();
    status = SessionStatus.expired;
    notifyListeners();
  }

  /// Signs out: revokes the refresh token and wipes stored credentials.
  Future<void> signOut() async {
    _ticker?.cancel();
    final t = _tokens;
    _tokens = null;
    if (t != null) {
      try {
        await auth.revoke(t.refreshToken);
      } catch (_) {
        // Still sign out locally if the server can't be reached.
      }
    }
    await store.delete();
    user = null;
    org = null;
    _setSignedOut();
  }

  void _start() {
    status = SessionStatus.signedIn;
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 30), (_) => ensureFresh());
    notifyListeners();
  }

  void _setSignedOut() {
    status = SessionStatus.signedOut;
    notifyListeners();
  }

  Future<void> _persist() => store.write(jsonEncode({
        'user': user!.toJson(),
        'tokens': _tokens!.toJson(),
        'org':
            org == null ? null : {'name': org!.name, 'industry': org!.industry},
      }));

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }
}

class SessionScope extends InheritedNotifier<SessionController> {
  const SessionScope(
      {super.key, required SessionController session, required super.child})
      : super(notifier: session);

  static SessionController of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SessionScope>()!.notifier!;

  static SessionController read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<SessionScope>()!.notifier!;
}
