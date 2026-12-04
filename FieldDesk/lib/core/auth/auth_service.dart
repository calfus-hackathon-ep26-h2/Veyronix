/// Identity-provider contract and its on-device demo implementation.
///
/// Layer: core / auth (data side). [SessionController] is the only caller.
/// Sign-in is phone-based: the provider texts a one-time code, the app
/// proves the code, receives an authorization code, and exchanges it for
/// tokens with its PKCE verifier (OIDC Authorization Code Flow + PKCE). The
/// app never handles a password.
library;

import 'dart:convert';
import 'dart:math';

import 'pkce.dart';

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

  /// Serialised form kept in secure storage.
  Map<String, Object> toJson() => {
        'access': accessToken,
        'refresh': refreshToken,
        'accessExp': accessExpiresAt.toIso8601String(),
        'refreshExp': refreshExpiresAt.toIso8601String(),
      };

  /// Reads the form written by [toJson].
  static Tokens fromJson(Map<String, dynamic> j) => Tokens(
        accessToken: j['access'] as String,
        refreshToken: j['refresh'] as String,
        accessExpiresAt: DateTime.parse(j['accessExp'] as String),
        refreshExpiresAt: DateTime.parse(j['refreshExp'] as String),
      );
}

/// The signed-in person, as the identity provider knows them.
class AuthUser {
  const AuthUser({
    required this.name,
    this.email = '',
    this.phone = '',
    this.title = '',
  });
  final String name;
  final String email;

  /// E.164, e.g. `+919820011223`.
  final String phone;
  final String title;

  /// Stable key for this account on the device (phone first, then email).
  String get id => phone.isNotEmpty ? phone : email;

  /// New phone accounts have no name until profile setup is done.
  bool get hasProfile => name.trim().isNotEmpty;

  /// Returns a copy with the profile fields replaced.
  AuthUser copyWith({String? name, String? title}) => AuthUser(
        name: name ?? this.name,
        email: email,
        phone: phone,
        title: title ?? this.title,
      );

  /// Serialised form kept in secure storage.
  Map<String, Object> toJson() =>
      {'name': name, 'email': email, 'phone': phone, 'title': title};

  /// Reads the form written by [toJson]; older sessions had no phone.
  static AuthUser fromJson(Map<String, dynamic> j) => AuthUser(
        name: j['name'] as String,
        email: (j['email'] as String?) ?? '',
        phone: (j['phone'] as String?) ?? '',
        title: (j['title'] as String?) ?? '',
      );
}

/// A successful code exchange.
class AuthResult {
  const AuthResult(this.user, this.tokens, {this.isNew = false});
  final AuthUser user;
  final Tokens tokens;

  /// True the first time this phone number signs in.
  final bool isNew;
}

/// What the provider returns to the redirect URI after the code is proven.
class AuthorizationGrant {
  const AuthorizationGrant({required this.code, required this.state});

  /// One-time authorization code, valid for one exchange.
  final String code;

  /// Echo of the `state` sent with the request; the app must compare it.
  final String state;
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
/// Production: implement against the backend's OIDC provider (for example
/// with flutter_appauth). The SMS code is entered on the provider's page or
/// its API; the app only ever sees the authorization code and tokens.
abstract class AuthService {
  /// Opens an authorization request bound to the PKCE [challenge] and texts
  /// a one-time code to [phone] (E.164).
  Future<void> startPhoneSignIn({
    required String phone,
    required String challenge,
    required String state,
    required String nonce,
  });

  /// Proves the SMS [code] for [phone]. Returns the authorization grant that
  /// the provider would send to the redirect URI.
  Future<AuthorizationGrant> verifyPhoneCode({
    required String phone,
    required String code,
  });

  /// Swaps the authorization [code] for tokens. Fails unless [verifier]
  /// matches the challenge sent with the request.
  Future<AuthResult> exchangeCode({
    required String code,
    required String verifier,
  });

  /// Saves the name and job title of a newly created account.
  Future<AuthUser> saveProfile(AuthUser user);

  /// Swaps a refresh token for new tokens. Throws [AuthException] when the
  /// refresh token is no longer valid.
  Future<Tokens> refresh(String refreshToken);

  /// Revokes a refresh token (sign-out).
  Future<void> revoke(String refreshToken);
}

/// Normalises an Indian mobile number typed in any common way to E.164.
/// Returns null when it is not a valid 10-digit mobile number.
String? toE164India(String input) {
  var digits = input.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.length == 12 && digits.startsWith('91')) {
    digits = digits.substring(2);
  }
  if (digits.length == 11 && digits.startsWith('0')) {
    digits = digits.substring(1);
  }
  if (!RegExp(r'^[6-9][0-9]{9}$').hasMatch(digits)) return null;
  return '+91$digits';
}

/// Formats an E.164 Indian number for display: `+91 98200 11223`.
String formatPhone(String e164) {
  if (!e164.startsWith('+91') || e164.length != 13) return e164;
  final d = e164.substring(3);
  return '+91 ${d.substring(0, 5)} ${d.substring(5)}';
}

