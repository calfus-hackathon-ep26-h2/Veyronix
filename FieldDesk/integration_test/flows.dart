/// The end-to-end flow shared by the device integration test and the
/// headless copy in `test/app_flow_test.dart`: phone sign-in, a
/// contract-first room, and calling it from Meetings. Pickers are the only
/// stub.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holdmyscope/core/auth/auth_service.dart';
import 'package:holdmyscope/core/auth/session_controller.dart';
import 'package:holdmyscope/data/contract_upload.dart';
import 'package:holdmyscope/main.dart';
import 'package:holdmyscope/screens/new_room/new_room_screen.dart';

const _sow = '''
1. Parties
This agreement is between Bluepeak Foods Ltd (the "Client") and Pixel & Co (the "Agency").

2. Scope
Ten product photos and one landing page.
''';

/// Signs in with the demo number, creates a room from a contract and
/// checks it in Chats and Meetings.
Future<void> signInAndCreateRoom(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final session = SessionController(
      auth: DemoAuthService(latency: Duration.zero), store: MemoryTokenStore());
  addTearDown(session.dispose);
  await tester.pumpWidget(HoldMyScopeApp(session: session, showSplash: false));
  await tester.pumpAndSettle();

  // Phone + one-time code.
  await tester.tap(find.text('Continue with phone number'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('use the demo number'));
  await tester.pump();
  await tester.tap(find.text('Send code'));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const Key('otp-input')), '123456');
  await tester.pumpAndSettle();
  expect(session.status, SessionStatus.signedIn);
  expect(find.text('Search groups'), findsOneWidget);

  // The Chats button opens the real screen; swap in a stub picker.
  await tester.tap(find.text('New contract room'));
  await tester.pumpAndSettle();
  final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
  nav.pop();
  await tester.pumpAndSettle();
  nav.push(MaterialPageRoute(
    builder: (_) => NewRoomScreen(
      reader: ContractFileReader(readPdf: (b, n) async => ''),
      picker: (_) async => (
        name: 'Bluepeak shoot (signed).txt',
        bytes: Uint8List.fromList(utf8.encode(_sow)),
      ),
    ),
  ));
  await tester.pumpAndSettle();

  await tester.tap(find.text('Choose a file'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Next: add people'));
  await tester.pumpAndSettle();
  expect(find.text('Bluepeak Foods Ltd'), findsOneWidget);
  await tester.tap(find.text('Next: room details'));
  await tester.pumpAndSettle();
  expect(find.text('Bluepeak shoot'), findsOneWidget);
  await tester.tap(find.text('Create room'));
  await tester.pumpAndSettle();

  // Inside the new room: the system note says who it is for.
  expect(find.textContaining('You created “Bluepeak shoot”'), findsWidgets);
  await tester.pageBack();
  await tester.pumpAndSettle();
  expect(find.text('Bluepeak shoot'), findsWidgets); // listed in Chats

  // Meetings tab can call the new room.
  await tester.tap(find.descendant(
      of: find.byType(NavigationBar), matching: find.text('Meetings')));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Audio'));
  await tester.pumpAndSettle();
  expect(find.text('Bluepeak shoot'), findsWidgets);
}
