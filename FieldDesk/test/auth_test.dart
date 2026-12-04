/// Phone sign-in (OTP + PKCE), session storage and the sign-in screens.
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:holdmyscope/core/auth/auth_service.dart';
import 'package:holdmyscope/core/auth/pkce.dart';
import 'package:holdmyscope/core/auth/session_controller.dart';
import 'package:holdmyscope/core/validation.dart';
import 'package:holdmyscope/data/sample_data.dart';
import 'package:holdmyscope/main.dart';

SessionController _session([MemoryTokenStore? store, DemoAuthService? auth]) =>
    SessionController(
      auth: auth ?? DemoAuthService(latency: Duration.zero),
      store: store ?? MemoryTokenStore(),
    );

/// Signs [s] in with [phone] and the demo code.
Future<void> _signIn(SessionController s, [String phone = demoPhone]) async {
  await s.requestCode(phone);
  await s.verifyCode('123456');
}

Future<SessionController> _pumpApp(WidgetTester tester) async {
  GoogleFonts.config.allowRuntimeFetching = false;
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final session = _session();
  addTearDown(session.dispose);
  await tester.pumpWidget(HoldMyScopeApp(session: session, showSplash: false));
  await tester.pumpAndSettle();
  return session;
}

/// A bottom-navigation destination by label.
Finder _nav(String label) =>
    find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

