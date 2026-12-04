import '../models/models.dart';
import '../utils/format.dart';
import 'contract_text.dart';

/// Everything one assistant is allowed to read for one question.
///
/// The Group Manager gets one workspace. The Personal Assistant gets the
/// workspaces you belong to plus things that are yours. Neither gets the
/// other's conversation. AppState builds these; the engine never reaches
/// outside them.
class AiContext {
  AiContext({
    required this.kind,
    required this.workspaces,
    required this.contracts,
    required this.texts,
    required this.messages,
    required this.meetings,
    required this.invoices,
    required this.holds,
    required this.tasks,
    required this.amendments,
    required this.approvals,
    required this.events,
    required this.myNames,
    required this.myOrg,
    this.unread = const {},
    this.suggestions = const [],
  });
  final AssistantKind kind;
  final List<Workspace> workspaces;
  final List<Contract> contracts;
  final Map<String, List<Clause>> texts; // in-force clauses per contract
  final List<ChatMessage> messages; // group messages only
  final List<Meeting> meetings;
  final List<Invoice> invoices;
  final List<Hold> holds;
  final List<(String, TodoItem)> tasks; // (workspaceId, task)
  final List<Amendment> amendments;
  final List<ApprovalRequest> approvals;
  final List<(String, TimelineEvent)> events;
  final Set<String> myNames;
  final String myOrg;
  final Map<String, int> unread;
  final List<(String, AiSuggestion)> suggestions;

  String wsOf(String contractId) => workspaces
      .firstWhere((w) => w.contractIds.contains(contractId),
          orElse: () => workspaces.first)
      .id;

  String wsName(String wid) => workspaces.firstWhere((w) => w.id == wid).name;

  Contract contract(String id) => contracts.firstWhere((c) => c.id == id);

  bool get many => contracts.length > 1;
  String get where => kind == AssistantKind.groupManager
      ? 'this workspace'
      : 'your ${workspaces.length} workspaces';
}

/// Rule-based stand-in for the AI service. It only answers from records in
/// its [AiContext] and always says where the answer came from.
class AiEngine {
  const AiEngine();

  AiAnswer answer(AiContext ctx, String question) {
    final q = question.trim();
    final t = ' ${q.toLowerCase()}';
    bool has(List<String> w) => w.any(t.contains);
    AiAnswer done(String text, List<EvidenceRef> refs, {bool found = true}) =>
        AiAnswer(
            assistant: ctx.kind,
            question: q,
            text: text,
            refs: refs,
            found: found);

    if (has([
      'summar',
      'meeting',
      'minutes',
      'discussed on the call',
      'last call'
    ])) {
      return _meeting(ctx, t, done);
    }
    if (has([
      'invoice',
      'paid',
      'overdue',
      ' owe',
      'bill',
      'money',
      'outstanding',
      'cash',
      'payment'
    ])) {
      if (!has(['clause', 'terms', 'within how', 'how many days'])) {
        return _invoices(ctx, done);
      }
    }
    if (has([
      'approv',
      'waiting',
      'pending',
      'hold',
      ' sign',
      'signature',
      'unsigned'
    ])) {
      return _approvals(ctx, done);
    }
    if (has(['unread', 'missed', 'catch up'])) return _unread(ctx, done);
    if (has([
      'suggest',
      'should i',
      'should we',
      'what now',
      'attention',
      'risk'
    ])) {
      return _suggest(ctx, done);
    }
    if (has(['responsib', 'who must', 'who has to', 'obligation'])) {
      return _contract(ctx, t, done) ?? _tasks(ctx, t, done);
    }
    if (has([
      'task',
      'todo',
      'to do',
      'due',
      'deadline',
      'this week',
      'today',
      'tomorrow',
      'assigned',
      'next'
    ])) {
      return _tasks(ctx, t, done);
    }
    if (has([
      'when did',
      'who said',
      'decid',
      'agreed',
      'history',
      'previous',
      'earlier',
      'what happened',
      'asked for',
      'did we',
      'did they',
      'last week'
    ])) {
      return _history(ctx, t, done) ?? _notFound(ctx, done);
    }
    return _contract(ctx, t, done) ??
        _history(ctx, t, done) ??
        _notFound(ctx, done);
  }

  AiAnswer _notFound(AiContext ctx,
          AiAnswer Function(String, List<EvidenceRef>, {bool found}) done) =>
      done(
        ctx.kind == AssistantKind.groupManager
            ? 'I can\'t find this in the contracts or history of this workspace. Ask the other party and hold any work until they answer.'
            : 'I can\'t find this in ${ctx.where}. I can answer about contracts, approvals, money, deadlines, meetings and past decisions.',
        const [],
        found: false,
      );

