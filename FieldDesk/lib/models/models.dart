import 'dart:typed_data';

import 'package:flutter/material.dart';

enum Verdict { covered, additional, clarify }

enum HoldStatus { awaiting, approved, declined }

enum EventKind { hold, complaint, decided, done, billOverdue, payment }

enum InvoiceStatus { paid, due, overdue }

class Company {
  const Company(
      this.name, this.industry, this.packName, this.initial, this.color);
  final String name;
  final String industry;
  final String packName;
  final String initial;
  final Color color;
}

class TimelineEvent {
  const TimelineEvent({
    required this.at,
    required this.kind,
    required this.title,
    required this.detail,
    this.label,
    this.holdId,
  });
  final DateTime at;
  final EventKind kind;
  final String title;
  final String detail;
  final String? label; // override pill text
  final String? holdId;
}

enum TaskStatus { todo, inProgress, blocked, done }

extension TaskStatusLabel on TaskStatus {
  String get label => switch (this) {
        TaskStatus.todo => 'To do',
        TaskStatus.inProgress => 'In progress',
        TaskStatus.blocked => 'Blocked',
        TaskStatus.done => 'Done',
      };
}

/// A comment on a task or an approval.
class Comment {
  Comment({
    required this.author,
    required this.text,
    required this.at,
    this.attachment,
  });
  final String author;
  final String text;
  final DateTime at;
  final Attachment? attachment;
}

/// One line in the audit trail of a task or approval.
class HistoryEntry {
  const HistoryEntry(this.at, this.who, this.what);
  final DateTime at;
  final String who;
  final String what;
}

class TodoItem {
  TodoItem(
    this.title,
    this.due, {
    bool done = false,
    this.assignee,
    String? id,
    this.description = '',
    this.createdBy,
    this.clauseRef,
    this.status = TaskStatus.todo,
  }) : id = id ?? 'T-${_seq++}' {
    if (done) status = TaskStatus.done;
  }

  static int _seq = 1;

  final String id;
  String title;
  DateTime due;
  TaskStatus status;
  String description;

  /// Who is responsible. Null means the contract owner.
  String? assignee;

  /// Who asked for it.
  final String? createdBy;

  /// The contract clause this task comes from, e.g. "§5.1".
  final String? clauseRef;

  final List<Comment> comments = [];
  final List<Attachment> evidence = [];
  final List<HistoryEntry> history = [];

  bool get done => status == TaskStatus.done;
  set done(bool v) => status = v ? TaskStatus.done : TaskStatus.todo;
}

class Reminder {
  const Reminder(this.title, this.at);
  final String title;
  final DateTime at;
}

class Contract {
  const Contract({
    required this.id,
    required this.client,
    required this.title,
    required this.kindLabel,
    required this.meta,
    required this.filter,
    required this.initial,
    required this.accent,
    required this.start,
    required this.end,
    required this.owner,
    required this.clientContact,
    required this.ratePerHour,
    required this.scopeClause,
    required this.scopeSummary,
    required this.revisionClause,
    this.todos = const [],
    this.reminders = const [],
    this.events = const [],
  });

  final String id;
  final String client;
  final String title;
  final String kindLabel; // "Statement of work · fixed scope"
  final String meta; // "SOW · fixed scope"
  final String filter; // SOW / Retainer / SLA / Milestones / Vendor
  final String initial;
  final Color accent;
  final DateTime start;
  final DateTime end;
  final String owner;
  final String clientContact;
  final int ratePerHour; // incl. GST
  final String scopeClause;
  final String scopeSummary;
  final String revisionClause;
  final List<TodoItem> todos;
  final List<Reminder> reminders;
  final List<TimelineEvent> events;

  String get name => '$client · $title';
}

class Hold {
  Hold({
    required this.id,
    required this.contractId,
    required this.request,
    required this.found,
    required this.clause,
    required this.reason,
    required this.hours,
    required this.amount,
    required this.verdict,
    required this.createdAt,
    required this.confidence,
    this.goesTo = 'Project lead, then client',
    this.status = HoldStatus.awaiting,
    this.evidence = const [],
    this.decidedAt,
    this.decidedBy,
    this.decisionNote,
    List<String>? questions,
  }) : questions = questions ?? [];

