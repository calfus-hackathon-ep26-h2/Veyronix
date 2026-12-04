/// The five-tab shell, the shared tab header, and the Meetings, Settings
/// and Notifications screens.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:holdmyscope/core/auth/auth_service.dart';
import 'package:holdmyscope/core/auth/session_controller.dart';
import 'package:holdmyscope/data/app_state.dart';
import 'package:holdmyscope/data/sample_data.dart';
import 'package:holdmyscope/screens/home_shell.dart';
import 'package:holdmyscope/screens/new_room/new_room_screen.dart';
import 'package:holdmyscope/screens/notifications_screen.dart';
import 'package:holdmyscope/theme/theme.dart';
import 'package:holdmyscope/widgets/tab_header.dart';

Future<AppState> _pump(WidgetTester tester) async {
  GoogleFonts.config.allowRuntimeFetching = false;
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final state = AppState.sample();
  final session = SessionController(
      auth: DemoAuthService(latency: Duration.zero), store: MemoryTokenStore());
  await tester.runAsync(() async {
    await session.requestCode(demoPhone);
    await session.verifyCode('123456');
  });
  addTearDown(session.dispose);
  await tester.pumpWidget(SessionScope(
    session: session,
    child: AppScope(
      state: state,
      child: MaterialApp(theme: buildTheme(), home: const HomeShell()),
    ),
  ));
  await tester.pumpAndSettle();
  return state;
}

Finder _nav(String label) =>
    find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

Future<void> _go(WidgetTester tester, String label) async {
  await tester.tap(_nav(label));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('five tabs, opens on Chats, header on every tab', (tester) async {
    await _pump(tester);
    for (final t in ['Home', 'Chats', 'Holds', 'Meetings', 'Settings']) {
      expect(_nav(t), findsOneWidget);
    }
    expect(find.text('Search groups'), findsOneWidget);
    for (final t in ['Home', 'Holds', 'Meetings', 'Settings', 'Chats']) {
      await _go(tester, t);
      expect(find.byType(TabHeader), findsOneWidget, reason: t);
      expect(find.byType(NotificationBell), findsOneWidget, reason: t);
      expect(find.text('HoldMyScope'), findsWidgets, reason: t);
    }
  });

  testWidgets('bell shows the unread count and opens notifications',
      (tester) async {
    final s = await _pump(tester);
    final unread = s.unreadNotifications;
    expect(unread, greaterThan(0));
    expect(find.text(unread > 9 ? '9+' : '$unread'), findsWidgets);
    await tester.tap(find.byType(NotificationBell));
    await tester.pumpAndSettle();
    expect(find.byType(NotificationsScreen), findsOneWidget);
  });

  testWidgets('notifications filter to unread and mark all read',
      (tester) async {
    final s = await _pump(tester);
    await tester.tap(find.byType(NotificationBell));
    await tester.pumpAndSettle();
    final unread = s.unreadNotifications;
    await tester.tap(find.text('Unread · $unread'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mark all read'));
    await tester.pumpAndSettle();
    expect(s.unreadNotifications, 0);
    expect(find.text('You are all caught up.'), findsOneWidget);
    await tester.tap(find.textContaining('All · '));
    await tester.pumpAndSettle();
    expect(find.text('You are all caught up.'), findsNothing);
  });

  testWidgets('Chats has a New contract room button', (tester) async {
    await _pump(tester);
    await tester.tap(find.text('New contract room'));
    await tester.pumpAndSettle();
    expect(find.byType(NewRoomScreen), findsOneWidget);
    expect(find.text('Upload the contract'), findsOneWidget);
  });

  testWidgets('Meetings lists group calls and asks which room to call',
      (tester) async {
    await _pump(tester);
    await _go(tester, 'Meetings');
    expect(find.text('Start a group call'), findsOneWidget);
    expect(find.textContaining('UPCOMING · '), findsOneWidget);
    await tester.tap(find.text('Video'));
    await tester.pumpAndSettle();
    expect(find.text('Video call which room?'), findsOneWidget);
    expect(find.text('Acme Corp · Website & app'), findsWidgets);
  });

  testWidgets('Settings links to money, follow-ups and sign out',
      (tester) async {
    await _pump(tester);
    await _go(tester, 'Settings');
    for (final t in [
      'Organizations and invitations',
      'Join a room with a code',
      'Bills and payments',
      'SLA Clock',
      'Reminders',
      'Notifications',
      'Sign out',
    ]) {
      await tester.ensureVisible(find.text(t));
      expect(find.text(t), findsOneWidget, reason: t);
    }
    await tester.ensureVisible(find.text('Bills and payments'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bills and payments'));
    await tester.pumpAndSettle();
    expect(find.byType(BackButton), findsOneWidget); // pushed page can go back
  });
}
