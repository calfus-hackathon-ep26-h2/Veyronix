import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:holdmyscope/core/auth/auth_service.dart';
import 'package:holdmyscope/core/auth/session_controller.dart';
import 'package:holdmyscope/data/sample_data.dart';
import 'package:holdmyscope/main.dart';
import 'package:holdmyscope/screens/profile_screen.dart';

SessionController _session([MemoryTokenStore? store]) => SessionController(
      auth: DemoAuthService(latency: Duration.zero),
      store: store ?? MemoryTokenStore(),
    );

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

void main() {
  group('SessionController', () {
    test('wrong password is rejected without saying which part was wrong',
        () async {
      final s = _session();
      await expectLater(s.signIn(demoEmail, 'nope'),
          throwsA(isA<AuthException>().having((e) => e.message, 'message',
              'Email or password is incorrect.')));
      expect(s.status, isNot(SessionStatus.signedIn));
    });

    test('sign in stores the session and restore brings it back', () async {
      final store = MemoryTokenStore();
      final s = _session(store);
      await s.signIn(demoEmail, demoPassword);
      expect(s.status, SessionStatus.signedIn);
      expect(s.org?.name, 'Pixel & Co');
      expect(store.value, isNotNull);
      expect(store.value, isNot(contains(demoPassword)));

      final again = _session(store);
      await again.restore();
      expect(again.status, SessionStatus.signedIn);
      expect(again.user?.email, demoEmail);
    });

    test('sign out wipes stored credentials', () async {
      final store = MemoryTokenStore();
      final s = _session(store);
      await s.signIn(demoEmail, demoPassword);
      await s.signOut();
      expect(s.status, SessionStatus.signedOut);
      expect(store.value, isNull);
      expect(s.bearer, isNull);
    });

    test('expiry keeps the email for re-sign-in but drops tokens', () async {
      final s = _session();
      await s.signIn(demoEmail, demoPassword);
      s.expire();
      expect(s.status, SessionStatus.expired);
      expect(s.bearer, isNull);
      expect(s.lastEmail, demoEmail);
    });

    test('a revoked refresh token cannot be reused', () async {
      final auth = DemoAuthService(latency: Duration.zero);
      final r = await auth.signIn(demoEmail, demoPassword);
      await auth.revoke(r.tokens.refreshToken);
      expect(() => auth.refresh(r.tokens.refreshToken),
          throwsA(isA<AuthException>()));
    });

    test('new accounts must choose an organization first', () async {
      final s = _session();
      await s.signUp(name: 'Tara Shah', email: 'tara@studio.in', password: 'Str0ng!pw');
      expect(s.needsOrganization, isTrue);
      await s.chooseOrganization(const OrgChoice('Tara Studio', 'Other'));
      expect(s.needsOrganization, isFalse);
    });
  });

  testWidgets('sign in with the demo account, then sign out', (tester) async {
    await _pumpApp(tester);
    expect(find.text('Sign in'), findsWidgets);

    await tester.tap(find.text('Sign in').last);
    await tester.pumpAndSettle();
    expect(find.text('Enter your email'), findsOneWidget);

    await tester.tap(find.text('Fill in demo account'));
    await tester.tap(find.text('Sign in').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('Aarav'), findsWidgets);
    expect(find.textContaining('Needs your action'), findsOneWidget);

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Sign out'), 300,
        scrollable: find.descendant(
            of: find.byType(ProfileScreen), matching: find.byType(Scrollable)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Sign out'));
    await tester.pumpAndSettle();
    expect(find.text('Fill in demo account'), findsOneWidget);
  });

  testWidgets('new account: onboarding, join by code, and no other org data',
      (tester) async {
    await _pumpApp(tester);
    await tester.tap(find.text('Create an account'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Tara Shah');
    await tester.enterText(fields.at(1), 'tara@studio.in');
    await tester.enterText(fields.at(2), 'weak');
    await tester.enterText(fields.at(3), 'weak');
    await tester.tap(find.byType(Checkbox));
    await tester.tap(find.text('Create account'));
    await tester.pumpAndSettle();
    expect(find.text('Use at least 8 characters'), findsOneWidget);

    await tester.enterText(fields.at(2), 'Str0ng!pw');
    await tester.enterText(fields.at(3), 'Str0ng!pw');
    await tester.tap(find.text('Create account'));
    await tester.pumpAndSettle();
    expect(find.text('Welcome, Tara'), findsOneWidget);

    final onboarding = find.byType(TextFormField);
    await tester.enterText(onboarding.at(0), 'Tara Studio');
    await tester.enterText(onboarding.at(1), 'NW-9999');
    await tester.ensureVisible(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.textContaining('could not find invite code NW-9999'), findsOneWidget);

    await tester.enterText(onboarding.at(1), 'nw-2417');
    await tester.ensureVisible(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('TARA STUDIO'), findsOneWidget);
    expect(find.text('Northwind Retail · POS rollout'), findsWidgets);
    // Another organization's workspaces must not appear.
    expect(find.textContaining('Acme Corp'), findsNothing);
  });

  testWidgets('session expiry mid-use asks to sign in again and keeps place',
      (tester) async {
    final session = await _pumpApp(tester);
    await tester.tap(find.text('Fill in demo account'));
    await tester.tap(find.text('Sign in').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chats'));
    await tester.pumpAndSettle();

    session.expire();
    await tester.pumpAndSettle();
    expect(find.text('Your session expired'), findsOneWidget);

    await tester.enterText(find.byType(TextField).last, demoPassword);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Your session expired'), findsNothing);
    expect(session.status, SessionStatus.signedIn);
    expect(find.text('Search groups'), findsOneWidget); // still on Chats
  });
}
