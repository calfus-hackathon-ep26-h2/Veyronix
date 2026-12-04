/// Contract-first room creation: file reading, [AppState.createWorkspace]
/// and the three-step "New contract room" screen.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:holdmyscope/data/app_state.dart';
import 'package:holdmyscope/data/contract_upload.dart';
import 'package:holdmyscope/screens/new_room/new_room_screen.dart';
import 'package:holdmyscope/theme/theme.dart';
import 'package:holdmyscope/widgets/common.dart';

const _sow = '''
1. Parties
This agreement is between Northwind Retail Pvt Ltd (the "Client") and Pixel & Co (the "Agency").

2. Scope
Design and build a mobile app with up to 12 screens.

3. Out of scope
Any blog or content management features.

4. Payment
Fees are payable within 30 days of invoice.
''';

Uint8List _bytes(String s) => Uint8List.fromList(utf8.encode(s));

/// A reader whose PDF engine returns [pdfText], or throws when null.
ContractFileReader _reader({String? pdfText}) => ContractFileReader(
      readPdf: (b, n) async =>
          pdfText ?? (throw const FormatException('encrypted')),
    );

void main() {
  group('ContractFileReader', () {
    test('refuses an empty file', () async {
      await expectLater(_reader().read('a.pdf', Uint8List(0)),
          throwsA(isA<ContractUploadException>()));
    });

    test('refuses files over 50 MB', () async {
      final big = Uint8List(ContractFileReader.maxBytes + 1);
      await expectLater(
          _reader().read('big.pdf', big),
          throwsA(isA<ContractUploadException>()
              .having((e) => e.message, 'message', contains('50 MB'))));
    });

    test('reads clauses and the client from a text contract', () async {
      final c =
          await _reader().read('Northwind_SOW (signed).txt', _bytes(_sow));
      expect(c.kind, ContractFileKind.text);
      expect(c.hasClauses, isTrue);
      expect(c.suggestedTitle, 'Northwind SOW');
      expect(c.suggestedCounterparty, contains('Northwind'));
      expect(c.signed, isTrue);
      expect(c.copyWith(signed: false).signed, isFalse);
    });

    test('keeps a photo as the record without clauses', () async {
      final c =
          await _reader().read('page1.HEIC', Uint8List.fromList([1, 2, 3]));
      expect(c.kind, ContractFileKind.image);
      expect(c.hasClauses, isFalse);
      expect(c.bytes.length, 3);
    });

    test('an unreadable PDF is accepted, not refused', () async {
      final c = await _reader().read('scan.pdf', Uint8List.fromList([1]));
      expect(c.kind, ContractFileKind.pdf);
      expect(c.hasClauses, isFalse);
    });

    test('a readable PDF goes through the injected engine', () async {
      final c = await _reader(pdfText: _sow).read('sow.pdf', Uint8List(4));
      expect(c.hasClauses, isTrue);
    });

    test('classifies extensions and formats sizes', () {
      expect(ContractFileKind.of('x.DOCX'), ContractFileKind.word);
      expect(ContractFileKind.of('x.xlsx'), ContractFileKind.sheet);
      expect(ContractFileKind.of('noext'), ContractFileKind.other);
      expect(formatBytes(900), '900 B');
      expect(formatBytes(2048), '2 KB');
      expect(formatBytes(1536 * 1024), '1.5 MB');
    });
  });

  group('AppState.createWorkspace', () {
    test('creates a room with me as admin, the contract and pending invites',
        () async {
      final s = AppState.sample();
      final before = s.myWorkspaces.length;
      final c = await _reader().read('sow.txt', _bytes(_sow));
      final w = s.createWorkspace(
        name: '  Northwind app ',
        counterparty: 'Northwind Retail',
        contract: c,
        ratePerHour: 3000,
        invitees: const [
          (name: 'Meera Rao', email: 'meera@northwind.in', title: 'PM'),
        ],
      );
      expect(w.name, 'Northwind app');
      expect(s.myWorkspaces.length, before + 1);
      expect(s.ws(w.id).participants.firstWhere((p) => p.isMe).role, isNotNull);
      expect(s.ws(w.id).contractIds, isNotEmpty);
      expect(s.ws(w.id).participants.any((p) => p.name == 'Meera Rao'), isTrue);
      expect(s.ws(w.id).organizations, contains('Northwind Retail'));
      expect(RegExp(r'^[A-Z]{2}-\d{4}$').hasMatch(w.inviteCode), isTrue);
    });

    test('invite codes never collide', () async {
      final s = AppState.sample();
      final c = await _reader().read('a.txt', _bytes(_sow));
      final codes = {
        for (var i = 0; i < 20; i++)
          s
              .createWorkspace(
                  name: 'Acme $i', counterparty: 'Acme', contract: c)
              .inviteCode,
      };
      expect(codes.length, 20);
      final existing = s.workspaces.map((w) => w.inviteCode).toList();
      expect(existing.toSet().length, existing.length);
    });

    test('name and counterparty are required', () async {
      final s = AppState.sample();
      final c = await _reader().read('a.txt', _bytes(_sow));
      expect(() => s.createWorkspace(name: ' ', counterparty: 'X', contract: c),
          throwsArgumentError);
      expect(() => s.createWorkspace(name: 'X', counterparty: '', contract: c),
          throwsArgumentError);
    });
  });

  testWidgets('three steps: contract required, people, details, create',
      (tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final state = AppState.sample();
    final before = state.myWorkspaces.length;
    var picks = 0;
    await tester.pumpWidget(AppScope(
      state: state,
      child: MaterialApp(
        theme: buildTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => NewRoomScreen(
                    reader: _reader(),
                    picker: (source) async {
                      picks++;
                      return (name: 'Northwind_SOW.txt', bytes: _bytes(_sow));
                    },
                  ),
                )),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // Step 1: Next is disabled until a contract is read.
    expect(find.text('Step 1 of 3 · Contract'), findsOneWidget);
    expect(_enabled(tester, 'Next: add people'), isFalse);
    await tester.tap(find.text('Choose a file'));
    await tester.pumpAndSettle();
    expect(picks, 1);
    expect(find.text('Northwind_SOW.txt'), findsOneWidget);
    expect(find.textContaining('What we found'), findsOneWidget);
    expect(_enabled(tester, 'Next: add people'), isTrue);
    await tester.tap(find.text('Next: add people'));
    await tester.pumpAndSettle();

    // Step 2: counterparty pre-filled from the parties clause.
    expect(find.text('Step 2 of 3 · Add participants'), findsOneWidget);
    expect(find.textContaining('Northwind Retail'), findsWidgets);
    await tester.tap(find.text('Add person'));
    await tester.pumpAndSettle();
    final dialogFields = find.descendant(
        of: find.byType(AlertDialog), matching: find.byType(TextFormField));
    await tester.enterText(dialogFields.at(0), 'Meera Rao');
    await tester.enterText(dialogFields.at(1), 'not-an-email');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget); // invalid email
    await tester.enterText(dialogFields.at(1), 'meera@northwind.in');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(find.text('PEOPLE · 1'), findsOneWidget);

    // Back keeps the draft.
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Step 1 of 3 · Contract'), findsOneWidget);
    await tester.tap(find.text('Next: add people'));
    await tester.pumpAndSettle();
    expect(find.text('PEOPLE · 1'), findsOneWidget);
    await tester.tap(find.text('Next: room details'));
    await tester.pumpAndSettle();

    // Step 3: name suggested from the file; create opens the room.
    expect(find.text('Northwind SOW'), findsOneWidget);
    await tester.tap(find.text('Create room'));
    await tester.pumpAndSettle();
    expect(state.myWorkspaces.length, before + 1);
    final w = state.myWorkspaces.firstWhere((w) => w.name == 'Northwind SOW');
    expect(w.participants.any((p) => p.name == 'Meera Rao'), isTrue);
    expect(find.byType(NewRoomScreen), findsNothing);
  });
}

/// Whether the bottom button labelled [label] can be pressed.
bool _enabled(WidgetTester tester, String label) =>
    tester.widget<HmsButton>(find.widgetWithText(HmsButton, label)).onPressed !=
    null;
