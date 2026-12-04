/// PKCE (RFC 7636) and OAuth `state` helpers for the sign-in flow.
///
/// Layer: core / auth. Used by [SessionController] when it starts a sign-in
/// and by the demo identity provider when it checks the code exchange. The
/// real provider performs the same check on its side; nothing here is secret
/// except the verifier, which never leaves the device until the exchange.
library;

import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// One sign-in attempt's proof key: the verifier stays on the device, the
/// challenge goes to the provider with the authorization request.
class PkcePair {
  const PkcePair._(this.verifier, this.challenge, this.state, this.nonce);

  /// High-entropy secret (43 characters, base64url) kept until the exchange.
  final String verifier;

  /// `BASE64URL(SHA256(verifier))`, sent with the authorization request.
  final String challenge;

  /// Random value echoed back by the provider; protects against forged
  /// callbacks (CSRF).
  final String state;

  /// Random value bound into the ID token; protects against replay.
  final String nonce;

  /// Challenge method this pair uses. Plain challenges are never sent.
  static const method = 'S256';

  /// Creates a fresh pair from a cryptographically secure source.
  ///
  /// [random] is injectable so tests can make the output repeatable.
  factory PkcePair.generate([Random? random]) {
    final rng = random ?? Random.secure();
    final verifier = _randomUrlSafe(rng, 32);
    return PkcePair._(
      verifier,
      challengeFor(verifier),
      _randomUrlSafe(rng, 16),
      _randomUrlSafe(rng, 16),
    );
  }

  /// Derives the S256 challenge for [verifier]. The provider calls this at
  /// exchange time and compares it with the challenge it stored.
  static String challengeFor(String verifier) =>
      _unpadded(base64Url.encode(sha256.convert(ascii.encode(verifier)).bytes));

  /// True when [verifier] is the one that produced [challenge].
  static bool verifies(String verifier, String challenge) =>
      challengeFor(verifier) == challenge;

  /// Returns [bytes] random bytes encoded as unpadded base64url.
  static String _randomUrlSafe(Random rng, int bytes) => _unpadded(
      base64Url.encode(List<int>.generate(bytes, (_) => rng.nextInt(256))));

  /// RFC 7636 uses base64url without `=` padding.
  static String _unpadded(String s) => s.replaceAll('=', '');
}
