import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/realtime/realtime.dart';
import '../models/models.dart';
import '../theme/colors.dart';
import '../utils/format.dart';
import 'ai_engine.dart';
import 'contract_text.dart';
import 'contract_upload.dart';
import 'sample_data.dart';

/// All app data lives here for now (sample data, no backend).
/// Swap this for an API/repository layer later.
class AppState extends ChangeNotifier {
  AppState({
    required this.companies,
    required this.contracts,
    required this.holds,
    required this.invoices,
    required this.complaints,
    List<ChatMessage>? messages,
    List<Amendment>? amendments,
    List<Attachment>? documents,
    List<Workspace>? workspaces,
    List<Meeting>? meetings,
    List<OrgInvite>? invites,
    UserProfile? profile,
    Map<String, ContractText>? texts,
    List<ApprovalRequest>? approvals,
    List<AppNotification>? notifications,
  })  : messages = messages ?? [],
        texts = texts ?? {},
        approvals = approvals ?? [],
        notifications = notifications ?? [],
        amendments = amendments ?? [],
        documents = documents ?? [],
        workspaces = workspaces ?? [],
        meetings = meetings ?? [],
        invites = invites ?? [],
        profile = profile ?? UserProfile(name: 'You', email: ''),
        org = companies.first;

  factory AppState.sample() => buildSampleState();

  final List<Company> companies;
  final List<Contract> contracts;
  final List<Hold> holds;
  final List<Invoice> invoices;
  final List<Complaint> complaints;
  final List<ChatMessage> messages;
  final List<Amendment> amendments;

  /// Files uploaded straight to the workspace (chat attachments are
  /// collected from [messages]).
  final List<Attachment> documents;
  final List<Workspace> workspaces;
  final List<Meeting> meetings;
  final List<OrgInvite> invites;
  final UserProfile profile;

  /// Clause text per contract (the original signed version).
  final Map<String, ContractText> texts;
  final List<ApprovalRequest> approvals;
  final List<AppNotification> notifications;

  /// The organization you are acting for right now.
  Company org;

  int _holdSeq = 100;

  // ---------- Lookups ----------
  Contract contract(String id) => contracts.firstWhere((c) => c.id == id);
  Hold hold(String id) => holds.firstWhere((h) => h.id == id);

  List<Hold> holdsFor(String cid) =>
      holds.where((h) => h.contractId == cid).toList();
  List<Hold> get openHolds =>
      holds.where((h) => h.status == HoldStatus.awaiting).toList();
  List<Hold> openHoldsFor(String cid) =>
      openHolds.where((h) => h.contractId == cid).toList();

  List<Invoice> invoicesFor(String cid) =>
      invoices.where((i) => i.contractId == cid).toList();
  List<Invoice> get overdueInvoices =>
      invoices.where((i) => i.status == InvoiceStatus.overdue).toList();

  List<Complaint> get openComplaints =>
      complaints.where((c) => !c.resolved).toList();
  Complaint? openComplaintFor(String cid) {
    for (final c in complaints) {
      if (c.contractId == cid && !c.resolved) return c;
    }
    return null;
  }

  // ---------- Money ----------
  int leakageFor(String cid) {
    final holdMoney = openHoldsFor(cid)
        .where((h) => h.verdict == Verdict.additional)
        .fold<int>(0, (a, h) => a + h.amount);
    final overdue = invoicesFor(cid)
        .where((i) => i.status == InvoiceStatus.overdue)
        .fold<int>(0, (a, i) => a + i.amount);
    return holdMoney + overdue;
  }

  int get totalLeakage =>
      contracts.fold<int>(0, (a, c) => a + leakageFor(c.id));
  int get unbilledHoldCount =>
      openHolds.where((h) => h.verdict == Verdict.additional).length;
  int get awaitingAmount => openHolds.fold<int>(0, (a, h) => a + h.amount);

  int receivedFor(String? cid) => invoices
      .where((i) =>
          (cid == null || i.contractId == cid) &&
          i.status == InvoiceStatus.paid)
      .fold<int>(0, (a, i) => a + i.amount);
  int billedFor(String? cid) => invoices
      .where((i) => cid == null || i.contractId == cid)
      .fold<int>(0, (a, i) => a + i.amount);

  // ---------- Timeline (everything, per contract) ----------
  List<TimelineEvent> timelineFor(String cid) {
    final list = <TimelineEvent>[...contract(cid).events];

    for (final h in holdsFor(cid)) {
      final label = switch (h.status) {
        HoldStatus.approved => 'Hold · Approved',
        HoldStatus.declined => 'Hold · Declined',
        HoldStatus.awaiting => switch (h.verdict) {
            Verdict.additional => 'Hold · Additional',
            Verdict.clarify => 'Hold · Clarify',
            Verdict.covered => 'Hold · Covered',
          },
      };
      final money =
          h.amount > 0 ? ': ${fmtHours(h.hours)}, ${inr(h.amount)}' : '';
      final status = switch (h.status) {
        HoldStatus.awaiting => 'Waiting on client approval.',
        HoldStatus.approved =>
          'Approved by client ${fmtDay(h.decidedAt ?? h.createdAt)}.',
        HoldStatus.declined => 'Declined by client.',
      };
      list.add(TimelineEvent(
        at: h.createdAt,
        kind: EventKind.hold,
        label: label,
        holdId: h.id,
        title: '${h.request}$money',
        detail: 'Scope Judge: ${h.clause.split(':').first}. $status',
      ));
    }

    for (final c in complaints.where((c) => c.contractId == cid)) {
      list.add(TimelineEvent(
        at: c.raisedAt,
        kind: EventKind.complaint,
        title: '${c.title}, raised by client',
        detail:
            'SLA ${c.slaHours} h under ${c.clause}. Assigned to ${c.assignee}${c.resolved ? ', resolved.' : ', fix in review.'}',
      ));
    }

    for (final i in invoicesFor(cid)) {
      if (i.status == InvoiceStatus.overdue) {
        list.add(TimelineEvent(
          at: i.due,
          kind: EventKind.billOverdue,
          title: 'Invoice ${i.id}, ${inr(i.amount)}, ${daysAgo(i.due)} overdue',
          detail:
              'Reminder ${i.remindersSent} of 3 sent on WhatsApp and email.',
        ));
      } else if (i.status == InvoiceStatus.paid && i.paidAt != null) {
        list.add(TimelineEvent(
          at: i.paidAt!,
          kind: EventKind.payment,
          title: '${inr(i.amount)} received for ${i.label.toLowerCase()}',
          detail: 'Matched to ${i.id} automatically.',
        ));
      }
    }

    list.sort((a, b) => b.at.compareTo(a.at));
    return list;
  }

  // ---------- Scope Judge (rule-based stand-in for the real agent) ----------
  JudgeResult judge(String cid, String text) {
    final c = contract(cid);
    final t = text.toLowerCase();
    bool has(List<String> words) => words.any(t.contains);

    if (has(['revision', 'tweak', 'feedback', 'round', 'typo', 'fix', 'bug'])) {
      return JudgeResult(
        verdict: Verdict.covered,
        clause: c.revisionClause,
        reason: 'This is inside what you already agreed. Go ahead.',
        hours: 0,
        amount: 0,
        confidence: 91,
        goesTo: 'Logged to timeline',
      );
    }
    if (has([
      'screen',
      'page',
      'section',
      'blog',
      'feature',
      'new ',
      'add',
      'extra',
      'another',
      'more'
    ])) {
      final hours = has(['screen', 'page'])
          ? 16.0
          : has(['section', 'blog'])
              ? 12.0
              : 8.0;
      return JudgeResult(
        verdict: Verdict.additional,
        clause: c.scopeClause,
        reason: '${c.scopeSummary} This would be on top of that.',
        hours: hours,
        amount: (hours * c.ratePerHour).round(),
        confidence: 94,
        goesTo: 'Project lead, then client',
      );
    }
    return const JudgeResult(
      verdict: Verdict.clarify,
      clause: 'No clause in this contract covers it.',
      reason:
          'The contract does not say. We need your answer before any work starts.',
      hours: 0,
      amount: 0,
      confidence: 62,
      goesTo: 'Client, for a quick answer',
    );
  }

  Hold addHold({
    required String contractId,
    required String request,
    required JudgeResult result,
    required List<String> evidence,
  }) {
    final h = Hold(
      id: 'H-${_holdSeq++}',
      contractId: contractId,
      request: _sentence(request),
      found: 'You asked: “${request.trim()}”',
      clause: result.clause,
      reason: result.reason,
      hours: result.hours,
      amount: result.amount,
      verdict: result.verdict,
      createdAt: DateTime.now(),
      confidence: result.confidence,
      goesTo: result.goesTo,
      evidence: evidence,
      status: result.verdict == Verdict.covered
          ? HoldStatus.approved
          : HoldStatus.awaiting,
      decidedAt: result.verdict == Verdict.covered ? DateTime.now() : null,
    );
    holds.insert(0, h);
    notifyListeners();
    return h;
  }

  String _sentence(String s) {
    final t = s.trim();
    if (t.isEmpty) return t;
    final first = t[0].toUpperCase() + t.substring(1);
    return first.endsWith('.') ? first.substring(0, first.length - 1) : first;
  }