  // ── Contract clauses ──
  AiAnswer? _contract(AiContext ctx, String t,
      AiAnswer Function(String, List<EvidenceRef>, {bool found}) done) {
    final refs = <EvidenceRef>[];
    final parts = <String>[];
    bool has(List<String> w) => w.any(t.contains);

    for (final c in ctx.contracts) {
      final clauses = ctx.texts[c.id] ?? const <Clause>[];
      if (clauses.isEmpty) continue;
      Clause? pick;
      String refOf(String full) =>
          RegExp(r'§[\w.]+').firstMatch(full)?.group(0) ?? '';
      if (has(['scope', 'cover', 'include', 'in scope'])) {
        final r = refOf(c.scopeClause);
        pick = clauses.where((x) => x.ref == r).firstOrNull;
      } else if (has(['revision', 'round'])) {
        final r = refOf(c.revisionClause);
        pick = clauses.where((x) => x.ref == r).firstOrNull;
      }
      if (pick == null) {
        final hits = searchClauses(clauses, t);
        if (hits.isNotEmpty && hits.first.$2 >= 2) pick = hits.first.$1;
      }
      if (pick == null) continue;
      final label = '${_doc(c)} ${pick.ref}';
      parts.add(
          '${ctx.many ? '${c.title}: ' : ''}$label${pick.heading.isEmpty ? '' : ' (${pick.heading})'} says “${pick.text}”');
      refs.add(EvidenceRef(
          EvidenceKind.clause, '$label${ctx.many ? ' · ${c.title}' : ''}',
          workspaceId: ctx.wsOf(c.id),
          targetId: '${c.id}|${pick.ref}',
          quote: pick.text));
    }
    if (parts.isEmpty) return null;
    final tail = has(['scope', 'cover', 'include'])
        ? ' Anything beyond that is extra and should be held before work starts.'
        : '';
    return done('${parts.join('\n')}.$tail', refs);
  }

  String _doc(Contract c) {
    final i = c.scopeClause.indexOf('§');
    return i <= 0 ? 'Contract' : c.scopeClause.substring(0, i).trim();
  }

  // ── Money ──
  AiAnswer _invoices(AiContext ctx,
      AiAnswer Function(String, List<EvidenceRef>, {bool found}) done) {
    final list = ctx.invoices;
    if (list.isEmpty) {
      return done('No invoices in ${ctx.where} yet.', const []);
    }
    int sum(Iterable<Invoice> l) => l.fold<int>(0, (a, i) => a + i.amount);
    final paid = list.where((i) => i.status == InvoiceStatus.paid).toList();
    final overdue = list
        .where((i) => i.status == InvoiceStatus.overdue)
        .toList()
      ..sort((a, b) => a.due.compareTo(b.due));
    final due = list.where((i) => i.status == InvoiceStatus.due).toList()
      ..sort((a, b) => a.due.compareTo(b.due));
    final lateDays = [
      for (final i in paid)
        if (i.paidAt != null) i.paidAt!.difference(i.due).inDays
    ];
    final b =
        StringBuffer('Received ${inr(sum(paid))} of ${inr(sum(list))} billed.');
    if (overdue.isEmpty) {
      b.write(' Nothing is overdue.');
    } else {
      b.write(
          ' ${inr(sum(overdue))} is overdue: ${overdue.map((i) => '${i.id} (${daysAgo(i.due)} late, ${i.remindersSent} of 3 reminders sent)').join(', ')}.');
    }
    if (due.isNotEmpty) {
      b.write(
          ' Next due: ${due.first.id} for ${inr(due.first.amount)} on ${fmtDate(due.first.due)}.');
    }
    if (lateDays.isNotEmpty) {
      final avg = lateDays.reduce((a, b) => a + b) / lateDays.length;
      b.write(avg > 0
          ? ' Paid invoices arrived ${avg.round()} days after the due date on average.'
          : ' Paid invoices arrived on time on average.');
    }
    if (ctx.many) {
      final per = <String>[];
      for (final c in ctx.contracts) {
        final l = list.where((i) => i.contractId == c.id);
        if (l.isEmpty) continue;
        per.add(
            '${c.title} ${inr(sum(l.where((i) => i.status == InvoiceStatus.paid)))} of ${inr(sum(l))}');
      }
      if (per.length > 1) b.write(' By contract: ${per.join('; ')}.');
    }
    return done(b.toString(), [
      for (final i in [...overdue, ...due.take(1)])
        EvidenceRef(EvidenceKind.invoice, '${i.id} · ${inr(i.amount)}',
            workspaceId: ctx.wsOf(i.contractId), targetId: i.id),
    ]);
  }