void main() {
  group('PKCE (RFC 7636)', () {
    test('S256 matches the RFC 7636 appendix B vector', () {
      expect(
        PkcePair.challengeFor('dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk'),
        'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM',
      );
    });

    test('generated pair is 43 url-safe characters and verifies', () {
      final p = PkcePair.generate();
      expect(p.verifier.length, 43);
      expect(RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(p.verifier), isTrue);
      expect(PkcePair.verifies(p.verifier, p.challenge), isTrue);
      expect(PkcePair.verifies('${p.verifier}x', p.challenge), isFalse);
      expect(PkcePair.generate().state, isNot(p.state));
    });
  });

  group('Phone numbers', () {
    test('toE164India accepts common Indian formats', () {
      expect(toE164India('98200 11223'), '+919820011223');
      expect(toE164India('+91 98200-11223'), '+919820011223');
      expect(toE164India('09820011223'), '+919820011223');
      expect(toE164India('919820011223'), '+919820011223');
      expect(toE164India('5820011223'), isNull);
      expect(toE164India('98200'), isNull);
      expect(formatPhone('+919820011223'), '+91 98200 11223');
    });

    test('Validate.mobile explains what is wrong', () {
      expect(Validate.mobile(''), 'Enter your mobile number');
      expect(Validate.mobile('98200'), 'Mobile numbers have 10 digits');
      expect(Validate.mobile('1234567890'),
          'Mobile numbers start with 6, 7, 8 or 9');
      expect(Validate.mobile('98200 11223'), isNull);
    });
  });

  group('SessionController', () {
    test('wrong code counts down, then locks until a new code is sent',
        () async {
      final s = _session();
      await s.requestCode(demoPhone);
      await expectLater(
          s.verifyCode('000000'),
          throwsA(isA<AuthException>().having((e) => e.message, 'message',
              'That code is not right. 4 tries left.')));
      for (var i = 0; i < 3; i++) {
        await expectLater(
            s.verifyCode('000000'), throwsA(isA<AuthException>()));
      }
      await expectLater(
          s.verifyCode('000000'),
          throwsA(isA<AuthException>().having((e) => e.message, 'message',
              'Too many wrong codes. Send a new one.')));
      // Even the right code is refused now.
      await expectLater(s.verifyCode('123456'), throwsA(isA<AuthException>()));
      expect(s.status, isNot(SessionStatus.signedIn));
      await _signIn(s);
      expect(s.status, SessionStatus.signedIn);
    });

    test('an expired code is refused', () async {
      final s = _session(
          null,
          DemoAuthService(
              latency: Duration.zero,
              codeLifetime: const Duration(seconds: -1)));
      await s.requestCode(demoPhone);
      await expectLater(
          s.verifyCode('123456'),
          throwsA(isA<AuthException>().having((e) => e.message, 'message',
              'This code has expired. Send a new one.')));
    });

    test('verifying without requesting a code first is refused', () async {
      await expectLater(
          _session().verifyCode('123456'), throwsA(isA<AuthException>()));
    });

    test('authorization codes need the matching PKCE verifier', () async {
      final auth = DemoAuthService(latency: Duration.zero);
      final p = PkcePair.generate();
      await auth.startPhoneSignIn(
          phone: demoPhone,
          challenge: p.challenge,
          state: p.state,
          nonce: p.nonce);
      final g = await auth.verifyPhoneCode(phone: demoPhone, code: '123456');
      await expectLater(
          auth.exchangeCode(
              code: g.code, verifier: PkcePair.generate().verifier),
          throwsA(isA<AuthException>()));
      // Single use: the code is gone even after a failed exchange.
      await expectLater(auth.exchangeCode(code: g.code, verifier: p.verifier),
          throwsA(isA<AuthException>()));
    });

    test('sign in stores tokens, never the code, and restore brings it back',
        () async {
      final store = MemoryTokenStore();
      final s = _session(store);
      await _signIn(s);
      expect(s.status, SessionStatus.signedIn);
      expect(s.user?.name, 'Aarav Kapoor');
      expect(s.org?.name, 'Pixel & Co');
      expect(s.needsProfile, isFalse);
      expect(store.value, isNotNull);
      expect(store.value, isNot(contains('123456')));

      final again = _session(store);
      await again.restore();
      expect(again.status, SessionStatus.signedIn);
      expect(again.user?.phone, demoPhone);
      expect(again.lastPhone, demoPhone);
    });

    test('sign out wipes stored credentials', () async {
      final store = MemoryTokenStore();
      final s = _session(store);
      await _signIn(s);
      await s.signOut();
      expect(s.status, SessionStatus.signedOut);
      expect(store.value, isNull);
      expect(s.bearer, isNull);
    });

    test('expiry keeps the number for re-sign-in but drops tokens', () async {
      final s = _session();
      await _signIn(s);
      s.expire();
      expect(s.status, SessionStatus.expired);
      expect(s.bearer, isNull);
      expect(s.lastPhone, demoPhone);
    });

    test('a revoked refresh token cannot be reused', () async {
      final store = MemoryTokenStore();
      final s = _session(store);
      await _signIn(s);
      final saved = jsonDecode(store.value!) as Map<String, dynamic>;
      final refresh =
          (saved['tokens'] as Map<String, dynamic>)['refresh'] as String;
      final auth = s.auth;
      await auth.revoke(refresh);
      expect(() => auth.refresh(refresh), throwsA(isA<AuthException>()));
    });

    test('a new number adds a profile, then chooses an organization', () async {
      final s = _session();
      await _signIn(s, '+917000012345');
      expect(s.needsProfile, isTrue);
      expect(s.needsOrganization, isFalse);
      await s.completeProfile(name: ' Tara Shah ', title: 'Founder');
      expect(s.user?.name, 'Tara Shah');
      expect(s.needsProfile, isFalse);
      expect(s.needsOrganization, isTrue);
      await s.chooseOrganization(const OrgChoice('Tara Studio', 'Other'));
      expect(s.needsOrganization, isFalse);
    });
  });

  testWidgets('phone sign-in with the demo number, then sign out',
      (tester) async {
    await _pumpApp(tester);
    expect(find.text('WELCOME TO HOLDMYSCOPE'), findsOneWidget);
    await tester.tap(find.text('Continue with phone number'));
    await tester.pumpAndSettle();

    // Send code stays disabled until the number is complete.
    await tester.enterText(find.byType(TextFormField).first, '98200');
    await tester.pump();
    expect(find.text('Enter the code'), findsNothing);

    await tester.tap(find.text('use the demo number'));
    await tester.pump();
    await tester.tap(find.text('Send code'));
    await tester.pumpAndSettle();
    expect(find.text('Enter the code'), findsOneWidget);

    // Wrong code comes back as an error and clears the boxes.
    await tester.enterText(find.byKey(const Key('otp-input')), '000000');
    await tester.pumpAndSettle();
    expect(find.text('That code is not right. 4 tries left.'), findsOneWidget);
    // The input keeps focus after the error, so the keyboard still types.
    final otp = tester.widget<EditableText>(find.descendant(
        of: find.byKey(const Key('otp-input')),
        matching: find.byType(EditableText)));
    expect(otp.focusNode.hasFocus, isTrue);

    await tester.enterText(find.byKey(const Key('otp-input')), '123456');
    await tester.pumpAndSettle();
    expect(find.text('Search groups'), findsOneWidget); // opens on Chats

    await tester.tap(_nav('Settings'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Sign out'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Sign out'));
    await tester.pumpAndSettle();
    expect(find.text('Continue with phone number'), findsOneWidget);
  });

  testWidgets('new number: profile, onboarding, join by code, no other data',
      (tester) async {
    final session = await _pumpApp(tester);
    await tester.runAsync(() => _signIn(session, '+917000012345'));
    await tester.pumpAndSettle();
    expect(find.text('Set up your profile'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).first, 'Tara Shah');
    await tester.pump();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Welcome, Tara'), findsOneWidget);

    final onboarding = find.byType(TextFormField);
    await tester.enterText(onboarding.at(0), 'Tara Studio');
    await tester.enterText(onboarding.at(1), 'NW-9999');
    await tester.ensureVisible(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.textContaining('could not find invite code NW-9999'),
        findsOneWidget);

    await tester.enterText(onboarding.at(1), 'nw-2417');
    await tester.ensureVisible(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Northwind Retail · POS rollout'), findsWidgets);
    // Another organization's workspaces must not appear.
    expect(find.textContaining('Acme Corp'), findsNothing);
  });

  testWidgets('session expiry mid-use asks for a code again and keeps place',
      (tester) async {
    final session = await _pumpApp(tester);
    await tester.runAsync(() => _signIn(session));
    await tester.pumpAndSettle();
    await tester.tap(_nav('Holds'));
    await tester.pumpAndSettle();

    session.expire();
    await tester.pumpAndSettle();
    expect(find.text('Your session expired'), findsOneWidget);

    await tester.tap(find.text('Send code'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '123456');
    await tester.tap(find.text('Verify and continue'));
    await tester.pumpAndSettle();
    expect(find.text('Your session expired'), findsNothing);
    expect(session.status, SessionStatus.signedIn);
    expect(find.text('Holds'), findsWidgets); // still on Holds
    expect(find.text('Search groups'), findsNothing);
  });
}