  final String id;
  final String contractId;
  final String request; // short title
  final String found; // "You asked for…"
  final String clause; // quoted clause
  final String reason; // client-facing "Why it's extra"
  final double hours;
  final int amount;
  final Verdict verdict;
  final DateTime createdAt;
  final int confidence;
  final String goesTo;
  final List<String> evidence;
  HoldStatus status;
  DateTime? decidedAt;
  String? decidedBy;
  String? decisionNote;
  final List<String> questions;
  final List<Comment> comments = [];
  final List<HistoryEntry> history = [];
}

class Invoice {
  Invoice({
    required this.id,
    required this.contractId,
    required this.label,
    required this.amount,
    required this.due,
    required this.status,
    this.remindersSent = 0,
    this.paidAt,
  });
  final String id;
  final String contractId;
  final String label;
  final int amount;
  final DateTime due;
  InvoiceStatus status;
  int remindersSent;
  DateTime? paidAt;
}

class Complaint {
  Complaint({
    required this.id,
    required this.contractId,
    required this.title,
    required this.clause,
    required this.assignee,
    required this.raisedAt,
    required this.slaHours,
    this.resolved = false,
  });
  final String id;
  final String contractId;
  final String title;
  final String clause;
  final String assignee;
  final DateTime raisedAt;
  final int slaHours;
  bool resolved;

  DateTime get deadline => raisedAt.add(Duration(hours: slaHours));
}

class JudgeResult {
  const JudgeResult({
    required this.verdict,
    required this.clause,
    required this.reason,
    required this.hours,
    required this.amount,
    required this.confidence,
    required this.goesTo,
  });
  final Verdict verdict;
  final String clause;
  final String reason;
  final double hours;
  final int amount;
  final int confidence;
  final String goesTo;
}

class AskAnswer {
  const AskAnswer(this.text, {this.source, this.verdict});
  final String text;
  final String? source;
  final Verdict? verdict;
}

/// Who wrote a message in a contract group chat.
/// [me] is you, [team] is someone on your side, [client] is the customer,
/// [system] is an automatic note (hold sent, approved, complaint logged…),
/// [ai] is the Group Manager, the workspace's shared AI.
enum Sender { me, team, client, system, ai }

/// Delivery state of one of your messages.
enum DeliveryState { sending, sent, delivered, read, failed }

/// One message in a workspace's group chat.
class ChatMessage {
  ChatMessage({
    String? id,
    required this.workspaceId,
    required this.sender,
    required this.name,
    required this.text,
    required this.at,
    this.check,
    this.checkedContractId,
    this.holdId,
    this.attachment,
    this.evidence,
    this.replyToId,
    this.threadId,
    this.status = DeliveryState.read,
    this.answer,
    Map<String, DateTime>? readBy,
    Map<String, DateTime>? deliveredTo,
  })  : id = id ?? 'msg-${_seq++}',
        readBy = readBy ?? {},
        deliveredTo = deliveredTo ?? {};

  static int _seq = 1;

  final String id;
  final String workspaceId;
  final Sender sender;
  final String name;
  String text;
  final DateTime at;

  /// Scope Judge result when the message asks for work.
  JudgeResult? check;

  /// The contract [check] was judged against.
  String? checkedContractId;

  /// Set once the request in this message has been held.
  String? holdId;

  /// A photo or file shared with the message.
  final Attachment? attachment;

  /// Where an AI answer comes from, e.g. "SOW §4.3".
  final String? evidence;

  /// The message this one quotes (inline reply).
  final String? replyToId;

  /// Set on replies inside a thread: the id of the thread's first message.
  final String? threadId;

  DeliveryState status;

  /// Who has read / received it, and when (your messages only).
  final Map<String, DateTime> readBy;
  final Map<String, DateTime> deliveredTo;