  // ── Approvals ──
  AiAnswer _approvals(AiContext ctx,
      AiAnswer Function(String, List<EvidenceRef>, {bool found}) done) {
    final holds = ctx.holds
        .where((h) => h.status == HoldStatus.awaiting)
        .toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    final mine = ctx.approvals
        .where((r) =>
            r.status == ApprovalStatus.pending && r.approverOrg == ctx.myOrg)
        .toList();
    final unsigned = ctx.amendments
        .where((a) => a.status == AmendmentStatus.awaitingSignature)
        .toList();
    if (holds.isEmpty && mine.isEmpty && unsigned.isEmpty) {
      return done('Nothing is waiting for approval in ${ctx.where}.', const []);
    }
    final parts = <String>[];
    if (mine.isNotEmpty) {
      parts.add(
          '${mine.length} waiting for your decision: ${mine.map((r) => '${r.id} ${r.title}').join('; ')}');
    }
    if (holds.isNotEmpty) {
      final total = holds.fold<int>(0, (a, h) => a + h.amount);
      parts.add(
          '${holds.length} waiting for the other side${total > 0 ? ', worth ${inr(total)}' : ''}: ${holds.map((h) => '${h.id} ${h.request.toLowerCase()} (${daysAgo(h.createdAt)})').join('; ')}');
    }
    if (unsigned.isNotEmpty) {
      parts.add('Not signed yet: ${unsigned.map((a) => a.title).join('; ')}');
    }
    return done('${parts.join('. ')}.', [
      for (final r in mine)
        EvidenceRef(EvidenceKind.approval, '${r.id} · ${r.title}',
            workspaceId: r.workspaceId, targetId: r.id),
      for (final h in holds)
        EvidenceRef(EvidenceKind.approval, '${h.id} · ${h.request}',
            workspaceId: ctx.wsOf(h.contractId), targetId: h.id),
      for (final a in unsigned)
        EvidenceRef(EvidenceKind.amendment, a.title,
            workspaceId: ctx.wsOf(a.contractId),
            targetId: '${a.contractId}|${a.id}'),
    ]);
  }

  // ── Tasks & deadlines ──
  AiAnswer _tasks(AiContext ctx, String t,
      AiAnswer Function(String, List<EvidenceRef>, {bool found}) done) {
    final now = DateTime.now();
    var list = ctx.tasks.where((x) => !x.$2.done).toList()
      ..sort((a, b) => a.$2.due.compareTo(b.$2.due));
    final onlyMine = RegExp(r'\b(my|i|me)\b').hasMatch(t) && !t.contains('who');
    if (onlyMine) {
      list = list.where((x) => ctx.myNames.contains(x.$2.assignee)).toList();
    }
    if (t.contains('week')) {
      list = list
          .where((x) => x.$2.due.isBefore(now.add(const Duration(days: 7))))
          .toList();
    } else if (t.contains('today')) {
      list = list
          .where((x) =>
              x.$2.due.isBefore(DateTime(now.year, now.month, now.day + 1)))
          .toList();
    }
    // "Who is responsible for X" → the task that mentions X.
    final words = keywords(t)
      ..removeAll({'responsible', 'task', 'due', 'next'});
    if (t.contains('who') && words.isNotEmpty) {
      final hit = list
          .where((x) => keywords(x.$2.title).intersection(words).isNotEmpty);
      if (hit.isNotEmpty) list = hit.toList();
    }
    final dueInvoices = ctx.kind == AssistantKind.personal && t.contains('due')
        ? (ctx.invoices
            .where((i) =>
                i.status != InvoiceStatus.paid &&
                i.due.isBefore(now.add(const Duration(days: 14))))
            .toList()
          ..sort((a, b) => a.due.compareTo(b.due)))
        : <Invoice>[];
    if (list.isEmpty && dueInvoices.isEmpty) {
      return done(
          onlyMine
              ? 'Nothing is assigned to you right now in ${ctx.where}.'
              : 'No open tasks${t.contains('week') ? ' due this week' : ''} in ${ctx.where}.',
          const []);
    }
    final shown = list.take(5).toList();
    final lines = [
      for (final (wid, x) in shown)
        '${x.title}: ${x.assignee ?? 'owner'}, ${x.due.isBefore(now) ? 'overdue since' : 'due'} ${fmtDay(x.due, withTime: false).toLowerCase()}'
            '${x.status == TaskStatus.blocked ? ' (blocked)' : ''}'
            '${ctx.kind == AssistantKind.personal ? ' · ${ctx.wsName(wid)}' : ''}',
      for (final i in dueInvoices.take(2))
        '${i.label} invoice ${i.id} for ${inr(i.amount)} due ${fmtDate(i.due)}',
    ];
    return done(lines.join('\n'), [
      for (final (wid, x) in shown)
        EvidenceRef(EvidenceKind.task, 'Task · ${x.title}',
            workspaceId: wid, targetId: x.id),
      for (final i in dueInvoices.take(2))
        EvidenceRef(EvidenceKind.invoice, '${i.id} · ${inr(i.amount)}',
            workspaceId: ctx.wsOf(i.contractId), targetId: i.id),
    ]);
  }