  // ---------- Workspaces ----------
  Workspace ws(String id) => workspaces.firstWhere((w) => w.id == id);

  Workspace? workspaceOfContract(String cid) {
    for (final w in workspaces) {
      if (w.contractIds.contains(cid)) return w;
    }
    return null;
  }

  /// Workspaces your current organization takes part in.
  List<Workspace> get myWorkspaces =>
      workspaces.where((w) => w.organizations.contains(org.name)).toList();

  List<Contract> contractsIn(String wid) =>
      [for (final id in ws(wid).contractIds) contract(id)];

  /// The contract chat requests are checked against first.
  Contract primaryContract(String wid) => contract(ws(wid).contractIds.first);

  List<Hold> holdsIn(String wid) =>
      holds.where((h) => ws(wid).contractIds.contains(h.contractId)).toList();
  List<Hold> openHoldsIn(String wid) =>
      holdsIn(wid).where((h) => h.status == HoldStatus.awaiting).toList();
  List<Invoice> invoicesIn(String wid) => invoices
      .where((i) => ws(wid).contractIds.contains(i.contractId))
      .toList();
  List<Complaint> openComplaintsIn(String wid) => complaints
      .where((c) => !c.resolved && ws(wid).contractIds.contains(c.contractId))
      .toList();
  List<Amendment> amendmentsIn(String wid) => amendments
      .where((a) => ws(wid).contractIds.contains(a.contractId))
      .toList()
    ..sort((a, b) => b.at.compareTo(a.at));
  List<Amendment> amendmentsFor(String cid) =>
      amendments.where((a) => a.contractId == cid).toList()
        ..sort((a, b) => b.at.compareTo(a.at));

  /// Version history of a contract: the signed original, then each
  /// amendment or change order in order. Newest first.
  List<({String label, String title, DateTime at, bool signed})> versionsOf(
      String cid) {
    final c = contract(cid);
    final changes = amendmentsFor(cid).reversed.toList();
    final out = [
      (
        label: 'v1',
        title: 'Original signed contract',
        at: c.start,
        signed: true
      ),
      for (var i = 0; i < changes.length; i++)
        (
          label: 'v${i + 2}',
          title: changes[i].title,
          at: changes[i].at,
          signed: changes[i].status == AmendmentStatus.signed,
        ),
    ];
    return out.reversed.toList();
  }

  List<TimelineEvent> timelineIn(String wid) => [
        for (final id in ws(wid).contractIds) ...timelineFor(id)
      ]..sort((a, b) => b.at.compareTo(a.at));

  List<Participant> participantsIn(String wid) => ws(wid).participants;

  /// Names as shown in the app ("You" for you), your side first.
  List<String> peopleFor(String wid) {
    final w = ws(wid);
    final mine = w.participants.where((p) => p.org == org.name && !p.invited);
    final others = w.participants.where((p) => p.org != org.name && !p.invited);
    return [
      for (final p in [...mine, ...others]) p.display
    ];
  }

  String membersFor(String wid) => peopleFor(wid).join(', ');

  /// First joined participant from an organization other than yours.
  Participant clientOf(String wid) => ws(wid).participants.firstWhere(
        (p) => p.org != org.name && !p.invited,
        orElse: () => ws(wid).participants.first,
      );

  void inviteParticipant(String wid,
      {required String name,
      required String email,
      required String orgName,
      required String title}) {
    final w = ws(wid);
    w.participants.add(Participant(
      name: name.trim(),
      email: email.trim(),
      org: orgName,
      title: title.trim(),
      invited: true,
    ));
    if (!w.organizations.contains(orgName)) w.organizations.add(orgName);
    _system(wid, '${name.trim()} ($orgName) was invited to the workspace');
    notifyListeners();
  }

  // ---------- Group chat ----------
  final Map<String, int> _unread = {};

  List<ChatMessage> messagesFor(String wid) =>
      messages.where((m) => m.workspaceId == wid).toList()
        ..sort((a, b) => a.at.compareTo(b.at));

  ChatMessage? lastMessageFor(String wid) {
    final list = messagesFor(wid);
    return list.isEmpty ? null : list.last;
  }

  /// Your workspaces, latest message first.
  List<Workspace> get chatOrder {
    return myWorkspaces
      ..sort((a, b) => (lastMessageFor(b.id)?.at ?? b.createdAt)
          .compareTo(lastMessageFor(a.id)?.at ?? a.createdAt));
  }

  int unreadFor(String wid) => _unread[wid] ?? 0;
  int get totalUnread =>
      myWorkspaces.fold<int>(0, (a, w) => a + unreadFor(w.id));

  void setUnread(String wid, int n) => _unread[wid] = n;

  void markRead(String wid) {
    if (unreadFor(wid) == 0) return;
    _unread[wid] = 0;
    final last = messagesFor(wid)
        .where((m) => m.sender != Sender.me && m.isHuman)
        .lastOrNull;
    if (last != null) {
      _rt?.publish(RtReceipt(wid, last.id, profile.name,
          read: true, at: DateTime.now()));
    }
    notifyListeners();
  }

  /// Only messages that ask for something get a scope check.
  static bool looksLikeRequest(String text) {
    final t = ' ${text.toLowerCase()} ';
    const cues = [
      '?',
      ' can ',
      ' could ',
      ' please',
      ' add',
      ' need',
      ' want',
      ' also ',
      ' change',
      ' new ',
      ' extra',
      ' fix',
      ' another',
      ' more ',
    ];
    return cues.any(t.contains);
  }

  /// Posts a message. Client requests are checked against the contract.
  /// [asClient] is a demo control: it types as the other party.
  ChatMessage? send(String wid, String text,
      {bool asClient = false, String? replyToId, String? threadId}) {
    final body = text.trim();
    if (body.isEmpty) return null;
    final primary = primaryContract(wid);
    final request = asClient && looksLikeRequest(body);
    final m = ChatMessage(
      workspaceId: wid,
      sender: asClient ? Sender.client : Sender.me,
      name: asClient ? clientOf(wid).name : 'You',
      text: body,
      at: DateTime.now(),
      check: request ? judge(primary.id, body) : null,
      checkedContractId: request ? primary.id : null,
      replyToId: replyToId,
      threadId: threadId,
      status: asClient
          ? DeliveryState.read
          : _rt == null
              ? DeliveryState.sent
              : DeliveryState.sending,
    );
    messages.add(m);
    if (!asClient) _publishMessage(m);
    notifyListeners();
    return m;
  }

  void _publishMessage(ChatMessage m) => _rt?.publish(RtMessage(
        workspaceId: m.workspaceId,
        id: m.id,
        authorName: profile.name,
        authorOrg: org.name,
        text: m.text,
        at: m.at,
        replyToId: m.replyToId,
        threadId: m.threadId,
      ));

  ChatMessage? messageById(String id) {
    for (final m in messages) {
      if (m.id == id) return m;
    }
    return null;
  }

  /// Messages in the main conversation (thread replies live in threads).
  List<ChatMessage> mainMessagesFor(String wid) =>
      messagesFor(wid).where((m) => m.threadId == null).toList();

  List<ChatMessage> threadReplies(String rootId) =>
      messages.where((m) => m.threadId == rootId).toList()
        ..sort((a, b) => a.at.compareTo(b.at));

  /// Newest matches first, including thread replies. Deleted text is gone.
  List<ChatMessage> searchMessages(String wid, String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    return messagesFor(wid)
        .where((m) =>
            !m.deleted &&
            (m.text.toLowerCase().contains(q) ||
                m.name.toLowerCase().contains(q) ||
                (m.attachment?.name.toLowerCase().contains(q) ?? false)))
        .toList()
        .reversed
        .toList();
  }

  // ---------- Edit / delete (the server enforces the same rules) ----------

  static const editWindow = Duration(minutes: 15);

  OrgRole myRoleIn(String wid) =>
      ws(wid).participants.where((p) => p.isMe).firstOrNull?.role ??
      OrgRole.member;

  bool _isAdmin(String wid) =>
      const [OrgRole.owner, OrgRole.admin].contains(myRoleIn(wid));

  /// Why a message can't be changed at all, or null.
  String? lockReason(ChatMessage m) {
    if (!m.isHuman) return 'Automatic and AI messages stay as posted.';
    if (m.deleted) return 'This message was deleted.';
    if (m.holdId != null) {
      return 'This message is evidence for ${m.holdId}, so it stays as sent.';
    }
    return null;
  }

  bool canEdit(ChatMessage m) =>
      lockReason(m) == null &&
      m.sender == Sender.me &&
      DateTime.now().difference(m.at) < editWindow;

  /// Your own messages, or anyone's if you administer the workspace.
  bool canDelete(ChatMessage m) =>
      lockReason(m) == null &&
      (m.sender == Sender.me || _isAdmin(m.workspaceId));

  void editMessage(ChatMessage m, String text) {
    final t = text.trim();
    if (!canEdit(m) || t.isEmpty || t == m.text) return;
    m.edits.add(m.text);
    m.text = t;
    m.editedAt = DateTime.now();
    _rt?.publish(RtEdit(m.workspaceId, m.id, t, m.editedAt!));
    notifyListeners();
  }