  /// Earlier versions, oldest first. Kept so edits stay auditable.
  final List<String> edits = [];
  DateTime? editedAt;

  bool deleted = false;
  String? deletedBy;

  /// The structured AI answer behind an AI message (evidence, feedback).
  final AiAnswer? answer;

  bool get isHuman =>
      sender == Sender.me || sender == Sender.team || sender == Sender.client;
}

enum AttachmentKind { photo, document }

/// A photo or file shared in a workspace.
/// Who can open a file in a workspace.
enum DocAccess { everyone, myOrg, named }

class Attachment {
  Attachment({
    String? id,
    required this.workspaceId,
    this.contractId,
    required this.name,
    required this.kind,
    required this.sizeBytes,
    required this.by,
    required this.at,
    this.bytes,
    this.signedOriginal = false,
    this.ownerOrg,
    this.access = DocAccess.everyone,
    List<String>? allowed,
  })  : id = id ?? 'doc-${_seq++}',
        allowed = allowed ?? [];

  static int _seq = 1;

  final String id;
  final String workspaceId;

  /// The contract this file belongs to, if any.
  final String? contractId;
  final String name;
  final AttachmentKind kind;
  final int sizeBytes;
  final String by;
  final DateTime at;

  /// File contents when picked on this device (sample files have none).
  final Uint8List? bytes;

  /// True for the original signed contract, never for AI output.
  final bool signedOriginal;

  /// The organization that shared it (null = yours).
  final String? ownerOrg;

  /// Signed originals are always visible to every party.
  DocAccess access;

  /// People who may open it when [access] is [DocAccess.named].
  final List<String> allowed;

  bool get isPdf => name.toLowerCase().endsWith('.pdf');
}

enum AmendmentStatus { signed, awaitingSignature }

/// A change to the original contract: an amendment or a change order.
class Amendment {
  const Amendment({
    required this.id,
    required this.contractId,
    required this.title,
    required this.change,
    required this.at,
    required this.status,
    this.amount = 0,
    this.changes = const [],
  });
  final String id;
  final String contractId;
  final String title;
  final String change;
  final DateTime at;
  final AmendmentStatus status;
  final int amount;

  /// The clauses this amendment rewrites or adds.
  final List<ClauseChange> changes;
}

/// One clause of a contract as recorded in the app, e.g. "§4.2".
class Clause {
  const Clause(this.ref, this.heading, this.text);
  final String ref;
  final String heading;
  final String text;
}

/// How an amendment changes a clause. [text] null removes it.
class ClauseChange {
  const ClauseChange(this.ref, this.text, {this.heading});
  final String ref;
  final String? text;
  final String? heading;
}

/// A duty extracted from a contract: who must do what, and by when.
class Obligation {
  const Obligation({
    required this.party,
    required this.text,
    this.due,
    this.dueText,
    this.clauseRef,
  });
  final String party;
  final String text;
  final DateTime? due;
  final String? dueText;
  final String? clauseRef;
}

/// The text of a contract as the app knows it.
/// [extracted] = read automatically from an uploaded PDF, so it is an
/// interpretation that must be checked against the signed document.
class ContractText {
  ContractText({
    required this.docLabel,
    required this.clauses,
    this.obligations = const [],
    this.extracted = false,
  });
  final String docLabel; // "SOW"
  final List<Clause> clauses;
  final List<Obligation> obligations;
  final bool extracted;
}

/// A proactive Group Manager suggestion with its evidence and next step.
class AiSuggestion {
  const AiSuggestion({
    required this.icon,
    required this.title,
    required this.evidence,
    this.actionLabel,
    this.action,
    this.ref,
  });
  final IconData icon;
  final String title;
  final String evidence;
  final String? actionLabel;
  final VoidCallback? action;
  final EvidenceRef? ref;
}

// ─── AI answers ───────────────────────────────────────────────────────────

/// Which assistant answered. They never share context.
enum AssistantKind { groupManager, personal }