  // ── Meetings ──
  AiAnswer _meeting(AiContext ctx, String t,
      AiAnswer Function(String, List<EvidenceRef>, {bool found}) done) {
    final now = DateTime.now();
    final past = ctx.meetings.where((m) => m.at.isBefore(now)).toList()
      ..sort((a, b) => b.at.compareTo(a.at));
    final upcoming = ctx.meetings.where((m) => !m.at.isBefore(now)).toList()
      ..sort((a, b) => a.at.compareTo(b.at));
    final words = keywords(t)
      ..removeAll({
        'meeting',
        'summary',
        'summarise',
        'summarize',
        'last',
        'call',
        'upcoming',
        'coming'
      });
    Meeting? pick;
    if (words.isNotEmpty) {
      pick = past
          .where((m) => keywords(m.title).intersection(words).isNotEmpty)
          .firstOrNull;
    }
    if (t.contains('upcoming') || t.contains('coming') || t.contains('next')) {
      if (upcoming.isEmpty)
        return done('No meetings are scheduled in ${ctx.where}.', const []);
      return done(
          upcoming
              .take(3)
              .map((m) =>
                  '${m.title}, ${fmtDay(m.at)}${ctx.kind == AssistantKind.personal ? ' · ${ctx.wsName(m.workspaceId)}' : ''}${m.aiPresent ? ' (AI notes on)' : ''}')
              .join('\n'),
          [
            for (final m in upcoming.take(3))
              EvidenceRef(EvidenceKind.meeting, 'Meeting · ${m.title}',
                  workspaceId: m.workspaceId, targetId: m.id),
          ]);
    }
    pick ??= past.where((m) => m.summary != null).firstOrNull;
    if (pick == null) {
      return done(
          'No meeting in ${ctx.where} has a transcript to summarise yet.',
          const [],
          found: false);
    }
    final b =
        StringBuffer('${pick.title} (${fmtDay(pick.at)}): ${pick.summary}');
    if (pick.decisions.isNotEmpty)
      b.write('\nDecisions: ${pick.decisions.join('; ')}.');
    if (pick.actionItems.isNotEmpty)
      b.write('\nAction items: ${pick.actionItems.join('; ')}.');
    return done(b.toString(), [
      EvidenceRef(
          EvidenceKind.meeting, 'Meeting · ${pick.title} · ${fmtDate(pick.at)}',
          workspaceId: pick.workspaceId, targetId: pick.id),
    ]);
  }

  // ── History ──
  AiAnswer? _history(AiContext ctx, String t,
      AiAnswer Function(String, List<EvidenceRef>, {bool found}) done) {
    final words = keywords(t)
      ..removeAll({
        'when',
        'decided',
        'decide',
        'agreed',
        'history',
        'asked',
        'happened',
        'previous',
        'earlier',
        'week',
        'last',
        'did',
        'said'
      });
    if (words.isEmpty) return null;
    final hits = <(int, DateTime, String, EvidenceRef)>[];
    for (final m in ctx.messages) {
      if (m.deleted || m.sender == Sender.ai) continue;
      final score = keywords(m.text).intersection(words).length;
      if (score == 0) continue;
      hits.add((
        score,
        m.at,
        '${fmtDay(m.at)}, ${m.name}: “${m.text}”',
        EvidenceRef(EvidenceKind.message, '${m.name} · ${fmtDay(m.at)}',
            workspaceId: m.workspaceId, targetId: m.id, quote: m.text),
      ));
    }
    for (final m in ctx.meetings) {
      for (final d in m.decisions) {
        final score = keywords(d).intersection(words).length;
        if (score == 0) continue;
        hits.add((
          score + 1,
          m.at,
          '${fmtDay(m.at)}, decided in “${m.title}”: $d',
          EvidenceRef(EvidenceKind.meeting, 'Meeting · ${m.title}',
              workspaceId: m.workspaceId, targetId: m.id, quote: d),
        ));
      }
    }
    for (final (wid, e) in ctx.events) {
      final score =
          keywords('${e.title} ${e.detail}').intersection(words).length;
      if (score == 0 || e.kind != EventKind.decided) continue;
      hits.add((
        score + 1,
        e.at,
        '${fmtDay(e.at)}: ${e.title}',
        EvidenceRef(EvidenceKind.message, 'Decision · ${fmtDate(e.at)}',
            workspaceId: wid, quote: '${e.title}. ${e.detail}'),
      ));
    }
    if (hits.isEmpty) return null;
    hits.sort(
        (a, b) => b.$1 != a.$1 ? b.$1.compareTo(a.$1) : b.$2.compareTo(a.$2));
    final top = hits.take(3).toList()..sort((a, b) => a.$2.compareTo(b.$2));
    return done(top.map((h) => h.$3).join('\n'), [for (final h in top) h.$4]);
  }

