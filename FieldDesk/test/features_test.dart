import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holdmyscope/core/calls/call_session.dart';
import 'package:holdmyscope/core/realtime/realtime.dart';
import 'package:holdmyscope/data/app_state.dart';
import 'package:holdmyscope/data/contract_text.dart';
import 'package:holdmyscope/models/models.dart';

/// A transport the test drives by hand.
class FakeTransport implements RealtimeTransport {
  final _status = ValueNotifier(RealtimeStatus.online);
  final _events = StreamController<RtEvent>.broadcast(sync: true);
  final sent = <RtEvent>[];

  @override
  ValueListenable<RealtimeStatus> get status => _status;
  @override
  Stream<RtEvent> get events => _events.stream;
  @override
  Future<void> connect() async {}
  @override
  void publish(RtEvent e) => sent.add(e);
  @override
  Future<void> dispose() => _events.close();

  void emit(RtEvent e) => _events.add(e);
}

void main() {
  group('AI contexts never mix', () {
    test('Group Manager reads only its own workspace', () {
      final s = AppState.sample();
      final ctx = s.groupContext('bluepeak');
      expect(ctx.kind, AssistantKind.groupManager);
      expect(ctx.workspaces.map((w) => w.id), ['bluepeak']);
      expect(ctx.messages.every((m) => m.workspaceId == 'bluepeak'), isTrue);
      final mine = s.contractsIn('bluepeak').map((c) => c.id).toSet();
      expect(ctx.invoices.every((i) => mine.contains(i.contractId)), isTrue);
      expect(ctx.contracts.every((c) => mine.contains(c.id)), isTrue);
    });

    test('a group answer is posted in the group, never in the private thread',
        () {
      final s = AppState.sample();
      final privateBefore = s.assistantThread.length;
      final a = s.askManager('bluepeak', 'what is overdue on invoices?')!;
      expect(a.assistant, AssistantKind.groupManager);
      expect(s.assistantThread.length, privateBefore);
      final m = s.messagesFor('bluepeak').last;
      expect(m.sender, Sender.ai);
      expect(m.answer, same(a));
      for (final r in a.refs) {
        expect(r.workspaceId, 'bluepeak',
            reason: 'evidence ${r.label} comes from another workspace');
      }
    });

    test('a personal answer stays private and is labelled personal', () {
      final s = AppState.sample();
      final groupBefore = s.messages.length;
      final a = s.askPersonal('What tasks are due this week?')!;
      expect(a.assistant, AssistantKind.personal);
      expect(s.messages.length, groupBefore);
      expect(s.assistantThread.last.answer, same(a));
    });

    test('deleted messages are not given to the AI', () {
      final s = AppState.sample();
      final m = s.send('acme', 'secret draft that I will delete')!;
      s.deleteMessage(m);
      expect(s.groupContext('acme').messages.contains(m), isFalse);
      expect(s.personalContext().messages.contains(m), isFalse);
    });

    test('feedback is recorded on the answer', () {
      final s = AppState.sample();
      final a = s.askManager('acme', 'when is launch?')!;
      s.rateAnswer(a, helpful: false, reason: 'Wrong clause');
      expect(a.feedback?.helpful, isFalse);
      expect(a.feedback?.reason, 'Wrong clause');
    });
  });

  group('chat editing and deletion', () {
    test('you can edit your own recent message and the old text is kept', () {
      final s = AppState.sample();
      final m = s.send('acme', 'Staging is up at 5')!;
      expect(s.canEdit(m), isTrue);
      s.editMessage(m, 'Staging is up at 6');
      expect(m.text, 'Staging is up at 6');
      expect(m.edits, ['Staging is up at 5']);
      expect(m.editedAt, isNotNull);
    });

    test(
        'old messages, other people\'s messages and AI messages cannot be edited',
        () {
      final s = AppState.sample();
      final old = s.send('acme', 'old one')!;
      final aged = ChatMessage(
        workspaceId: 'acme',
        sender: Sender.me,
        name: 'You',
        text: 'too old',
        at: DateTime.now()
            .subtract(AppState.editWindow + const Duration(minutes: 1)),
      );
      s.messages.add(aged);
      expect(s.canEdit(aged), isFalse);
      expect(s.canEdit(old), isTrue);

      final client =
          s.messagesFor('acme').firstWhere((m) => m.sender == Sender.client);
      expect(s.canEdit(client), isFalse);

      s.askManager('acme', 'when is launch?');
      final ai = s.messagesFor('acme').last;
      expect(s.lockReason(ai), isNotNull);
      expect(s.canDelete(ai), isFalse);
    });

    test('a message that is evidence for a hold is locked', () {
      final s = AppState.sample();
      final evidence = s.messages.firstWhere((m) => m.holdId != null);
      expect(s.lockReason(evidence), contains(evidence.holdId));
      expect(s.canDelete(evidence), isFalse);
      s.deleteMessage(evidence);
      expect(evidence.deleted, isFalse);
    });

    test('search finds history and skips deleted messages', () {
      final s = AppState.sample();
      final m = s.send('acme', 'zebra crossing banner idea')!;
      expect(s.searchMessages('acme', 'zebra'), contains(m));
      s.deleteMessage(m);
      expect(s.searchMessages('acme', 'zebra'), isEmpty);
    });

    test('thread replies are kept apart from the main chat', () {
      final s = AppState.sample();
      final root = s.send('acme', 'Root for a thread')!;
      final reply = s.send('acme', 'Reply in thread', threadId: root.id)!;
      expect(s.threadReplies(root.id), [reply]);
      expect(s.mainMessagesFor('acme').contains(reply), isFalse);
    });
  });

  group('realtime', () {
    test('ack and receipts move a message from sending to read', () {
      final s = AppState.sample();
      final t = FakeTransport();
      s.attachRealtime(t);
      final m = s.send('acme', 'Hello over the wire')!;
      expect(m.status, DeliveryState.sending);
      expect(t.sent.whereType<RtMessage>().single.id, m.id);

      t.emit(RtAck('acme', m.id));
      expect(m.status, DeliveryState.sent);

      final others = s.receiptsFor(m).map((r) => r.name).toList();
      for (final n in others) {
        t.emit(RtReceipt('acme', m.id, n, read: false, at: DateTime.now()));
      }
      expect(m.status, DeliveryState.delivered);
      for (final n in others) {
        t.emit(RtReceipt('acme', m.id, n, read: true, at: DateTime.now()));
      }
      expect(m.status, DeliveryState.read);
    });

    test(
        'an incoming message counts as unread and notifies, unless you are looking',
        () {
      final s = AppState.sample();
      final t = FakeTransport();
      s.attachRealtime(t);
      s.markRead('acme');
      final notesBefore = s.notifications.length;
      t.emit(RtMessage(
          workspaceId: 'acme',
          id: 'srv-1',
          authorName: 'Arjun Mehta',
          authorOrg: 'Acme Corp',
          text: 'Can we also add a blog section?',
          at: DateTime.now()));
      expect(s.unreadFor('acme'), 1);
      expect(s.notifications.length, notesBefore + 1);
      final m = s.messageById('srv-1')!;
      expect(m.sender, Sender.client);
      expect(m.check, isNotNull, reason: 'client requests are scope-checked');

      s.viewing = 'acme';
      t.sent.clear();
      t.emit(RtMessage(
          workspaceId: 'acme',
          id: 'srv-2',
          authorName: 'Arjun Mehta',
          authorOrg: 'Acme Corp',
          text: 'Thanks',
          at: DateTime.now()));
      expect(s.unreadFor('acme'), 1);
      expect(t.sent.whereType<RtReceipt>().single.read, isTrue);
    });

    test('events for unknown workspaces and duplicates are ignored', () {
      final s = AppState.sample();
      final t = FakeTransport();
      s.attachRealtime(t);
      final before = s.messages.length;
      final e = RtMessage(
          workspaceId: 'not-mine',
          id: 'x',
          authorName: 'Eve',
          authorOrg: 'Elsewhere',
          text: 'hi',
          at: DateTime.now());
      t.emit(e);
      expect(s.messages.length, before);
      final ok = RtMessage(
          workspaceId: 'acme',
          id: 'dup',
          authorName: 'Arjun Mehta',
          authorOrg: 'Acme Corp',
          text: 'hi',
          at: DateTime.now());
      t
        ..emit(ok)
        ..emit(ok);
      expect(s.messages.length, before + 1);
    });

    test('events survive a JSON round trip', () {
      final at = DateTime.utc(2026, 12, 4, 10);
      final events = <RtEvent>[
        RtMessage(
            workspaceId: 'w',
            id: 'm',
            authorName: 'A',
            authorOrg: 'O',
            text: 't',
            at: at,
            replyToId: 'r',
            threadId: 'th'),
        const RtAck('w', 'm'),
        RtReceipt('w', 'm', 'B', read: true, at: at),
        const RtTyping('w', 'B', typing: true),
        RtEdit('w', 'm', 'new', at),
        const RtDelete('w', 'm', 'B'),
      ];
      for (final e in events) {
        final back = RtEvent.fromJson(
            jsonDecode(jsonEncode(e.toJson())) as Map<String, Object?>)!;
        expect(back.runtimeType, e.runtimeType);
        expect(jsonEncode(back.toJson()), jsonEncode(e.toJson()));
      }
    });

    test('WebSocketRealtime authenticates first, sends and receives', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final received = <Map<String, Object?>>[];
      final gotTwo = Completer<void>();
      server.transform(WebSocketTransformer()).listen((ws) {
        ws.listen((frame) {
          received.add(jsonDecode(frame as String) as Map<String, Object?>);
          if (received.length == 2) {
            gotTwo.complete();
            ws.add(jsonEncode(const RtAck('acme', 'm-1').toJson()));
          }
        });
      });
      final rt = WebSocketRealtime(Uri.parse('ws://127.0.0.1:${server.port}'),
          token: () async => 'access-token');
      final ack = rt.events.first;
      // Queued while offline, sent after authenticating.
      rt.publish(RtMessage(
          workspaceId: 'acme',
          id: 'm-1',
          authorName: 'You',
          authorOrg: 'Pixel & Co',
          text: 'hi',
          at: DateTime.now()));
      await rt.connect();
      expect(rt.status.value, RealtimeStatus.online);
      await gotTwo.future.timeout(const Duration(seconds: 5));
      expect(received[0], {'type': 'auth', 'token': 'access-token'});
      expect(received[1]['type'], 'message');
      final e = await ack.timeout(const Duration(seconds: 5));
      expect(e, isA<RtAck>());
      await rt.dispose();
      await server.close(force: true);
    });
  });

  group('contracts, versions and extraction', () {
    test(
        'the signed original stays as signed; unsigned drafts are not in force',
        () {
      final s = AppState.sample();
      final original = s.originalClause('acme', '§2.2')!;
      expect(original.text, contains('15 December 2026'));
      // Amendment 1 (new launch date) is not signed yet.
      expect(s.clauseAt('acme', '§2.2')!.text, original.text);
      // v2 is the signed change order (adds §4.2a); v3 is the unsigned
      // draft that moves the launch date.
      final v2 = s.clausesAtVersion('acme', 2);
      expect(v2.any((c) => c.ref == '§4.2a'), isTrue);
      expect(s.clauseAt('acme', '§4.2a'), isNotNull, reason: 'CO-1 is signed');
      final v3 =
          s.clausesAtVersion('acme', 3).firstWhere((c) => c.ref == '§2.2');
      expect(v3.text, isNot(original.text));
    });

    test('a signed amendment changes what is in force', () {
      final s = AppState.sample();
      final now = s.clauseAt('bluepeak', '§2.1')!.text;
      expect(now, contains('40'));
      expect(s.originalClause('bluepeak', '§2.1')!.text, contains('32'));
      final diffs = compareClauses(
          s.originalClauses('bluepeak'), s.currentClauses('bluepeak'));
      expect(
          diffs.any((d) => d.ref == '§2.1' && d.kind == ClauseDiffKind.changed),
          isTrue);
    });

    test('word diff marks only what changed', () {
      final d = diffWords('launch by 15 Dec 2026', 'launch by 20 Jan 2027');
      expect(d.where((p) => p.op == DiffOp.same).map((p) => p.text).join(' '),
          contains('launch by'));
      expect(
          d.where((p) => p.op == DiffOp.removed).map((p) => p.text).join(' '),
          contains('15'));
      expect(d.where((p) => p.op == DiffOp.added).map((p) => p.text).join(' '),
          contains('2027'));
    });

    test('clauses, parties and obligations are extracted from plain text', () {
      const raw = '''
SERVICES AGREEMENT
1. Parties
This agreement is between Orbit Labs ("Client") and Pixel & Co ("Agency").
2. Scope
2.1 Deliverables
The Agency shall deliver four landing pages by 10 January 2027.
2.2 Content
The Client will provide copy within 5 days of the kickoff.
Page 1 of 2
3. Fees
The Client shall pay INR 2,00,000 within 30 days of invoice.
Signed by both parties
Orbit Labs
''';
      final t = extractContractText(raw);
      final refs = t.clauses.map((c) => c.ref).toList();
      expect(refs, containsAll(['§1', '§2.1', '§2.2', '§3']));
      expect(t.clauses.any((c) => c.text.contains('Page 1 of 2')), isFalse);
      expect(
          t.clauses.any((c) => c.text.contains('Orbit Labs') && c.ref == '§3'),
          isFalse,
          reason: 'stops at the signature block');
      expect(t.extracted, isTrue);
      final deliver = t.obligations
          .firstWhere((o) => o.text.contains('four landing pages'));
      expect(deliver.clauseRef, '§2.1');
      expect(deliver.due, DateTime(2027, 1, 10));
      expect(t.obligations.any((o) => o.text.contains('copy')), isTrue);
    });

    test('a generated sample PDF is labelled as such', () async {
      final s = AppState.sample();
      final signed = s.filesFor('acme').firstWhere((f) => f.signedOriginal);
      expect(s.isGeneratedSample(signed), isTrue);
    });
  });

  group('document permissions', () {
    test('files restricted to another organization are hidden', () {
      final s = AppState.sample();
      final names = s.filesFor('acme').map((f) => f.name).toList();
      expect(names, isNot(contains('Acme marketing budget 2027.pdf')));
      expect(names, contains('Effort estimate (internal).pdf'));
    });

    test('signed originals are visible to all and their access cannot change',
        () {
      final s = AppState.sample();
      final signed = s.filesFor('acme').firstWhere((f) => f.signedOriginal);
      expect(s.canView(signed), isTrue);
      expect(s.canManageAccess(signed), isFalse);
      s.setAccess(signed, DocAccess.myOrg);
      expect(signed.access, isNot(DocAccess.myOrg));
    });

    test('you cannot change access on another organization\'s file', () {
      final s = AppState.sample();
      final theirs = s.filesFor('acme').firstWhere((f) =>
          !f.signedOriginal && f.ownerOrg != null && f.ownerOrg != s.org.name);
      expect(s.canManageAccess(theirs), isFalse);
    });
  });

  group('tasks and approvals', () {
    test('only the approving organization can decide', () {
      final s = AppState.sample();
      final mine = s.approvalById('AR-1')!;
      expect(s.canDecide(mine), isTrue);
      final r = s.requestApproval('acme',
          title: 'Extra photos',
          detail: 'Two shoots',
          approverOrg: 'Acme Corp',
          amount: 12000);
      expect(s.canDecide(r), isFalse);
      s.decideApproval(r, approve: true);
      expect(r.status, ApprovalStatus.pending);
      expect(s.approvalsWaitingOnMe.contains(r), isFalse);
    });

    test('a decision is recorded once, with who and why', () {
      final s = AppState.sample();
      final r = s.approvalById('AR-1')!;
      s.decideApproval(r, approve: false, note: 'Dates do not work');
      expect(r.status, ApprovalStatus.rejected);
      expect(r.decisionNote, 'Dates do not work');
      expect(r.history.last.what, contains('Rejected'));
      expect(s.canDecide(r), isFalse);
      s.decideApproval(r, approve: true);
      expect(r.status, ApprovalStatus.rejected);
    });

    test('task status changes are written to history', () {
      final s = AppState.sample();
      final t = s.tasksFor('acme').firstWhere((t) => !t.done);
      s.setTaskStatus('acme', t, TaskStatus.blocked);
      expect(t.status, TaskStatus.blocked);
      expect(t.history.last.what, contains('Blocked'));
      s.setTaskStatus('acme', t, TaskStatus.done);
      expect(t.done, isTrue);
    });
  });

  group('calls', () {
    test('demo call: AI joins visibly, transcribes and flags extra work',
        () async {
      final s = AppState.sample();
      final call = DemoCallSession(
        me: 'You',
        others: const [
          ('Arjun Mehta', 'Acme Corp'),
          ('Meera Joshi', 'Pixel & Co')
        ],
        aiInvited: true,
        analyze: (l) => l.text.contains('blog')
            ? CallSuggestion(
                text: 'Possible extra work', at: l.at, request: l.text)
            : null,
        speed: 0.01,
      );
      s.startCall('acme', video: true, aiInvited: true);
      await call.join(mic: true, cam: false);
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(call.phase, CallPhase.connected);
      expect(call.aiPresent, isTrue);
      expect(call.transcript, isNotEmpty);
      expect(call.suggestions.single.request, contains('blog'));

      await call.leave();
      final m = s.endCall('acme',
          length: const Duration(minutes: 3, seconds: 5),
          transcript: call.transcript,
          attendees: const ['You', 'Arjun Mehta']);
      call.dispose();
      expect(s.activeCalls.containsKey('acme'), isFalse);
      expect(m.aiPresent, isTrue);
      expect(m.summary, isNotNull);
      expect(m.transcript, isNotEmpty);
      expect(s.messagesFor('acme').last.text,
          startsWith('Video call ended · 03:05'));
    });

    test('a call without the AI has no summary', () {
      final s = AppState.sample();
      s.startCall('acme', video: false, aiInvited: false);
      final m = s.endCall('acme',
          length: const Duration(minutes: 1),
          transcript: const [],
          attendees: const ['You']);
      expect(m.summary, isNull);
      expect(m.aiPresent, isFalse);
    });
  });
}