  void deleteMessage(ChatMessage m) {
    if (!canDelete(m)) return;
    m.deleted = true;
    m.deletedBy = m.sender == Sender.me ? 'You' : '${profile.name} (admin)';
    _rt?.publish(RtDelete(m.workspaceId, m.id, profile.name));
    notifyListeners();
  }

  /// Delivery and read state of your message, per participant.
  List<({String name, DateTime? delivered, DateTime? read})> receiptsFor(
          ChatMessage m) =>
      [
        for (final p in ws(m.workspaceId).participants)
          if (!p.isMe && !p.invited)
            (
              name: p.name,
              delivered: m.deliveredTo[p.name],
              read: m.readBy[p.name]
            ),
      ];

  DeliveryState _deliveryOf(ChatMessage m) {
    final others = receiptsFor(m);
    if (others.isEmpty) return DeliveryState.sent;
    if (others.every((r) => r.read != null)) return DeliveryState.read;
    if (others.every((r) => r.delivered != null)) {
      return DeliveryState.delivered;
    }
    return DeliveryState.sent;
  }

  /// Sample data: everyone has read your older messages.
  void backfillReceipts() {
    final now = DateTime.now();
    for (final m in messages) {
      if (m.sender != Sender.me) continue;
      for (final p in ws(m.workspaceId).participants) {
        if (p.isMe || p.invited) continue;
        final at = m.at.add(const Duration(minutes: 3));
        if (at.isAfter(now)) continue;
        m.deliveredTo[p.name] = m.at.add(const Duration(seconds: 20));
        m.readBy[p.name] = at;
      }
      m.status = _deliveryOf(m);
    }
  }

  // ---------- Realtime ----------
  RealtimeTransport? _rt;
  StreamSubscription<RtEvent>? _rtSub;

  /// Who is typing, per workspace.
  final Map<String, Set<String>> typingIn = {};

  /// The workspace chat on screen. Messages arriving there are read at once.
  String? viewing;

  RealtimeTransport? get realtime => _rt;
  RealtimeStatus get realtimeStatus =>
      _rt?.status.value ?? RealtimeStatus.online;

  void attachRealtime(RealtimeTransport t) {
    _rt = t;
    t.status.addListener(notifyListeners);
    _rtSub = t.events.listen(_onRealtime);
    t.connect();
  }

  Future<void> detachRealtime() async {
    final t = _rt;
    if (t == null) return;
    _rt = null;
    t.status.removeListener(notifyListeners);
    await _rtSub?.cancel();
    await t.dispose();
  }

  void setTyping(String wid, bool typing) =>
      _rt?.publish(RtTyping(wid, profile.name, typing: typing));

  void _onRealtime(RtEvent e) {
    // The server only sends your workspaces; check anyway.
    if (!workspaces.any((w) => w.id == e.workspaceId)) return;
    switch (e) {
      case RtAck(:final id):
        final m = messageById(id);
        if (m != null && m.status == DeliveryState.sending) {
          m.status = DeliveryState.sent;
        }
      case RtReceipt(:final id, :final by, :final read, :final at):
        final m = messageById(id);
        if (m == null || m.sender != Sender.me) break;
        m.deliveredTo.putIfAbsent(by, () => at);
        if (read) m.readBy[by] = at;
        m.status = _deliveryOf(m);
      case RtTyping(:final name, :final typing):
        final set = typingIn.putIfAbsent(e.workspaceId, () => {});
        typing ? set.add(name) : set.remove(name);
      case RtMessage():
        _receive(e);
      case RtEdit(:final id, :final text, :final at):
        final m = messageById(id);
        if (m != null && !m.deleted && m.text != text) {
          m.edits.add(m.text);
          m.text = text;
          m.editedAt = at;
        }
      case RtDelete(:final id, :final by):
        final m = messageById(id);
        if (m != null) {
          m.deleted = true;
          m.deletedBy = by;
        }
    }
    notifyListeners();
  }

  void _receive(RtMessage e) {
    if (messageById(e.id) != null) return;
    final wid = e.workspaceId;
    final p =
        ws(wid).participants.where((p) => p.name == e.authorName).firstOrNull;
    final sender = p?.isMe == true
        ? Sender.me
        : e.authorOrg == org.name
            ? Sender.team
            : Sender.client;
    final request = sender == Sender.client && looksLikeRequest(e.text);
    final primary = primaryContract(wid);
    messages.add(ChatMessage(
      id: e.id,
      workspaceId: wid,
      sender: sender,
      name: e.authorName,
      text: e.text,
      at: e.at,
      replyToId: e.replyToId,
      threadId: e.threadId,
      check: request ? judge(primary.id, e.text) : null,
      checkedContractId: request ? primary.id : null,
    ));
    typingIn[wid]?.remove(e.authorName);
    if (viewing == wid) {
      _rt?.publish(
          RtReceipt(wid, e.id, profile.name, read: true, at: DateTime.now()));
    } else {
      _unread[wid] = unreadFor(wid) + 1;
      notify(AppNotification(
        icon: Icons.chat_bubble_outline_rounded,
        title: '${e.authorName} · ${ws(wid).name}',
        body: e.text,
        at: e.at,
        workspaceId: wid,
        tab: WorkspaceTabs.chat,
      ));
    }
  }

  void _system(String wid, String text) => messages.add(ChatMessage(
        workspaceId: wid,
        sender: Sender.system,
        name: 'HoldMyScope',
        text: text,
        at: DateTime.now(),
      ));

  /// Turns a client request in the chat into a hold sent for approval.
  Hold holdFromMessage(ChatMessage m) {
    final cid = m.checkedContractId ?? primaryContract(m.workspaceId).id;
    final c = contract(cid);
    final h = addHold(
      contractId: cid,
      request: m.text,
      result: m.check ?? judge(cid, m.text),
      evidence: ['Group chat · ${m.name} · ${hm(m.at)}'],
    );
    m.holdId = h.id;
    _system(
      m.workspaceId,
      h.verdict == Verdict.clarify
          ? 'Hold ${h.id} sent to ${c.clientContact} to clarify before work starts'
          : 'Hold ${h.id} sent to ${c.clientContact} for approval · ${inr(h.amount)}',
    );
    notifyListeners();
    return h;
  }

  // ---------- Files, tasks, meetings ----------

  /// Files uploaded to the workspace plus chat attachments, newest first.
  /// Only files you are allowed to open (the server filters the same way).
  List<Attachment> filesFor(String wid) => [
        ...documents.where((d) => d.workspaceId == wid && canView(d)),
        for (final m in messages)
          if (m.workspaceId == wid && m.attachment != null && !m.deleted)
            m.attachment!,
      ]..sort((a, b) => b.at.compareTo(a.at));

  void shareFile(String wid, Attachment file, {String caption = ''}) {
    messages.add(ChatMessage(
      workspaceId: wid,
      sender: Sender.me,
      name: 'You',
      text: caption,
      at: file.at,
      attachment: file,
    ));
    notifyListeners();
  }

  final Map<String, List<TodoItem>> _extraTasks = {};

  List<TodoItem> tasksFor(String wid) => [
        for (final id in ws(wid).contractIds) ...contract(id).todos,
        ...?_extraTasks[wid],
      ]..sort((a, b) => a.due.compareTo(b.due));

  TodoItem addTask(String wid, String title, String assignee, DateTime due,
      {String description = '', String? clauseRef}) {
    final t = TodoItem(title.trim(), due,
        assignee: assignee,
        description: description.trim(),
        createdBy: 'You',
        clauseRef: clauseRef);
    t.history.add(HistoryEntry(
        DateTime.now(), 'You', 'Created and assigned to $assignee'));
    (_extraTasks[wid] ??= []).add(t);
    _system(wid, 'Task added for $assignee: ${t.title} · due ${fmtDate(due)}');
    notifyListeners();
    return t;
  }

  List<Meeting> meetingsFor(String wid) =>
      meetings.where((m) => m.workspaceId == wid).toList()
        ..sort((a, b) => b.at.compareTo(a.at));

  int _meetingSeq = 50;

  void scheduleMeeting(String wid, String title, DateTime at,
      {bool video = true}) {
    meetings.add(Meeting(
      id: 'M-${_meetingSeq++}',
      workspaceId: wid,
      title: title.trim(),
      at: at,
      length: const Duration(minutes: 30),
      attendees: peopleFor(wid),
      video: video,
    ));
    _system(wid,
        '${video ? 'Video' : 'Audio'} meeting scheduled: ${title.trim()} · ${fmtDay(at)}');
    notifyListeners();
  }

  /// Records a finished call. No transcript exists yet, so no AI summary.
  void logCall(String wid, {required bool video, required Duration length}) {
    meetings.add(Meeting(
      id: 'M-${_meetingSeq++}',
      workspaceId: wid,
      title: '${video ? 'Video' : 'Audio'} call',
      at: DateTime.now().subtract(length),
      length: length,
      attendees: peopleFor(wid),
      video: video,
      aiPresent: false,
    ));
    final mm = length.inMinutes.toString().padLeft(2, '0');
    final ss = (length.inSeconds % 60).toString().padLeft(2, '0');
    _system(wid, '${video ? 'Video' : 'Audio'} call ended · $mm:$ss');
    notifyListeners();
  }

