import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:holdmyscope/core/auth/auth_service.dart';
import 'package:holdmyscope/core/auth/session_controller.dart';
import 'package:holdmyscope/data/app_state.dart';
import 'package:holdmyscope/data/sample_data.dart';
import 'package:holdmyscope/models/models.dart';
import 'package:holdmyscope/screens/home_shell.dart';
import 'package:holdmyscope/theme/theme.dart';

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
  await tester.pump(const Duration(seconds: 1));
  return state;
}

/// Opens a workspace from the Chats tab (lands on its Chat tab).
Future<AppState> _open(WidgetTester tester, String name) async {
  final state = await _pump(tester);
  await tester.tap(find.text(name));
  await tester.pumpAndSettle();
  return state;
}

Future<void> _tab(WidgetTester tester, String label) async {
  final f = find
      .descendant(of: find.byType(TabBar), matching: find.textContaining(label))
      .first;
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

/// The vertical list of the visible workspace tab.
Finder _tabScroll() => find
    .descendant(
        of: find.byType(TabBarView),
        matching: find.byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down))
    .first;

Future<void> _tapVisible(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  group('data', () {
    test('a workspace can hold several contracts', () {
      final s = AppState.sample();
      expect(s.contractsIn('acme').map((c) => c.id), ['acme', 'acme-care']);
      expect(s.versionsOf('acme').first.label, 'v3');
      expect(s.versionsOf('acme').last.title, 'Original signed contract');
    });

    test('Group Manager answers name each contract in the workspace', () {
      final s = AppState.sample();
      s.askManager('acme', 'what does the scope cover?');
      final a = s.messagesFor('acme').last;
      expect(a.sender, Sender.ai);
      expect(a.text, contains('Website & app'));
      expect(a.text, contains('Support & maintenance'));
    });

    test('Personal Assistant is private and spans workspaces', () {
      final s = AppState.sample();
      final before = s.messages.length;
      s.askPersonal('What is waiting for approval?');
      expect(s.messages.length, before, reason: 'never posts in a group chat');
      final a = s.assistantThread.last;
      expect(a.fromMe, isFalse);
      expect(
          a.sources,
          containsAll([
            'Acme Corp · Website & app',
            'Bluepeak Freight · Brand retainer'
          ]));
    });

    test('switching organization changes which workspaces you see', () {
      final s = AppState.sample();
      expect(s.myWorkspaces, hasLength(5));
      s.switchOrg(s.companies.firstWhere((c) => c.name == 'Harbor Facilities'));
      expect(s.myWorkspaces, isEmpty);
      expect(s.pendingActions, isEmpty);
    });

    test('joining by invite code adds a three-organization workspace', () {
      final s = AppState.sample();
      expect(s.joinWorkspace('XX-0000'), isNull);
      final id = s.joinWorkspace('nw-2417');
      expect(id, 'northwind');
      expect(s.ws('northwind').organizations, hasLength(3));
      expect(s.ws('northwind').participants.where((p) => p.isMe), hasLength(1));
    });

    test('home dashboard collects actions, deadlines and alerts', () {
      final s = AppState.sample();
      expect(
          s.pendingActions.any((a) => a.title.startsWith('Sign amendment 1')),
          isTrue);
      expect(s.myPendingApprovals, isNotEmpty);
      expect(s.upcomingDeadlines, isNotEmpty);
      expect(s.aiAlerts, isNotEmpty);
      expect(s.recentMeetings.first.upcoming, isTrue);
    });
  });

  testWidgets('home dashboard renders every section and deep-links',
      (tester) async {
    await _pump(tester);
    await tester.tap(find.descendant(
        of: find.byType(NavigationBar), matching: find.text('Home')));
    await tester.pumpAndSettle();
    for (final h in [
      'Recent workspaces',
      'Needs your action',
      'Pending approvals',
      'Unread messages',
      'Upcoming deadlines',
      'AI alerts',
      'Meetings'
    ]) {
      await tester.scrollUntilVisible(find.textContaining(h), 300,
          scrollable: find.byType(Scrollable).first);
      expect(find.textContaining(h), findsWidgets);
    }
    await tester.scrollUntilVisible(find.text('Staging walkthrough'), 300,
        scrollable: find.byType(Scrollable).first);
    await _tapVisible(tester, find.text('Staging walkthrough'));
    expect(find.text('Upcoming · 1'.toUpperCase()), findsOneWidget);
  });

  testWidgets('every workspace tab renders', (tester) async {
    await _open(tester, 'Acme Corp · Website & app');
    for (final t in [
      'Overview',
      'Contracts',
      'Files',
      'Meetings',
      'Tasks',
      'Approvals',
      'Invoices',
      'Activity',
      'AI',
      'Chat'
    ]) {
      await _tab(tester, t);
    }
    await _tab(tester, 'Overview');
    expect(find.textContaining('Design and build'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Meera Joshi'), 300,
        scrollable: _tabScroll());
    expect(find.text('Acme Corp'), findsOneWidget); // client organization
  });

  testWidgets('contracts tab lists both agreements with versions',
      (tester) async {
    await _open(tester, 'Acme Corp · Website & app');
    await _tab(tester, 'Contracts');
    expect(find.text('Website & app'), findsOneWidget);
    expect(find.text('Support & maintenance'), findsOneWidget);
    await tester.tap(find.text('Website & app'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Original signed contract'), 300,
        scrollable: find.byType(Scrollable).last);
    expect(find.text('Draft'), findsOneWidget);
  });

  testWidgets('Group Manager answers in chat with this workspace data',
      (tester) async {
    final s = await _open(tester, 'Bluepeak Freight · Brand retainer');
    await tester.tap(find.byTooltip('Ask the Group Manager'));
    await tester.pump();
    await tester.enterText(
        find.byType(TextField), 'what is overdue on invoices?');
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    final last = s.messagesFor('bluepeak').last;
    expect(last.sender, Sender.ai);
    expect(last.text, contains('Received'));
    expect(
        last.text, isNot(contains('INV-0412'))); // Acme invoice must not leak
  });

  testWidgets(
      'approve needs explicit confirmation; AI suggestion holds a request',
      (tester) async {
    final s = await _open(tester, 'Acme Corp · Website & app');
    await _tab(tester, 'Approvals');
    final ar1 = s.approvalById('AR-1')!;
    expect(ar1.status, ApprovalStatus.pending);

    await _tapVisible(
        tester, find.widgetWithText(FilledButton, 'Approve').first);
    expect(find.text('Approve AR-1?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(ar1.status, ApprovalStatus.pending);

    // Confirming without ticking the acknowledgement does nothing.
    await _tapVisible(
        tester, find.widgetWithText(FilledButton, 'Approve').first);
    final confirm = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, 'Approve'));
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(find.textContaining('Tick the box'), findsOneWidget);
    expect(ar1.status, ApprovalStatus.pending);

    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(ar1.status, ApprovalStatus.approved);
    expect(ar1.decidedBy, isNotNull);

    await _tab(tester, 'AI');
    final before = s.holds.length;
    final holdIt = find.widgetWithText(FilledButton, 'Hold it');
    await tester.scrollUntilVisible(holdIt, 300, scrollable: _tabScroll());
    await _tapVisible(tester, holdIt.first);
    expect(s.holds.length, before + 1);
  });

  testWidgets('tasks, meetings and calls', (tester) async {
    final s = await _open(tester, 'Acme Corp · Website & app');
    await _tab(tester, 'Tasks');
    await tester.tap(find.text('Add task'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'What needs doing?'),
        'Send launch checklist');
    await tester.tap(find.widgetWithText(FilledButton, 'Add task'));
    await tester.pumpAndSettle();
    expect(s.tasksFor('acme').any((t) => t.title == 'Send launch checklist'),
        isTrue);

    await _tab(tester, 'Meetings');
    expect(find.textContaining('Everyone is told'), findsOneWidget);
    final summary =
        find.textContaining('Summary · Group Manager · AI', findRichText: true);
    await tester.scrollUntilVisible(summary, 300, scrollable: _tabScroll());
    expect(summary, findsOneWidget);

    final meetingsBefore = s.meetingsFor('acme').length;
    await tester.tap(find.byTooltip('Video call'));
    await tester.pumpAndSettle();
    final start = find.text('Start call');
    await tester.scrollUntilVisible(start, 300,
        scrollable: find.byType(Scrollable).last);
    await tester.tap(start);
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(find.textContaining('Demo call'), findsWidgets);
    expect(find.textContaining('AI notes on'), findsWidgets);
    await tester.tap(find.byTooltip('Leave'));
    await tester.pumpAndSettle();
    expect(s.meetingsFor('acme').length, meetingsBefore + 1);
    expect(s.messagesFor('acme').last.text, startsWith('Video call ended'));
  });

  testWidgets('invite a participant from another organization', (tester) async {
    final s = await _open(tester, 'Acme Corp · Website & app');
    await _tab(tester, 'Overview');
    await tester.scrollUntilVisible(find.text('Invite'), 300,
        scrollable: _tabScroll());
    await _tapVisible(tester, find.text('Invite'));
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Ravi Menon');
    await tester.enterText(fields.at(1), 'ravi@acme.com');
    await tester.tap(find.text('Send invite'));
    await tester.pumpAndSettle();
    expect(
        s
            .ws('acme')
            .participants
            .any((p) => p.name == 'Ravi Menon' && p.invited),
        isTrue);
  });
}