enum EvidenceKind {
  clause,
  message,
  meeting,
  invoice,
  approval,
  task,
  document,
  amendment,
}

/// A pointer from an AI answer to the record it relied on.
class EvidenceRef {
  const EvidenceRef(
    this.kind,
    this.label, {
    required this.workspaceId,
    this.targetId,
    this.quote,
  });
  final EvidenceKind kind;
  final String label;
  final String workspaceId;

  /// Id of the message, clause ref, meeting, invoice… it points to.
  final String? targetId;

  /// The original words, shown untouched.
  final String? quote;
}

class AiFeedback {
  const AiFeedback(
      {required this.helpful, this.reason, this.note, required this.at});
  final bool helpful;
  final String? reason;
  final String? note;
  final DateTime at;
}

class AiAnswer {
  AiAnswer({
    String? id,
    required this.assistant,
    required this.question,
    required this.text,
    this.refs = const [],
    this.found = true,
    DateTime? at,
  })  : id = id ?? 'ans-${_seq++}',
        at = at ?? DateTime.now();

  static int _seq = 1;

  final String id;
  final AssistantKind assistant;
  final String question;
  final String text;
  final List<EvidenceRef> refs;

  /// False when the assistant could not find an answer in its context.
  final bool found;
  final DateTime at;

  /// Your rating. Private to you even on shared answers.
  AiFeedback? feedback;
}

// ─── Approvals, notifications ─────────────────────────────────────────────

enum ApprovalStatus { pending, approved, rejected }

/// Something another party asks you (or your organization) to approve.
class ApprovalRequest {
  ApprovalRequest({
    required this.id,
    required this.workspaceId,
    required this.title,
    required this.detail,
    required this.requestedBy,
    required this.requestedByOrg,
    required this.approverOrg,
    required this.at,
    this.contractId,
    this.amount = 0,
    this.sensitive = true,
    this.clauseRef,
    this.dueBy,
    List<Attachment>? evidence,
  }) : evidence = evidence ?? [];
  final String id;
  final String workspaceId;
  final String? contractId;
  final String title;
  final String detail;
  final String requestedBy;
  final String requestedByOrg;

  /// The organization whose members may decide.
  final String approverOrg;
  final DateTime at;
  final int amount;

  /// Money, dates or legal terms: needs an explicit confirmation.
  final bool sensitive;
  final String? clauseRef;
  final DateTime? dueBy;
  final List<Attachment> evidence;
  ApprovalStatus status = ApprovalStatus.pending;
  String? decidedBy;
  DateTime? decidedAt;
  String? decisionNote;
  final List<Comment> comments = [];
  final List<HistoryEntry> history = [];
}

class AppNotification {
  AppNotification({
    required this.icon,
    required this.title,
    required this.body,
    required this.at,
    this.workspaceId,
    this.tab = 0,
    this.read = false,
  }) : id = 'n-${_seq++}';
  static int _seq = 1;
  final String id;
  final IconData icon;
  final String title;
  final String body;
  final DateTime at;
  final String? workspaceId;
  final int tab;
  bool read;
}

// ─── Organizations, workspaces, people ────────────────────────────────────

enum OrgRole { owner, admin, member, guest }

extension OrgRoleLabel on OrgRole {
  String get label => switch (this) {
        OrgRole.owner => 'Owner',
        OrgRole.admin => 'Admin',
        OrgRole.member => 'Member',
        OrgRole.guest => 'Guest',
      };
}

/// Someone in a workspace, from one of its organizations.
class Participant {
  Participant({
    required this.name,
    required this.email,
    required this.org,
    required this.title,
    this.role = OrgRole.member,
    this.isMe = false,
    this.invited = false,
  });
  final String name;
  final String email;
  final String org;
  final String title;
  final OrgRole role;
  final bool isMe;

  /// Invited but has not joined yet.
  bool invited;

  String get display => isMe ? 'You' : name;
}