  // ---------- Group Manager (shared AI for one workspace) ----------

  static const _ai = AiEngine();

  Set<String> get _myNames => {'You', profile.name};

  /// What the Group Manager may read: this workspace only.
  AiContext groupContext(String wid) {
    final cs = contractsIn(wid);
    return AiContext(
      kind: AssistantKind.groupManager,
      workspaces: [ws(wid)],
      contracts: cs,
      texts: {for (final c in cs) c.id: currentClauses(c.id)},
      messages: messagesFor(wid).where((m) => !m.deleted).toList(),
      meetings: meetingsFor(wid),
      invoices: invoicesIn(wid),
      holds: holdsIn(wid),
      tasks: [for (final t in tasksFor(wid)) (wid, t)],
      amendments: amendmentsIn(wid),
      approvals: approvalsIn(wid),
      events: [for (final e in timelineIn(wid)) (wid, e)],
      myNames: _myNames,
      myOrg: org.name,
      suggestions: [for (final x in suggestionsFor(wid)) (wid, x)],
    );
  }

  /// What the Personal Assistant may read: the workspaces you belong to in
  /// the current organization. Never its own thread into a group, never a
  /// group answer into its thread.
  AiContext personalContext() {
    final wss = myWorkspaces;
    final cs = [for (final w in wss) ...contractsIn(w.id)];
    return AiContext(
      kind: AssistantKind.personal,
      workspaces: wss,
      contracts: cs,
      texts: {for (final c in cs) c.id: currentClauses(c.id)},
      messages: [
        for (final w in wss) ...messagesFor(w.id).where((m) => !m.deleted)
      ],
      meetings: [for (final w in wss) ...meetingsFor(w.id)],
      invoices: [for (final w in wss) ...invoicesIn(w.id)],
      holds: [for (final w in wss) ...holdsIn(w.id)],
      tasks: [
        for (final w in wss)
          for (final t in tasksFor(w.id)) (w.id, t)
      ],
      amendments: [for (final w in wss) ...amendmentsIn(w.id)],
      approvals: [for (final w in wss) ...approvalsIn(w.id)],
      events: [
        for (final w in wss)
          for (final e in timelineIn(w.id)) (w.id, e)
      ],
      myNames: _myNames,
      myOrg: org.name,
      unread: {for (final w in wss) w.id: unreadFor(w.id)},
      suggestions: [
        for (final w in wss)
          for (final x in suggestionsFor(w.id).take(2)) (w.id, x)
      ],
    );
  }

  /// Posts your question in the chat and the Group Manager's answer after it.
  AiAnswer? askManager(String wid, String question) {
    final q = question.trim();
    if (q.isEmpty) return null;
    final now = DateTime.now();
    final asked = ChatMessage(
      workspaceId: wid,
      sender: Sender.me,
      name: 'You',
      text: '@Group Manager $q',
      at: now,
      status: _rt == null ? DeliveryState.sent : DeliveryState.sending,
    );
    messages.add(asked);
    _publishMessage(asked);
    final a = _ai.answer(groupContext(wid), q);
    messages.add(ChatMessage(
      workspaceId: wid,
      sender: Sender.ai,
      name: 'Group Manager',
      text: a.text,
      at: now.add(const Duration(seconds: 1)),
      evidence: a.refs.isEmpty
          ? 'Not found in this workspace'
          : a.refs.map((r) => r.label).join(' · '),
      answer: a,
    ));
    notifyListeners();
    return a;
  }

  /// Your rating of an AI answer. Private to you; goes to the AI team to
  /// improve answers, never into the group chat.
  void rateAnswer(AiAnswer a,
      {required bool helpful, String? reason, String? note}) {
    a.feedback = AiFeedback(
        helpful: helpful,
        reason: reason,
        note: note?.trim().isEmpty ?? true ? null : note!.trim(),
        at: DateTime.now());
    notifyListeners();
  }

  /// What the Group Manager would raise right now, each with its evidence.
  List<AiSuggestion> suggestionsFor(String wid) {
    final now = DateTime.now();
    final out = <AiSuggestion>[];

    for (final m in messagesFor(wid)) {
      final ch = m.check;
      if (m.sender == Sender.client &&
          m.holdId == null &&
          ch != null &&
          ch.verdict != Verdict.covered) {
        out.add(AiSuggestion(
          icon: Icons.back_hand_rounded,
          title: ch.verdict == Verdict.additional
              ? '${m.name} asked for extra work worth ${inr(ch.amount)}. It is not on hold yet.'
              : '${m.name} asked for something the contract does not cover. Ask before starting.',
          evidence:
              '“${m.text}” · ${fmtDay(m.at)} · ${ch.clause.split(':').first}',
          actionLabel: 'Hold it',
          action: () => holdFromMessage(m),
        ));
      }
    }

    for (final r in approvalsIn(wid).where(canDecide)) {
      out.add(AiSuggestion(
        icon: Icons.how_to_vote_outlined,
        title: '${r.requestedBy} is waiting for your decision on ${r.id}.',
        evidence:
            '${r.title}${r.amount > 0 ? ' · ${inr(r.amount)}' : ''} · asked ${fmtDay(r.at, withTime: false).toLowerCase()}',
        ref: EvidenceRef(EvidenceKind.approval, '${r.id} · ${r.title}',
            workspaceId: wid, targetId: r.id),
      ));
    }

    for (final h in openHoldsIn(wid)) {
      final waited = now.difference(h.createdAt).inDays;
      if (waited >= 1) {
        final who = contract(h.contractId).clientContact;
        out.add(AiSuggestion(
          icon: Icons.hourglass_top_rounded,
          title:
              '${h.id} has waited $waited day${waited == 1 ? '' : 's'} for $who.',
          evidence:
              '${h.request} · ${h.amount > 0 ? inr(h.amount) : 'needs an answer'}',
          actionLabel: 'Nudge in chat',
          action: () => send(wid,
              'Gentle reminder, ${who.split(' ').first}: ${h.id} (${h.request.toLowerCase()}) is waiting for your answer.'),
        ));
      }
    }

    for (final a in amendmentsIn(wid)) {
      if (a.status == AmendmentStatus.awaitingSignature) {
        out.add(AiSuggestion(
          icon: Icons.draw_outlined,
          title:
              '${a.title} is not signed yet. Until it is, the original terms apply.',
          evidence: '${a.id} · ${a.change}',
        ));
      }
    }

    for (final i in invoicesIn(wid)) {
      if (i.status == InvoiceStatus.overdue) {
        out.add(AiSuggestion(
          icon: Icons.receipt_long_rounded,
          title: '${i.id} for ${inr(i.amount)} is ${daysAgo(i.due)} overdue.',
          evidence:
              '${i.label} · due ${fmtDate(i.due)} · ${i.remindersSent} of 3 reminders sent',
          actionLabel: i.remindersSent < 3
              ? 'Send reminder ${i.remindersSent + 1} of 3'
              : null,
          action: i.remindersSent < 3 ? () => sendReminder(i) : null,
        ));
      }
    }

    for (final t in tasksFor(wid)) {
      final left = t.due.difference(now).inDays;
      if (!t.done && left <= 3) {
        out.add(AiSuggestion(
          icon: Icons.event_rounded,
          title: left < 0
              ? '“${t.title}” is overdue.'
              : '“${t.title}” is due ${fmtDay(t.due, withTime: false).toLowerCase()}.',
          evidence:
              'Task · ${t.assignee ?? primaryContract(wid).owner} · due ${fmtDate(t.due)}',
          actionLabel: 'Mark done',
          action: () => toggleTodo(t),
        ));
      }
    }

    for (final complaint in openComplaintsIn(wid)) {
      out.add(AiSuggestion(
        icon: Icons.timer_outlined,
        title:
            '${complaint.id} “${complaint.title}” must be fixed within ${complaint.slaHours} h.',
        evidence: 'SLA ${complaint.clause} · assigned to ${complaint.assignee}',
      ));
    }
    return out;
  }

  // ---------- Home dashboard (across your workspaces) ----------

  List<Workspace> get recentWorkspaces => chatOrder.take(4).toList();