/// In-memory stand-in for the identity provider, for development only.
///
/// Every number gets the code [fixedCode] so the prototype can be tried
/// without SMS. The PKCE and state checks are the real ones.
class DemoAuthService implements AuthService {
  DemoAuthService({
    this.accessLifetime = const Duration(minutes: 15),
    this.refreshLifetime = const Duration(days: 7),
    this.codeLifetime = const Duration(minutes: 5),
    this.latency = const Duration(milliseconds: 500),
    this.fixedCode = '123456',
    Map<String, AuthUser>? users,
  }) : _users = users ??
            {
              '+919820011223': const AuthUser(
                name: 'Aarav Kapoor',
                email: 'demo@pixelco.in',
                phone: '+919820011223',
                title: 'Account lead',
              ),
            };

  final Duration accessLifetime;
  final Duration refreshLifetime;
  final Duration codeLifetime;
  final Duration latency;

  /// The one-time code every number receives in the demo.
  final String fixedCode;

  /// Wrong codes allowed before a new code must be requested.
  static const maxAttempts = 5;

  /// Known accounts by E.164 phone.
  final Map<String, AuthUser> _users;

  /// phone -> pending authorization request.
  final Map<String, _PendingRequest> _pending = {};

  /// authorization code -> request it was issued for (single use).
  final Map<String, _PendingRequest> _codes = {};

  /// refresh token -> (account id, expiry)
  final Map<String, (String, DateTime)> _refresh = {};
  final Set<String> _revoked = {};
  final _rng = Random.secure();

  /// Random opaque token, as a real provider would issue.
  String _token() =>
      base64Url.encode(List<int>.generate(32, (_) => _rng.nextInt(256)));

  /// Issues a token pair for [accountId] and remembers the refresh token.
  Tokens _issue(String accountId) {
    final now = DateTime.now();
    final t = Tokens(
      accessToken: _token(),
      refreshToken: _token(),
      accessExpiresAt: now.add(accessLifetime),
      refreshExpiresAt: now.add(refreshLifetime),
    );
    _refresh[t.refreshToken] = (accountId, t.refreshExpiresAt);
    return t;
  }

  @override
  Future<void> startPhoneSignIn({
    required String phone,
    required String challenge,
    required String state,
    required String nonce,
  }) async {
    await Future<void>.delayed(latency);
    if (toE164India(phone) != phone) {
      throw const AuthException('Enter a valid 10-digit mobile number.');
    }
    if (challenge.length < 43) {
      throw const AuthException('Sign-in request was rejected. Try again.');
    }
    _pending[phone] = _PendingRequest(
      phone: phone,
      challenge: challenge,
      state: state,
      expiresAt: DateTime.now().add(codeLifetime),
    );
  }

  @override
  Future<AuthorizationGrant> verifyPhoneCode({
    required String phone,
    required String code,
  }) async {
    await Future<void>.delayed(latency);
    final req = _pending[phone];
    if (req == null || req.expiresAt.isBefore(DateTime.now())) {
      _pending.remove(phone);
      throw const AuthException('This code has expired. Send a new one.');
    }
    if (code != fixedCode) {
      req.attempts++;
      if (req.attempts >= maxAttempts) {
        _pending.remove(phone);
        throw const AuthException('Too many wrong codes. Send a new one.');
      }
      final left = maxAttempts - req.attempts;
      throw AuthException(
          'That code is not right. $left ${left == 1 ? 'try' : 'tries'} left.');
    }
    _pending.remove(phone);
    final authCode = _token();
    _codes[authCode] = req;
    return AuthorizationGrant(code: authCode, state: req.state);
  }

  @override
  Future<AuthResult> exchangeCode({
    required String code,
    required String verifier,
  }) async {
    await Future<void>.delayed(latency ~/ 2);
    final req = _codes.remove(code); // Authorization codes are single-use.
    if (req == null) {
      throw const AuthException('Sign-in link expired. Start again.');
    }
    if (!PkcePair.verifies(verifier, req.challenge)) {
      throw const AuthException('Sign-in could not be verified. Start again.');
    }
    final existing = _users[req.phone];
    final user = existing ?? AuthUser(name: '', phone: req.phone);
    _users[req.phone] = user;
    return AuthResult(user, _issue(user.id), isNew: existing == null);
  }

  @override
  Future<AuthUser> saveProfile(AuthUser user) async {
    await Future<void>.delayed(latency ~/ 5);
    _users[user.phone] = user;
    return user;
  }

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

/// An open authorization request in the demo provider.
class _PendingRequest {
  _PendingRequest({
    required this.phone,
    required this.challenge,
    required this.state,
    required this.expiresAt,
  });
  final String phone;
  final String challenge;
  final String state;
  final DateTime expiresAt;
  int attempts = 0;
}