  AiAnswer _unread(AiContext ctx,
      AiAnswer Function(String, List<EvidenceRef>, {bool found}) done) {
    final list =
        ctx.workspaces.where((w) => (ctx.unread[w.id] ?? 0) > 0).toList();
    if (list.isEmpty) return done('You are all caught up.', const []);
    return done(
        list.map((w) => '${w.name}: ${ctx.unread[w.id]} unread').join('\n'), [
      for (final w in list)
        EvidenceRef(EvidenceKind.message, w.name, workspaceId: w.id),
    ]);
  }

  AiAnswer _suggest(AiContext ctx,
      AiAnswer Function(String, List<EvidenceRef>, {bool found}) done) {
    if (ctx.suggestions.isEmpty) {
      return done(
          'Nothing needs attention right now in ${ctx.where}.', const []);
    }
    final top = ctx.suggestions.take(4).toList();
    return done(top.map((s) => s.$2.title).join('\n'), [
      for (final (wid, s) in top)
        s.ref ??
            EvidenceRef(EvidenceKind.message, s.evidence, workspaceId: wid),
    ]);
  }
}

/// Turns a call transcript into a summary, decisions, action items and
/// scope flags. Interpretation only; the transcript is the record.
({
  String summary,
  List<String> decisions,
  List<String> actions,
  List<String> flags
}) summarizeTranscript(List<TranscriptLine> lines,
    {List<Clause> clauses = const []}) {
  final human = lines.where((l) => !l.isAi).toList();
  if (human.isEmpty) {
    return (
      summary: 'Nothing was said while notes were on.',
      decisions: const [],
      actions: const [],
      flags: const []
    );
  }
  final decisions = <String>[];
  final actions = <String>[];
  final flags = <String>[];
  for (final l in human) {
    final t = l.text.toLowerCase();
    if (RegExp(
            r"\b(agreed|let's go with|we'll go with|decided|confirmed|works for us|approved)\b")
        .hasMatch(t)) {
      decisions.add(_trim(l.text));
    }
    if (RegExp(
            r"\b(i will|i'll|we will|we'll|can you|please|by (monday|tuesday|wednesday|thursday|friday|tomorrow|eod|next week))\b")
        .hasMatch(t)) {
      actions.add('${l.speaker.split(' ').first}: ${_trim(l.text)}');
    }
    if (RegExp(r'\b(also|add|another|extra|new)\b').hasMatch(t) &&
        RegExp(r'\b(page|screen|section|feature|blog|report|video)\b')
            .hasMatch(t)) {
      flags.add('${l.speaker}: “${_trim(l.text)}”');
    }
  }
  final speakers = {for (final l in human) l.speaker}.toList();
  final topics = <String>{};
  for (final l in human) {
    for (final c in clauses) {
      if (keywords(l.text).intersection(keywords(c.heading)).isNotEmpty) {
        topics.add(c.heading.toLowerCase());
      }
    }
  }
  final summary =
      StringBuffer('${speakers.join(', ')} spoke for ${human.length} turns');
  if (topics.isNotEmpty) summary.write(' about ${topics.take(3).join(', ')}');
  summary.write('.');
  if (decisions.isNotEmpty)
    summary.write(
        ' ${decisions.length} decision${decisions.length == 1 ? '' : 's'} recorded.');
  if (flags.isNotEmpty)
    summary.write(
        ' ${flags.length} request${flags.length == 1 ? '' : 's'} may be outside the contract.');
  return (
    summary: summary.toString(),
    decisions: decisions,
    actions: actions,
    flags: flags
  );
}

String _trim(String s) {
  final t = s.trim();
  return t.endsWith('.') ? t.substring(0, t.length - 1) : t;
}