  /// Things waiting on you or your team, most urgent first.
  List<HomeItem> get pendingActions {
    final out = <HomeItem>[];
    for (final w in myWorkspaces) {
      for (final r in approvalsIn(w.id).where(canDecide)) {
        out.add(HomeItem(
          icon: Icons.how_to_vote_outlined,
          title: 'Decide: ${r.title}',
          subtitle: '${w.name} · from ${r.requestedBy}',
          workspaceId: w.id,
          tab: WorkspaceTabs.approvals,
          at: r.at,
        ));
      }
      for (final a in amendmentsIn(w.id)) {
        if (a.status == AmendmentStatus.awaitingSignature) {
          out.add(HomeItem(
            icon: Icons.draw_outlined,
            title: 'Sign ${a.title.toLowerCase()}',
            subtitle: w.name,
            workspaceId: w.id,
            tab: WorkspaceTabs.contracts,
            at: a.at,
          ));
        }
      }
      for (final m in messagesFor(w.id)) {
        final ch = m.check;
        if (m.sender == Sender.client &&
            m.holdId == null &&
            ch != null &&
            ch.verdict != Verdict.covered) {
          out.add(HomeItem(
            icon: Icons.back_hand_rounded,
            title:
                'Hold “${m.text.length > 48 ? '${m.text.substring(0, 48)}…' : m.text}”',
            subtitle:
                '${w.name} · ${ch.amount > 0 ? inr(ch.amount) : 'needs clarification'}',
            workspaceId: w.id,
            tab: WorkspaceTabs.chat,
            at: m.at,
          ));
        }
      }
      for (final i in invoicesIn(w.id)) {
        if (i.status == InvoiceStatus.overdue) {
          out.add(HomeItem(
            icon: Icons.receipt_long_rounded,
            title: 'Chase ${i.id} · ${inr(i.amount)}',
            subtitle: '${w.name} · ${daysAgo(i.due)} overdue',
            workspaceId: w.id,
            tab: WorkspaceTabs.invoices,
            at: i.due,
          ));
        }
      }
      for (final c in openComplaintsIn(w.id)) {
        out.add(HomeItem(
          icon: Icons.timer_outlined,
          title: 'Fix ${c.id}: ${c.title}',
          subtitle:
              '${w.name} · ${fmtCountdown(c.deadline.difference(DateTime.now()))}',
          workspaceId: w.id,
          tab: WorkspaceTabs.overview,
          at: c.deadline,
        ));
      }
    }
    return out;
  }

  /// Dated items in the next two weeks (and anything already late).
  List<HomeItem> get upcomingDeadlines {
    final now = DateTime.now();
    final horizon = now.add(const Duration(days: 14));
    final out = <HomeItem>[];
    for (final w in myWorkspaces) {
      for (final t in tasksFor(w.id)) {
        if (!t.done && t.due.isBefore(horizon)) {
          out.add(HomeItem(
            icon: Icons.task_alt_rounded,
            title: t.title,
            subtitle:
                '${w.name} · ${t.assignee ?? primaryContract(w.id).owner}',
            workspaceId: w.id,
            tab: WorkspaceTabs.tasks,
            at: t.due,
          ));
        }
      }
      for (final i in invoicesIn(w.id)) {
        if (i.status == InvoiceStatus.due && i.due.isBefore(horizon)) {
          out.add(HomeItem(
            icon: Icons.receipt_long_outlined,
            title: '${i.label} due · ${inr(i.amount)}',
            subtitle: w.name,
            workspaceId: w.id,
            tab: WorkspaceTabs.invoices,
            at: i.due,
          ));
        }
      }
      for (final c in contractsIn(w.id)) {
        for (final r in c.reminders) {
          if (r.at.isAfter(now) && r.at.isBefore(horizon)) {
            out.add(HomeItem(
              icon: Icons.notifications_none_rounded,
              title: r.title,
              subtitle: w.name,
              workspaceId: w.id,
              tab: WorkspaceTabs.contracts,
              at: r.at,
            ));
          }
        }
      }
    }
    out.sort((a, b) => a.at!.compareTo(b.at!));
    return out;
  }

  List<Workspace> get workspacesWithUnread =>
      chatOrder.where((w) => unreadFor(w.id) > 0).toList();

