import 'dart:convert';
import 'dart:math';

/// Tokens issued by the identity provider.
class Tokens {
  const Tokens({
    required this.accessToken,
    required this.refreshToken,
    required this.accessExpiresAt,
    required this.refreshExpiresAt,
  });
  final String accessToken;
  final String refreshToken;
  final DateTime accessExpiresAt;
  final DateTime refreshExpiresAt;

  Map<String, Object> toJson() => {
        'access': accessToken,
        'refresh': refreshToken,
        'accessExp': accessExpiresAt.toIso8601String(),
        'refreshExp': refreshExpiresAt.toIso8601String(),
      };

  static Tokens fromJson(Map<String, dynamic> j) => Tokens(
        accessToken: j['access'] as String,
        refreshToken: j['refresh'] as String,
        accessExpiresAt: DateTime.parse(j['accessExp'] as String),
        refreshExpiresAt: DateTime.parse(j['refreshExp'] as String),
      );
}

class AuthUser {
  const AuthUser({required this.name, required this.email, this.title = ''});
  final String name;
  final String email;
  final String title;

  Map<String, Object> toJson() =>
      {'name': name, 'email': email, 'title': title};

  static AuthUser fromJson(Map<String, dynamic> j) => AuthUser(
        name: j['name'] as String,
        email: j['email'] as String,
        title: (j['title'] as String?) ?? '',
      );
}

class AuthResult {
  const AuthResult(this.user, this.tokens);
  final AuthUser user;
  final Tokens tokens;
}

/// A user-facing auth failure. [message] is safe to show.
class AuthException implements Exception {
  const AuthException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// What the app needs from an identity provider.
///
/// Production: implement with OIDC Authorization Code + PKCE against the
/// backend's provider (e.g. via flutter_appauth). The app never sees
/// passwords there; sign-in happens in the provider's own page.
abstract class AuthService {
  Future<AuthResult> signIn(String email, String password);
  Future<AuthResult> signUp(
      {required String name, required String email, required String password});

  /// Always completes the same way, whether or not the account exists,
  /// so the screen cannot reveal who has an account.
  Future<void> requestPasswordReset(String email);

  /// Swaps a refresh token for new tokens. Throws [AuthException] when the
  /// refresh token is no longer valid.
  Future<Tokens> refresh(String refreshToken);

  Future<void> revoke(String refreshToken);
}

/// In-memory stand-in for the identity provider, for development only.
/// Holds the demo account plus anyone who signs up this run.
class DemoAuthService implements AuthService {
  DemoAuthService({
    this.accessLifetime = const Duration(minutes: 15),
    this.refreshLifetime = const Duration(days: 7),
    this.latency = const Duration(milliseconds: 500),
    Map<String, ({AuthUser user, String password})>? users,
  }) : _users = users ??
            {
              'demo@pixelco.in': (
                user: const AuthUser(
                    name: 'Aarav Kapoor',
                    email: 'demo@pixelco.in',
                    title: 'Account lead'),
                password: 'Demo@1234',
              ),
            };

  final Duration accessLifetime;
  final Duration refreshLifetime;
  final Duration latency;
  final Map<String, ({AuthUser user, String password})> _users;

  /// refresh token -> (email, expiry)
  final Map<String, (String, DateTime)> _refresh = {};
  final Set<String> _revoked = {};
  final _rng = Random.secure();

  String _token() =>
      base64Url.encode(List<int>.generate(32, (_) => _rng.nextInt(256)));

  Tokens _issue(String email) {
    final now = DateTime.now();
    final t = Tokens(
      accessToken: _token(),
      refreshToken: _token(),
      accessExpiresAt: now.add(accessLifetime),
      refreshExpiresAt: now.add(refreshLifetime),
    );
    _refresh[t.refreshToken] = (email, t.refreshExpiresAt);
    return t;
  }

  @override
  Future<AuthResult> signIn(String email, String password) async {
    await Future<void>.delayed(latency);
    final u = _users[email.trim().toLowerCase()];
    if (u == null || u.password != password) {
      // Same message either way: don't reveal which part was wrong.
      throw const AuthException('Email or password is incorrect.');
    }
    return AuthResult(u.user, _issue(u.user.email));
  }

  @override
  Future<AuthResult> signUp(
      {required String name,
      required String email,
      required String password}) async {
    await Future<void>.delayed(latency);
    final key = email.trim().toLowerCase();
    if (_users.containsKey(key)) {
      throw const AuthException(
          'An account with this email already exists. Sign in instead.');
    }
    final user = AuthUser(name: name.trim(), email: key);
    _users[key] = (user: user, password: password);
    return AuthResult(user, _issue(key));
  }

  @override
  Future<void> requestPasswordReset(String email) =>
      Future<void>.delayed(latency);

  @override
  Future<Tokens> refresh(String refreshToken) async {
    await Future<void>.delayed(latency ~/ 5);
    if (_revoked.contains(refreshToken)) {
      throw const AuthException(
          'Your session has ended. Please sign in again.');
    }
    final entry = _refresh.remove(refreshToken);
    _revoked.add(refreshToken); // Refresh tokens are single-use.
    // Unknown here (e.g. after an app restart) is accepted only for a
    // well-formed token: the demo provider forgets its state on restart.
    if (entry == null && refreshToken.length < 40) {
      throw const AuthException(
          'Your session has ended. Please sign in again.');
    }
    if (entry != null && entry.$2.isBefore(DateTime.now())) {
      throw const AuthException(
          'Your session has ended. Please sign in again.');
    }
    return _issue(entry?.$1 ?? '');
  }

  @override
  Future<void> revoke(String refreshToken) async {
    _refresh.remove(refreshToken);
    _revoked.add(refreshToken);
  }
}
