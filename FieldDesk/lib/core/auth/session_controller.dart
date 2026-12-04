import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'auth_service.dart';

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

  /// Kept after expiry so the sign-in form can be pre-filled.
  String? lastEmail;

  Timer? _ticker;

  DateTime? get accessExpiresAt => _tokens?.accessExpiresAt;
  bool get needsOrganization => status == SessionStatus.signedIn && org == null;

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
      lastEmail = user!.email;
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

  Future<void> signIn(String email, String password) async {
    final r = await auth.signIn(email, password);
    await _begin(r, keepOrg: org != null && user?.email == r.user.email);
  }

  Future<void> signUp(
      {required String name,
      required String email,
      required String password}) async {
    final r = await auth.signUp(name: name, email: email, password: password);
    org = null;
    await _begin(r, keepOrg: false);
  }

  Future<void> _begin(AuthResult r, {required bool keepOrg}) async {
    final sameUser = user?.email == r.user.email;
    user = r.user;
    lastEmail = r.user.email;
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