/// The collaboration space shared by the parties of one or more contracts.
class Workspace {
  Workspace({
    required this.id,
    required this.name,
    required this.purpose,
    required this.organizations,
    required this.participants,
    required this.contractIds,
    required this.createdAt,
    required this.inviteCode,
    required this.initial,
    this.accent,
  });
  final String id;
  final String name;
  final String purpose;
  final List<String> organizations;
  final List<Participant> participants;
  final List<String> contractIds;
  final DateTime createdAt;
  final String inviteCode;
  final String initial;
  final Color? accent;
}

/// A call or meeting in a workspace.
class Meeting {
  Meeting({
    required this.id,
    required this.workspaceId,
    required this.title,
    required this.at,
    required this.length,
    required this.attendees,
    this.video = true,
    this.aiPresent = true,
    this.summary,
    this.decisions = const [],
    this.actionItems = const [],
    this.transcript = const [],
    this.scopeFlags = const [],
  });
  final String id;
  final String workspaceId;
  final String title;
  final DateTime at;
  final Duration length;
  final List<String> attendees;
  final bool video;

  /// The Group Manager joins to take notes; everyone is told when it does.
  final bool aiPresent;

  /// AI-written summary. Null when there was no transcript.
  final String? summary;
  final List<String> decisions;
  final List<String> actionItems;

  /// What was said, as transcribed. This is the record; [summary] is AI.
  final List<TranscriptLine> transcript;

  /// Requests the AI heard that may be outside the contract.
  final List<String> scopeFlags;

  bool get upcoming => at.isAfter(DateTime.now());
}

/// One transcribed utterance in a call.
class TranscriptLine {
  const TranscriptLine(this.speaker, this.text, this.at, {this.isAi = false});
  final String speaker;
  final String text;
  final DateTime at;
  final bool isAi;
}

/// A call happening right now in a workspace.
class ActiveCall {
  ActiveCall({
    required this.id,
    required this.workspaceId,
    required this.video,
    required this.startedBy,
    required this.startedAt,
    required this.aiInvited,
  });
  final String id;
  final String workspaceId;
  final bool video;
  final String startedBy;
  final DateTime startedAt;

  /// The Group Manager joins to transcribe. Everyone is told before joining.
  final bool aiInvited;
}

/// The signed-in person.
class UserProfile {
  UserProfile({
    required this.name,
    required this.email,
    this.title = '',
    this.phone = '',
  });
  String name;
  String email;
  String title;
  String phone;

  String get initials {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return '?';
    return parts.length == 1
        ? parts.first[0].toUpperCase()
        : '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }
}

enum InviteStatus { pending, accepted, declined, revoked }

/// An invitation to join an organization.
/// [incoming] = someone invited you; otherwise you invited [email].
class OrgInvite {
  OrgInvite({
    required this.id,
    required this.orgName,
    required this.email,
    required this.role,
    required this.from,
    required this.at,
    required this.incoming,
    this.status = InviteStatus.pending,
  });
  final String id;
  final String orgName;
  final String email;
  final OrgRole role;
  final String from;
  final DateTime at;
  final bool incoming;
  InviteStatus status;
}

/// A line in the Personal Assistant's private conversation.
class AssistantTurn {
  const AssistantTurn({
    required this.fromMe,
    required this.text,
    required this.at,
    this.sources = const [],
    this.answer,
  });
  final bool fromMe;
  final String text;
  final DateTime at;
  final AiAnswer? answer;

  /// Workspaces the answer drew on.
  final List<String> sources;
}

/// Something on the Home dashboard that links into a workspace.
class HomeItem {
  const HomeItem({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.workspaceId,
    this.tab = 0,
    this.at,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final String? workspaceId;
  final int tab;
  final DateTime? at;
}

/// Tab positions inside a workspace, for deep links from Home.
abstract final class WorkspaceTabs {
  static const overview = 0;
  static const chat = 1;
  static const contracts = 2;
  static const files = 3;
  static const meetings = 4;
  static const tasks = 5;
  static const approvals = 6;
  static const invoices = 7;
  static const activity = 8;
  static const ai = 9;
  static const count = 10;
}