  List<Hold> get myPendingApprovals => [
        for (final w in myWorkspaces) ...openHoldsIn(w.id),
      ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  /// The most important Group Manager suggestion from each workspace.
  List<(Workspace, AiSuggestion)> get aiAlerts => [
        for (final w in myWorkspaces)
          for (final sg in suggestionsFor(w.id).take(2)) (w, sg),
      ];

  List<Meeting> get recentMeetings {
    final ids = myWorkspaces.map((w) => w.id).toSet();
    final mine = meetings.where((m) => ids.contains(m.workspaceId)).toList();
    final upcoming = mine.where((m) => m.upcoming).toList()
      ..sort((a, b) => a.at.compareTo(b.at));
    final past = mine.where((m) => !m.upcoming).toList()
      ..sort((a, b) => b.at.compareTo(a.at));
    return [...upcoming.take(2), ...past.take(3)];
  }

  // ---------- Personal Assistant (private, across your workspaces) ----------
  final List<AssistantTurn> assistantThread = [];

  /// Answers privately from every workspace you can see. Never posts in a
  /// group chat.
  AiAnswer? askPersonal(String question) {
    final q = question.trim();
    if (q.isEmpty) return null;
    final now = DateTime.now();
    assistantThread.add(AssistantTurn(fromMe: true, text: q, at: now));
    final a = _ai.answer(personalContext(), q);
    final names = <String>[];
    for (final r in a.refs) {
      final n =
          workspaces.where((w) => w.id == r.workspaceId).firstOrNull?.name;
      if (n != null && !names.contains(n)) names.add(n);
    }
    assistantThread.add(AssistantTurn(
      fromMe: false,
      text: a.text,
      at: now.add(const Duration(seconds: 1)),
      sources: names,
      answer: a,
    ));
    notifyListeners();
    return a;
  }

  // ---------- Organizations & invitations ----------

  List<OrgInvite> get incomingInvites => invites
      .where((i) => i.incoming && i.status == InviteStatus.pending)
      .toList();
  List<OrgInvite> get sentInvites =>
      invites.where((i) => !i.incoming && i.orgName == org.name).toList();

  Company createOrganization(String name, String industry) {
    final n = name.trim();
    final c = Company(n, industry.trim(), 'New organization',
        n.isEmpty ? '?' : n[0].toUpperCase(), Hms.paper);
    companies.add(c);
    org = c;
    notifyListeners();
    return c;
  }

  void switchOrg(Company c) {
    org = c;
    notifyListeners();
  }

  int _inviteSeq = 10;

  void inviteToOrg(String email, OrgRole role) {
    invites.add(OrgInvite(
      id: 'I-${_inviteSeq++}',
      orgName: org.name,
      email: email.trim().toLowerCase(),
      role: role,
      from: profile.name,
      at: DateTime.now(),
      incoming: false,
    ));
    notifyListeners();
  }

  void respondToInvite(OrgInvite i, {required bool accept}) {
    i.status = accept ? InviteStatus.accepted : InviteStatus.declined;
    if (accept && !companies.any((c) => c.name == i.orgName)) {
      companies.add(
          Company(i.orgName, 'Invited', 'Member', i.orgName[0], Hms.paper));
    }
    notifyListeners();
  }

  void revokeInvite(OrgInvite i) {
    i.status = InviteStatus.revoked;
    notifyListeners();
  }

  /// Workspaces you can join with an invite code (stand-in for the server).
  final Map<String, void Function(AppState)> joinable = {};

  /// Joins a workspace by invite code. Returns its id, or null if unknown.
  String? joinWorkspace(String code) {
    final key = code.trim().toUpperCase();
    final existing = workspaces.where((w) => w.inviteCode == key);
    if (existing.isNotEmpty) {
      final w = existing.first;
      if (!w.organizations.contains(org.name)) w.organizations.add(org.name);
      if (!w.participants.any((p) => p.isMe)) {
        w.participants.add(Participant(
            name: profile.name,
            email: profile.email,
            org: org.name,
            title: profile.title,
            isMe: true));
      }
      notifyListeners();
      return w.id;
    }
    final add = joinable.remove(key);
    if (add == null) return null;
    add(this);
    final w = workspaces.last;
    _system(w.id, '${profile.name} joined from ${org.name}');
    notifyListeners();
    return w.id;
  }

  // ---------- New contract room (contract first) ----------

  int _roomSeq = 1;

  /// Room accents, picked in turn for new rooms.
  static const _roomAccents = [
    Hms.paper,
    Hms.additionalBg,
    Hms.coveredBg,
    Hms.clarifyBg
  ];

  /// Creates a contract room around an uploaded contract. The contract is
  /// required: scope checks, holds and approvals all point to it.
  ///
  /// You join as admin; [invitees] are invited and appear as pending until
  /// they accept. The contract is attached through [uploadContract], so it
  /// shows in Contracts and Files and is announced in the chat.
  Workspace createWorkspace({
    required String name,
    required String counterparty,
    required ContractUpload contract,
    String purpose = '',
    String kind = 'Statement of work',
    int ratePerHour = 0,
    List<({String name, String email, String title})> invitees = const [],
  }) {
    final title = name.trim();
    final client = counterparty.trim();
    if (title.isEmpty) {
      throw ArgumentError.value(name, 'name', 'Room name is required');
    }
    if (client.isEmpty) {
      throw ArgumentError.value(
          counterparty, 'counterparty', 'Counterparty is required');
    }
    final now = DateTime.now();
    final seq = _roomSeq++;
    final w = Workspace(
      id: 'w-new-${now.microsecondsSinceEpoch}',
      name: title,
      purpose: purpose.trim().isEmpty
          ? 'Contract room for $title with $client.'
          : purpose.trim(),
      organizations: [org.name, if (client != org.name) client],
      participants: [
        Participant(
          name: profile.name,
          email: profile.email,
          org: org.name,
          title: profile.title,
          role: OrgRole.admin,
          isMe: true,
        ),
      ],
      contractIds: [],
      createdAt: now,
      inviteCode: _newInviteCode(title, seq),
      initial: title[0].toUpperCase(),
      accent: _roomAccents[seq % _roomAccents.length],
    );
    workspaces.add(w);
    _system(w.id, 'You created “$title” for ${org.name} and $client.');
    for (final p in invitees) {
      inviteParticipant(w.id,
          name: p.name, email: p.email, orgName: client, title: p.title);
    }
    uploadContract(
      wid: w.id,
      title: title,
      counterparty: client,
      kind: kind,
      start: now,
      end: now.add(const Duration(days: 180)),
      ratePerHour: ratePerHour,
      fileName: contract.fileName,
      bytes: contract.bytes,
      text: contract.text,
      signed: contract.signed,
    );
    return w;
  }

  /// Invite code like "AC-4117": two letters of the name, four digits.
  /// Never collides with an existing room or a joinable sample code.
  String _newInviteCode(String name, int seq) {
    final letters = name.toUpperCase().replaceAll(RegExp('[^A-Z]'), '');
    final prefix =
        (letters.length >= 2 ? letters.substring(0, 2) : '${letters}RM')
            .substring(0, 2);
    var n = 4100 + seq * 37;
    String code() => '$prefix-${(n % 9000 + 1000)}';
    while (workspaces.any((w) => w.inviteCode == code()) ||
        joinable.containsKey(code())) {
      n += 7;
    }
    return code();
  }

  void updateProfile({String? name, String? title, String? phone}) {
    if (name != null) profile.name = name.trim();
    if (title != null) profile.title = title.trim();
    if (phone != null) profile.phone = phone.trim();
    notifyListeners();
  }

  // ---------- Actions ----------
  void approve(String holdId, {String? note}) {
    final h = hold(holdId);
    h.status = HoldStatus.approved;
    h.decidedAt = DateTime.now();
    h.decidedBy = contract(h.contractId).clientContact;
    h.decisionNote = note;
    final w = workspaceOfContract(h.contractId);
    if (w != null) {
      _system(w.id,
          '${contract(h.contractId).clientContact} approved ${h.id} · ${inr(h.amount)}');
    }
    notifyListeners();
  }

  void decline(String holdId, {String? note}) {
    final h = hold(holdId);
    h.status = HoldStatus.declined;
    h.decidedAt = DateTime.now();
    h.decidedBy = contract(h.contractId).clientContact;
    h.decisionNote = note;
    final w = workspaceOfContract(h.contractId);
    if (w != null) {
      _system(w.id, '${contract(h.contractId).clientContact} declined ${h.id}');
    }
    notifyListeners();
  }

  void askQuestion(String holdId, String q) {
    hold(holdId).questions.add(q);
    notifyListeners();
  }

  void toggleTodo(TodoItem t) {
    t.done = !t.done;
    t.history.add(HistoryEntry(
        DateTime.now(), 'You', t.done ? 'Marked done' : 'Reopened'));
    notifyListeners();
  }

  void markPaid(Invoice i) {
    i.status = InvoiceStatus.paid;
    i.paidAt = DateTime.now();
    notifyListeners();
  }

  void sendReminder(Invoice i) {
    if (i.remindersSent < 3) i.remindersSent++;
    notifyListeners();
  }

  void resolve(Complaint c) {
    c.resolved = true;
    notifyListeners();
  }

  // ---------- Contract text, versions, clauses ----------

  ContractText? textOf(String cid) => texts[cid];

  /// Amendments of a contract, oldest first (v2, v3…).
  List<Amendment> _chrono(String cid) => amendmentsFor(cid).reversed.toList();

  List<Clause> originalClauses(String cid) => texts[cid]?.clauses ?? const [];

  /// Clauses as of version [v] (1 = original), signed or not.
  List<Clause> clausesAtVersion(String cid, int v) =>
      applyChanges(originalClauses(cid), _chrono(cid).take(v - 1));

  /// What is in force today: the original plus signed changes only.
  List<Clause> currentClauses(String cid) => applyChanges(originalClauses(cid),
      _chrono(cid).where((a) => a.status == AmendmentStatus.signed));

  Clause? clauseAt(String cid, String ref) =>
      currentClauses(cid).where((c) => c.ref == ref).firstOrNull;

  Clause? originalClause(String cid, String ref) =>
      originalClauses(cid).where((c) => c.ref == ref).firstOrNull;

  /// Signed amendments and drafts that touch [ref].
  List<Amendment> amendmentsTouching(String cid, String ref) =>
      _chrono(cid).where((a) => a.changes.any((ch) => ch.ref == ref)).toList();

  /// Who must do what, read from the clauses in force. An interpretation.
  List<Obligation> obligationsOf(String cid) {
    final t = texts[cid];
    if (t == null) return const [];
    if (t.extracted) return t.obligations;
    return extractObligations(currentClauses(cid),
        parties: extractParties(originalClauses(cid)));
  }

  bool _mentions(String? text, String ref) =>
      text != null &&
      RegExp('${RegExp.escape(ref)}(?![0-9a-z]|\\.[0-9])').hasMatch(text);

  /// Conversations and records that refer to a clause.
  ({
    List<ChatMessage> messages,
    List<Hold> holds,
    List<TodoItem> tasks,
    List<ApprovalRequest> approvals,
  }) relatedTo(String cid, String ref) {
    final w = workspaceOfContract(cid);
    final holdsHere =
        holds.where((h) => h.contractId == cid && _mentions(h.clause, ref));
    final holdIds = holdsHere.map((h) => h.id).toSet();
    return (
      messages: w == null
          ? const []
          : messagesFor(w.id)
              .where((m) =>
                  !m.deleted &&
                  (_mentions(m.text, ref) ||
                      (m.checkedContractId == cid &&
                          _mentions(m.check?.clause, ref)) ||
                      (m.holdId != null && holdIds.contains(m.holdId)) ||
                      (m.answer?.refs.any((r) => r.targetId == '$cid|$ref') ??
                          false)))
              .toList()
              .reversed
              .toList(),
      holds: holdsHere.toList(),
      tasks: w == null
          ? const []
          : tasksFor(w.id).where((t) => t.clauseRef == ref).toList(),
      approvals: approvals
          .where((r) => r.contractId == cid && r.clauseRef == ref)
          .toList(),
    );
  }

  final Map<String, Future<Uint8List?>> _pdfCache = {};

  /// The file's bytes. Sample signed contracts have no real file, so a PDF
  /// is generated from their recorded text (see [isGeneratedSample]).
  Future<Uint8List?> documentBytes(Attachment f) {
    if (f.bytes != null) return Future.value(f.bytes);
    return _pdfCache.putIfAbsent(f.id, () async {
      final cid = f.contractId;
      if (!isGeneratedSample(f) || cid == null) return null;
      final c = contract(cid);
      return buildContractPdf(
        title: '${c.client} · ${c.title}',
        subtitle: c.kindLabel,
        clauses: originalClauses(cid),
        signatories: [
          '${c.clientContact}, ${c.client}',
          '${c.owner}, ${companies.first.name}',
        ],
        signedOn: c.start,
      );
    });
  }

  bool isGeneratedSample(Attachment f) =>
      f.bytes == null &&
      f.signedOriginal &&
      f.isPdf &&
      texts[f.contractId] != null;

  /// Adds an uploaded contract to a workspace. The clauses were read from
  /// the file automatically and are marked as such.
  Contract uploadContract({
    required String wid,
    required String title,
    required String counterparty,
    required String kind,
    required DateTime start,
    required DateTime end,
    required int ratePerHour,
    required String fileName,
    required Uint8List bytes,
    required ContractText text,
    required bool signed,
  }) {
    final w = ws(wid);
    final id = 'c-${DateTime.now().microsecondsSinceEpoch}';
    final contact = w.participants
        .where((p) => p.org == counterparty && !p.invited)
        .firstOrNull
        ?.name;
    final clauses = text.clauses;
    Clause? pick(List<String> words) => clauses
        .where((c) => words.any((x) => c.heading.toLowerCase().contains(x)))
        .firstOrNull;
    final scope = pick(['scope', 'service', 'deliverable', 'work']) ??
        clauses.where((c) => c.ref != '§1').firstOrNull;
    final change = pick(['change', 'revision', 'variation', 'amend']) ?? scope;
    String cite(Clause? c) => c == null
        ? 'Not found in the uploaded file.'
        : '${text.docLabel} ${c.ref}: “${c.text}”';
    final c = Contract(
      id: id,
      client: counterparty,
      title: title.trim(),
      kindLabel: signed ? kind : '$kind · draft, not signed',
      meta: kind,
      filter: kind.split(' ').first,
      initial: counterparty.isEmpty ? '?' : counterparty[0].toUpperCase(),
      accent: Hms.paper,
      start: start,
      end: end,
      owner: profile.name,
      clientContact: contact ?? counterparty,
      ratePerHour: ratePerHour,
      scopeClause: cite(scope),
      scopeSummary: scope == null
          ? 'Scope not found in the uploaded file.'
          : 'Uploaded contract, ${scope.ref}: ${scope.text}',
      revisionClause: cite(change),
    );
    contracts.add(c);
    w.contractIds.add(id);
    texts[id] = text;
    documents.add(Attachment(
      workspaceId: wid,
      contractId: id,
      name: fileName,
      kind: AttachmentKind.document,
      sizeBytes: bytes.length,
      by: 'You',
      at: DateTime.now(),
      bytes: bytes,
      signedOriginal: signed,
    ));
    _system(
        wid,
        'You added ${signed ? 'the signed' : 'a draft'} contract “${c.title}” with $counterparty. '
        '${clauses.length} clauses were read automatically; check them against the PDF.');
    notifyListeners();
    return c;
  }

  // ---------- Document permissions ----------

  /// Signed originals are open to every party. Other files follow [Attachment.access].
  bool canView(Attachment f) {
    if (f.signedOriginal || f.access == DocAccess.everyone) return true;
    if (f.by == 'You') return true;
    final ours = (f.ownerOrg ?? org.name) == org.name;
    return switch (f.access) {
      DocAccess.myOrg => ours,
      DocAccess.named => f.allowed.contains(profile.name),
      DocAccess.everyone => true,
    };
  }

  /// Uploads a file to the workspace's Files. Only files everyone may open
  /// are announced in the chat.
  void uploadDocument(String wid, Attachment f, DocAccess access,
      [List<String> people = const []]) {
    f.access = access;
    f.allowed
      ..clear()
      ..addAll(people);
    documents.add(f);
    if (access == DocAccess.everyone) {
      _system(wid, 'You shared ${f.name} in Files');
    }
    notifyListeners();
  }

  bool canManageAccess(Attachment f) =>
      !f.signedOriginal &&
      (f.by == 'You' ||
          ((f.ownerOrg ?? org.name) == org.name && _isAdmin(f.workspaceId)));

  void setAccess(Attachment f, DocAccess access,
      [List<String> people = const []]) {
    if (!canManageAccess(f)) return;
    f.access = access;
    f.allowed
      ..clear()
      ..addAll(people);
    notifyListeners();
  }

  String accessLabel(Attachment f) {
    if (f.signedOriginal) return 'Every party · signed original';
    return switch (f.access) {
      DocAccess.everyone => 'Everyone in this workspace',
      DocAccess.myOrg => 'Only ${f.ownerOrg ?? org.name}',
      DocAccess.named => f.allowed.isEmpty
          ? 'Only the uploader'
          : 'Only ${f.allowed.join(', ')}',
    };
  }

  // ---------- Tasks ----------

  List<TodoItem> get _allTasks => [
        for (final c in contracts) ...c.todos,
        for (final l in _extraTasks.values) ...l,
      ];

  TodoItem? taskById(String id) =>
      _allTasks.where((t) => t.id == id).firstOrNull;

  /// "Riya Shah · Pixel & Co" — who is responsible, and for which side.
  String responsibleLabel(String wid, TodoItem t) {
    final who = t.assignee ?? primaryContract(wid).owner;
    if (_myNames.contains(who)) return 'You · ${org.name}';
    final p = ws(wid).participants.where((p) => p.name == who).firstOrNull;
    return p == null ? who : '$who · ${p.org}';
  }

  bool isMine(TodoItem t) => _myNames.contains(t.assignee);

  void setTaskStatus(String wid, TodoItem t, TaskStatus status) {
    if (t.status == status) return;
    t.status = status;
    t.history
        .add(HistoryEntry(DateTime.now(), 'You', 'Status: ${status.label}'));
    _system(wid, '“${t.title}” is now ${status.label.toLowerCase()}');
    notifyListeners();
  }

  void assignTask(String wid, TodoItem t, String who) {
    if (t.assignee == who) return;
    t.assignee = who;
    t.history.add(HistoryEntry(DateTime.now(), 'You', 'Assigned to $who'));
    _system(wid, '$who is now responsible for “${t.title}”');
    notifyListeners();
  }

  void setTaskDue(String wid, TodoItem t, DateTime due) {
    t.due = due;
    t.history
        .add(HistoryEntry(DateTime.now(), 'You', 'Due date: ${fmtDate(due)}'));
    notifyListeners();
  }

  void commentOnTask(TodoItem t, String text, {Attachment? file}) {
    if (text.trim().isEmpty && file == null) return;
    t.comments.add(Comment(
        author: 'You',
        text: text.trim(),
        at: DateTime.now(),
        attachment: file));
    if (file != null) {
      t.evidence.add(file);
      t.history
          .add(HistoryEntry(DateTime.now(), 'You', 'Attached ${file.name}'));
    }
    notifyListeners();
  }

  // ---------- Approvals ----------
  int _approvalSeq = 20;

  List<ApprovalRequest> approvalsIn(String wid) =>
      approvals.where((r) => r.workspaceId == wid).toList()
        ..sort((a, b) => b.at.compareTo(a.at));

  ApprovalRequest? approvalById(String id) =>
      approvals.where((r) => r.id == id).firstOrNull;

  /// Only members of the approving organization may decide (the server
  /// checks this too). Guests never decide.
  bool canDecide(ApprovalRequest r) =>
      r.status == ApprovalStatus.pending &&
      r.approverOrg == org.name &&
      myRoleIn(r.workspaceId) != OrgRole.guest;

  String whoDecides(ApprovalRequest r) {
    if (r.approverOrg == org.name)
      return 'You or another member of ${org.name}';
    final names = ws(r.workspaceId)
        .participants
        .where((p) => p.org == r.approverOrg && !p.invited)
        .map((p) => p.name);
    return names.isEmpty
        ? r.approverOrg
        : '${names.join(' or ')} (${r.approverOrg})';
  }

  List<ApprovalRequest> get approvalsWaitingOnMe => [
        for (final w in myWorkspaces) ...approvalsIn(w.id).where(canDecide),
      ];

  void decideApproval(ApprovalRequest r,
      {required bool approve, String? note}) {
    if (!canDecide(r)) return;
    final now = DateTime.now();
    r.status = approve ? ApprovalStatus.approved : ApprovalStatus.rejected;
    r.decidedBy = profile.name;
    r.decidedAt = now;
    r.decisionNote = note?.trim().isEmpty ?? true ? null : note!.trim();
    r.history.add(HistoryEntry(now, profile.name,
        '${approve ? 'Approved' : 'Rejected'}${r.decisionNote == null ? '' : ': “${r.decisionNote}”'}'));
    _system(r.workspaceId,
        '${profile.name} ${approve ? 'approved' : 'rejected'} ${r.id}: ${r.title}');
    notifyListeners();
  }

  ApprovalRequest requestApproval(
    String wid, {
    required String title,
    required String detail,
    required String approverOrg,
    int amount = 0,
    bool sensitive = true,
    List<Attachment> evidence = const [],
  }) {
    final r = ApprovalRequest(
      id: 'AR-${_approvalSeq++}',
      workspaceId: wid,
      contractId: primaryContract(wid).id,
      title: title.trim(),
      detail: detail.trim(),
      requestedBy: profile.name,
      requestedByOrg: org.name,
      approverOrg: approverOrg,
      at: DateTime.now(),
      amount: amount,
      sensitive: sensitive,
      evidence: [...evidence],
    );
    r.history.add(HistoryEntry(
        r.at, profile.name, 'Requested approval from $approverOrg'));
    approvals.add(r);
    _system(wid,
        '${profile.name} asked $approverOrg to approve ${r.id}: ${r.title}');
    notifyListeners();
    return r;
  }

  void commentOnApproval(ApprovalRequest r, String text) {
    if (text.trim().isEmpty) return;
    r.comments
        .add(Comment(author: 'You', text: text.trim(), at: DateTime.now()));
    notifyListeners();
  }

  void commentOnHold(Hold h, String text) {
    if (text.trim().isEmpty) return;
    h.comments
        .add(Comment(author: 'You', text: text.trim(), at: DateTime.now()));
    notifyListeners();
  }

  /// The audit trail of a hold, oldest first.
  List<HistoryEntry> holdHistory(Hold h) {
    final c = contract(h.contractId);
    return [
      HistoryEntry(h.createdAt, c.owner,
          'Sent to ${c.clientContact} · Scope Judge: ${h.verdict.name}, ${h.confidence}% sure'),
      for (final q in h.questions)
        HistoryEntry(h.createdAt, c.clientContact, 'Asked: “$q”'),
      ...h.history,
      if (h.decidedAt != null && h.status != HoldStatus.awaiting)
        HistoryEntry(h.decidedAt!, h.decidedBy ?? c.clientContact,
            '${h.status == HoldStatus.approved ? 'Approved' : 'Declined'}${h.decisionNote == null ? '' : ': “${h.decisionNote}”'}'),
    ]..sort((a, b) => a.at.compareTo(b.at));
  }

  // ---------- Notifications ----------

  int get unreadNotifications => notifications.where((n) => !n.read).length;

  /// Adds a notification. Callers notify listeners.
  void notify(AppNotification n) => notifications.insert(0, n);

  void markNotificationsRead() {
    for (final n in notifications) {
      n.read = true;
    }
    notifyListeners();
  }

  void readNotification(AppNotification n) {
    if (n.read) return;
    n.read = true;
    notifyListeners();
  }

  // ---------- Calls ----------
  final Map<String, ActiveCall> activeCalls = {};
  int _callSeq = 1;

  ActiveCall startCall(String wid,
      {required bool video, required bool aiInvited}) {
    final existing = activeCalls[wid];
    if (existing != null) return existing;
    final c = activeCalls[wid] = ActiveCall(
      id: 'call-${_callSeq++}',
      workspaceId: wid,
      video: video,
      startedBy: profile.name,
      startedAt: DateTime.now(),
      aiInvited: aiInvited,
    );
    _system(wid,
        '${video ? 'Video' : 'Audio'} call started by ${profile.name}${aiInvited ? ' · Group Manager is taking notes' : ''}');
    notifyListeners();
    return c;
  }

  /// Ends the call and files it as a meeting, with an AI summary when the
  /// Group Manager was present and something was said.
  Meeting endCall(String wid,
      {required Duration length,
      required List<TranscriptLine> transcript,
      required List<String> attendees}) {
    final call = activeCalls.remove(wid);
    final video = call?.video ?? true;
    final ai = call?.aiInvited ?? false;
    final sum = ai && transcript.any((l) => !l.isAi)
        ? summarizeTranscript(transcript, clauses: [
            for (final c in contractsIn(wid)) ...currentClauses(c.id)
          ])
        : null;
    final m = Meeting(
      id: 'M-${_meetingSeq++}',
      workspaceId: wid,
      title: '${video ? 'Video' : 'Audio'} call',
      at: DateTime.now().subtract(length),
      length: length,
      attendees: attendees,
      video: video,
      aiPresent: ai,
      summary: sum?.summary,
      decisions: sum?.decisions ?? const [],
      actionItems: sum?.actions ?? const [],
      transcript: transcript,
      scopeFlags: sum?.flags ?? const [],
    );
    meetings.add(m);
    final mm = length.inMinutes.toString().padLeft(2, '0');
    final ss = (length.inSeconds % 60).toString().padLeft(2, '0');
    _system(wid,
        '${video ? 'Video' : 'Audio'} call ended · $mm:$ss${sum != null ? ' · AI summary ready in Meetings' : ''}');
    notifyListeners();
    return m;
  }

  /// Meetings whose summary you already shared in the chat.
  final Set<String> postedSummaries = {};

  /// Holds a request someone made out loud in a call.
  Hold holdFromTranscript(String wid, TranscriptLine l, Meeting m) {
    final cid = primaryContract(wid).id;
    final h = addHold(
      contractId: cid,
      request: l.text,
      result: judge(cid, l.text),
      evidence: ['Call transcript · ${l.speaker} · ${fmtDay(l.at)}'],
    );
    _system(wid,
        'Hold ${h.id} created from ${m.title.toLowerCase()} · ${h.amount > 0 ? inr(h.amount) : 'to clarify'}');
    notifyListeners();
    return h;
  }

  Meeting? meetingById(String id) =>
      meetings.where((m) => m.id == id).firstOrNull;

  /// Shares a meeting summary in the group chat. Only on your request.
  void postMeetingSummary(Meeting m) {
    if (m.summary == null || postedSummaries.contains(m.id)) return;
    postedSummaries.add(m.id);
    final b =
        StringBuffer('Summary of ${m.title} (${fmtDay(m.at)}): ${m.summary}');
    if (m.decisions.isNotEmpty)
      b.write('\nDecisions: ${m.decisions.join('; ')}.');
    if (m.actionItems.isNotEmpty)
      b.write('\nAction items: ${m.actionItems.join('; ')}.');
    final a = AiAnswer(
      assistant: AssistantKind.groupManager,
      question: 'Summarise ${m.title}',
      text: b.toString(),
      refs: [
        EvidenceRef(
            EvidenceKind.meeting, 'Meeting · ${m.title} · ${fmtDate(m.at)}',
            workspaceId: m.workspaceId, targetId: m.id),
      ],
    );
    messages.add(ChatMessage(
      workspaceId: m.workspaceId,
      sender: Sender.ai,
      name: 'Group Manager',
      text: a.text,
      at: DateTime.now(),
      evidence: a.refs.first.label,
      answer: a,
    ));
    notifyListeners();
  }

  // ---------- Ask the Contract (canned answers, with sources) ----------
  /// Answers from one contract's own data ("Ask the Contract").
  AskAnswer ask(String cid, String question) =>
      _answer([contract(cid)], question);

  /// Answers only from [cs] (and [extraTasks]), so one workspace never sees
  /// another's data. With several contracts, each is named in the answer.
  AskAnswer _answer(List<Contract> cs, String question,
      {List<TodoItem> extraTasks = const []}) {
    final t = question.toLowerCase();
    bool has(List<String> w) => w.any(t.contains);
    String ref(String clause) => clause.split(':').first;
    String body(String clause) {
      final i = clause.indexOf(':');
      return i < 0 ? clause : clause.substring(i + 1).trim();
    }

    final many = cs.length > 1;
    String per(String Function(Contract) f) =>
        cs.map((c) => many ? '${c.title}: ${f(c)}' : f(c)).join(' ');
    final ids = cs.map((c) => c.id).toSet();

    if (has(['revision', 'round', 'change'])) {
      return AskAnswer(
          many
              ? per((c) => body(c.revisionClause))
              : 'The contract says: ${body(cs.first.revisionClause)}',
          source: cs.map((c) => ref(c.revisionClause)).join(' · '),
          verdict: Verdict.covered);
    }
    if (has(['screen', 'page', 'scope', 'annex', 'cover', 'include'])) {
      return AskAnswer(
          '${per((c) => c.scopeSummary)} Anything beyond that is extra and should be held before work starts.',
          source: cs.map((c) => ref(c.scopeClause)).join(' · '));
    }
    if (has(['pay', 'invoice', 'money', 'paid', 'owe', 'bill'])) {
      final list = invoices.where((i) => ids.contains(i.contractId)).toList();
      final received = list
          .where((i) => i.status == InvoiceStatus.paid)
          .fold<int>(0, (a, i) => a + i.amount);
      final billed = list.fold<int>(0, (a, i) => a + i.amount);
      final overdue =
          list.where((i) => i.status == InvoiceStatus.overdue).toList();
      final overdueText = overdue.isEmpty
          ? 'Nothing is overdue.'
          : '${overdue.map((i) => '${i.id} (${inr(i.amount)})').join(', ')} ${overdue.length == 1 ? 'is' : 'are'} overdue.';
      return AskAnswer(
          'Received ${inr(received)} of ${inr(billed)} billed. $overdueText',
          source: 'Invoices in this workspace');
    }
    if (has(['sla', 'bug', 'support', 'complaint', 'response', 'outage'])) {
      final open = complaints
          .where((c) => !c.resolved && ids.contains(c.contractId))
          .toList();
      return open.isEmpty
          ? const AskAnswer('No complaints are open.', source: 'Complaints log')
          : AskAnswer(
              open
                  .map((o) =>
                      '${o.id} “${o.title}” has a ${o.slaHours} h fix window, assigned to ${o.assignee}.')
                  .join(' '),
              source: open.map((o) => 'SLA ${o.clause}').join(' · '));
    }
    if (has(['hold', 'approv', 'waiting', 'pending', 'extra'])) {
      final open = holds
          .where((h) =>
              h.status == HoldStatus.awaiting && ids.contains(h.contractId))
          .toList();
      return AskAnswer(
          open.isEmpty
              ? 'Nothing is waiting for approval.'
              : '${open.length} waiting: ${open.map((h) => '${h.id} ${h.request.toLowerCase()}').join('; ')}.',
          source: 'Approvals in this workspace');
    }
    if (has(['task', 'todo', 'to do', 'next', 'who'])) {
      final open = [for (final c in cs) ...c.todos, ...extraTasks]
          .where((x) => !x.done)
          .toList()
        ..sort((a, b) => a.due.compareTo(b.due));
      return AskAnswer(
          open.isEmpty
              ? 'No open tasks.'
              : open
                  .take(3)
                  .map((x) =>
                      '${x.title} (${x.assignee ?? cs.first.owner}, due ${fmtDate(x.due)})')
                  .join('; '),
          source: 'Tasks in this workspace');
    }
    if (has(['launch', 'deadline', 'date', 'delay', 'end', 'when'])) {
      final decided = [
        for (final c in cs)
          ...c.events.where((e) => e.kind == EventKind.decided)
      ]..sort((a, b) => b.at.compareTo(a.at));
      if (decided.isNotEmpty) {
        final d = decided.first;
        return AskAnswer('${d.title}. ${d.detail}',
            source: 'Decision · ${fmtDay(d.at)}');
      }
      return AskAnswer(
          per((c) =>
              'runs ${fmtDate(c.start)} ${c.start.year} to ${fmtDate(c.end)} ${c.end.year}.'),
          source: cs.map((c) => c.kindLabel).join(' · '));
    }
    return const AskAnswer(
        'I can\'t find this in the contracts or the workspace history. Ask the client and hold the work until they answer.',
        verdict: Verdict.clarify);
  }
}

/// Makes [AppState] available to the whole widget tree.
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child})
      : super(notifier: state);

  /// Rebuilds the caller when state changes.
  static AppState of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;

  /// Read once, no rebuild (use in callbacks).
  static AppState read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}
