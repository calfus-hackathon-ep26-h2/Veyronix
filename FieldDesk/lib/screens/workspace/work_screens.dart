import 'package:flutter/material.dart';

import '../../data/app_state.dart';
import '../../models/models.dart';
import '../../theme/colors.dart';
import '../../theme/theme.dart';
import '../../utils/format.dart';
import '../../widgets/common.dart';
import '../client_approval_screen.dart';
import '../new_hold_screen.dart';
import 'contract_screens.dart';
import 'workspace_widgets.dart';

const _pad = EdgeInsets.fromLTRB(16, 4, 16, 110);

class _Section extends StatelessWidget {
  const _Section(this.title, {this.trailing});
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 22, 4, 10),
        child: Row(
          children: [
            Expanded(child: Eyebrow(title, color: Hms.slate)),
            if (trailing != null) trailing!,
          ],
        ),
      );
}

class _Empty extends StatelessWidget {
  const _Empty(this.icon, this.text);
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 28),
        child: Column(
          children: [
            Icon(icon, size: 34, color: Hms.mist),
            const SizedBox(height: 10),
            Text(text,
                textAlign: TextAlign.center,
                style: T.body(14, color: Hms.muted)),
          ],
        ),
      );
}

(Color, Color, IconData) statusStyle(TaskStatus s) => switch (s) {
      TaskStatus.todo => (Hms.doneBg, Hms.ink, Icons.radio_button_unchecked),
      TaskStatus.inProgress => (
          Hms.clarifyBg,
          Hms.clarifyFg,
          Icons.timelapse_rounded
        ),
      TaskStatus.blocked => (
          Hms.additionalBg,
          Hms.additionalFg,
          Icons.block_rounded
        ),
      TaskStatus.done => (Hms.coveredBg, Hms.coveredFg, Icons.check_circle),
    };

// ─── Tasks ────────────────────────────────────────────────────────────────

class TasksTab extends StatefulWidget {
  const TasksTab({super.key, required this.workspaceId});
  final String workspaceId;

  @override
  State<TasksTab> createState() => _TasksTabState();
}

class _TasksTabState extends State<TasksTab> {
  String _filter = 'Open';

  Future<void> _add() async {
    final s = AppScope.read(context);
    final task = await showDialog<_NewTask>(
      context: context,
      builder: (_) => _NewTaskDialog(people: s.peopleFor(widget.workspaceId)),
    );
    if (task != null) {
      s.addTask(widget.workspaceId, task.title, task.who, task.due,
          description: task.description);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final wid = widget.workspaceId;
    final tasks = s.tasksFor(wid);
    final shown = tasks.where((t) => switch (_filter) {
          'Mine' => s.isMine(t) && !t.done,
          'Blocked' => t.status == TaskStatus.blocked,
          'Done' => t.done,
          _ => !t.done,
        });
    final now = DateTime.now();
    final overdue = tasks.where((t) => !t.done && t.due.isBefore(now)).length;

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'task',
        backgroundColor: Hms.orange,
        foregroundColor: Hms.ink,
        onPressed: _add,
        icon: const Icon(Icons.add_task_rounded),
        label: const Text('Add task'),
      ),
      body: ListView(
        padding: _pad,
        children: [
          const SizedBox(height: 12),
          FilterChips(
            padding: EdgeInsets.zero,
            options: const ['Open', 'Mine', 'Blocked', 'Done'],
            selected: _filter,
            onSelected: (v) => setState(() => _filter = v),
          ),
          if (overdue > 0)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Pill('$overdue overdue',
                  bg: Hms.additionalBg,
                  fg: Hms.additionalFg,
                  icon: Icons.warning_amber_rounded),
            ),
          _Section('$_filter · ${shown.length}'),
          if (shown.isEmpty)
            const _Empty(Icons.task_alt_rounded, 'Nothing here.')
          else
            for (final t in shown) TaskCard(workspaceId: wid, task: t),
        ],
      ),
    );
  }
}

class TaskCard extends StatelessWidget {
  const TaskCard({super.key, required this.workspaceId, required this.task});
  final String workspaceId;
  final TodoItem task;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final t = task;
    final late = !t.done && t.due.isBefore(DateTime.now());
    final (bg, fg, icon) = statusStyle(t.status);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: HmsCard(
        padding: const EdgeInsets.fromLTRB(6, 10, 14, 10),
        accent: late,
        onTap: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) =>
              TaskDetailScreen(workspaceId: workspaceId, taskId: t.id),
        )),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Checkbox(
              value: t.done,
              activeColor: Hms.coveredFg,
              onChanged: (_) => s.toggleTodo(t),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 10),
                  Text(t.title,
                      style: T.body(15,
                          weight: FontWeight.w600,
                          color: t.done ? Hms.muted : Hms.ink)),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      const Icon(Icons.person_outline_rounded,
                          size: 15, color: Hms.slate),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(s.responsibleLabel(workspaceId, t),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: T.body(12.5, color: Hms.slate)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      Pill(t.status.label, bg: bg, fg: fg, icon: icon),
                      Pill(
                          '${late ? 'Overdue · ' : 'Due '}${fmtDay(t.due, withTime: false)}',
                          bg: late ? Hms.additionalBg : Hms.doneBg,
                          fg: late ? Hms.additionalFg : Hms.ink,
                          icon: Icons.event_rounded),
                      if (t.clauseRef != null)
                        Pill(t.clauseRef!,
                            bg: Hms.coveredBg,
                            fg: Hms.coveredFg,
                            icon: Icons.gavel_rounded),
                      if (t.comments.isNotEmpty)
                        Pill('${t.comments.length}',
                            bg: Hms.doneBg,
                            fg: Hms.ink,
                            icon: Icons.mode_comment_outlined),
                      if (t.evidence.isNotEmpty)
                        Pill('${t.evidence.length}',
                            bg: Hms.doneBg,
                            fg: Hms.ink,
                            icon: Icons.attach_file_rounded),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NewTask {
  const _NewTask(this.title, this.description, this.who, this.due);
  final String title, description, who;
  final DateTime due;
}

/// Owns its text controllers so they outlive the closing animation.
class _NewTaskDialog extends StatefulWidget {
  const _NewTaskDialog({required this.people});
  final List<String> people;

  @override
  State<_NewTaskDialog> createState() => _NewTaskDialogState();
}

class _NewTaskDialogState extends State<_NewTaskDialog> {
  final _title = TextEditingController();
  final _desc = TextEditingController();
  late String _who = widget.people.first;
  DateTime _due = DateTime.now().add(const Duration(days: 3));

  @override
  void dispose() {
    _title.dispose();
    _desc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('New task', style: T.display(20)),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _title,
                autofocus: true,
                decoration:
                    const InputDecoration(labelText: 'What needs doing?'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _desc,
                minLines: 1,
                maxLines: 3,
                decoration:
                    const InputDecoration(labelText: 'Details (optional)'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _who,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Responsible'),
                items: [
                  for (final p in widget.people)
                    DropdownMenuItem(value: p, child: Text(p)),
                ],
                onChanged: (v) => setState(() => _who = v ?? _who),
              ),
              const SizedBox(height: 12),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event_rounded),
                title: Text('Due ${fmtDate(_due)} ${_due.year}'),
                trailing: const Icon(Icons.edit_calendar_outlined),
                onTap: () async {
                  final d = await showDatePicker(
                    context: context,
                    initialDate: _due,
                    firstDate: DateTime.now().subtract(const Duration(days: 1)),
                    lastDate: DateTime.now().add(const Duration(days: 730)),
                  );
                  if (d != null) {
                    setState(() => _due = DateTime(d.year, d.month, d.day, 18));
                  }
                },
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
              backgroundColor: Hms.orange, foregroundColor: Hms.ink),
          onPressed: () {
            final t = _title.text.trim();
            if (t.isNotEmpty) {
              Navigator.pop(context, _NewTask(t, _desc.text, _who, _due));
            }
          },
          child: const Text('Add task'),
        ),
      ],
    );
  }
}

/// One task: status, who is responsible, due date, evidence, comments and
/// its history.
class TaskDetailScreen extends StatefulWidget {
  const TaskDetailScreen(
      {super.key, required this.workspaceId, required this.taskId});
  final String workspaceId;
  final String taskId;

  @override
  State<TaskDetailScreen> createState() => _TaskDetailScreenState();
}

class _TaskDetailScreenState extends State<TaskDetailScreen> {
  final _comment = TextEditingController();

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _attach(TodoItem t) async {
    final f = await pickAttachment(context, widget.workspaceId);
    if (f == null || !mounted) return;
    AppScope.read(context).commentOnTask(t, '', file: f);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final wid = widget.workspaceId;
    final t = s.taskById(widget.taskId);
    if (t == null) {
      return Scaffold(
          appBar: AppBar(), body: const Center(child: Text('Task not found')));
    }
    final people = s.peopleFor(wid);
    final assignee = t.assignee ?? s.primaryContract(wid).owner;
    final cid = s.primaryContract(wid).id;

    return Scaffold(
      backgroundColor: Hms.paper,
      appBar: AppBar(title: const Text('Task')),
      body: ListView(
        padding: _pad,
        children: [
          const SizedBox(height: 12),
          Text(t.title, style: T.display(24)),
          if (t.description.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(t.description, style: T.body(14.5, color: Hms.slate)),
          ],
          const SizedBox(height: 16),
          SegmentedButton<TaskStatus>(
            showSelectedIcon: false,
            segments: [
              for (final st in TaskStatus.values)
                ButtonSegment(
                    value: st,
                    label: FittedBox(child: Text(st.label)),
                    icon: Icon(statusStyle(st).$3, size: 16)),
            ],
            selected: {t.status},
            onSelectionChanged: (v) => s.setTaskStatus(wid, t, v.first),
          ),
          const SizedBox(height: 14),
          HmsCard(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
            child: Column(
              children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.person_outline_rounded),
                  title: Text('Responsible',
                      style: T.body(12.5, color: Hms.muted)),
                  subtitle: Text(s.responsibleLabel(wid, t),
                      style: T.body(15, weight: FontWeight.w600)),
                  trailing: PopupMenuButton<String>(
                    tooltip: 'Reassign',
                    icon: const Icon(Icons.swap_horiz_rounded),
                    onSelected: (v) => s.assignTask(wid, t, v),
                    itemBuilder: (_) => [
                      for (final p in people)
                        CheckedPopupMenuItem(
                            value: p, checked: p == assignee, child: Text(p)),
                    ],
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.event_rounded),
                  title: Text('Due', style: T.body(12.5, color: Hms.muted)),
                  subtitle: Text(fmtDay(t.due),
                      style: T.body(15,
                          weight: FontWeight.w600,
                          color: !t.done && t.due.isBefore(DateTime.now())
                              ? Hms.additionalFg
                              : Hms.ink)),
                  trailing: const Icon(Icons.edit_calendar_outlined),
                  onTap: () async {
                    final d = await showDatePicker(
                      context: context,
                      initialDate: t.due,
                      firstDate:
                          DateTime.now().subtract(const Duration(days: 365)),
                      lastDate: DateTime.now().add(const Duration(days: 730)),
                    );
                    if (d != null) {
                      s.setTaskDue(
                          wid, t, DateTime(d.year, d.month, d.day, 18));
                    }
                  },
                ),
                if (t.createdBy != null) ...[
                  const Divider(height: 1),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.outbox_outlined),
                    title:
                        Text('Asked by', style: T.body(12.5, color: Hms.muted)),
                    subtitle: Text(t.createdBy!,
                        style: T.body(15, weight: FontWeight.w600)),
                  ),
                ],
                if (t.clauseRef != null &&
                    s.clauseAt(cid, t.clauseRef!) != null) ...[
                  const Divider(height: 1),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.gavel_rounded),
                    title: Text('From the contract',
                        style: T.body(12.5, color: Hms.muted)),
                    subtitle: Text(
                        '${t.clauseRef} · ${s.clauseAt(cid, t.clauseRef!)!.heading}',
                        style: T.body(15, weight: FontWeight.w600)),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => ClauseScreen(
                          contractId: cid, clauseRef: t.clauseRef!),
                    )),
                  ),
                ],
              ],
            ),
          ),
          _Section('Evidence · ${t.evidence.length}',
              trailing: TextButton.icon(
                icon: const Icon(Icons.attach_file_rounded, size: 18),
                label: const Text('Attach'),
                onPressed: () => _attach(t),
              )),
          if (t.evidence.isEmpty)
            Text('Attach photos or files that show the work.',
                style: T.body(13.5, color: Hms.muted))
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [for (final f in t.evidence) AttachmentView(f)],
            ),
          _Section('Comments · ${t.comments.length}'),
          for (final c in t.comments) _CommentTile(c),
          _CommentInput(
            controller: _comment,
            onSend: () {
              s.commentOnTask(t, _comment.text);
              _comment.clear();
            },
          ),
          _Section('History'),
          for (final h in t.history.reversed) _HistoryTile(h),
        ],
      ),
    );
  }
}

class _CommentTile extends StatelessWidget {
  const _CommentTile(this.c);
  final Comment c;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 15,
              backgroundColor: c.author == 'You' ? Hms.ink : Hms.doneBg,
              child: Text(c.author[0],
                  style: T.body(12,
                      weight: FontWeight.w700,
                      color: c.author == 'You' ? Hms.paper : Hms.ink)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${c.author} · ${fmtDay(c.at)}',
                      style: T.body(12, color: Hms.muted)),
                  if (c.text.isNotEmpty) Text(c.text, style: T.body(14)),
                  if (c.attachment != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: AttachmentView(c.attachment!),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
}

class _CommentInput extends StatelessWidget {
  const _CommentInput({required this.controller, required this.onSend});
  final TextEditingController controller;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        minLines: 1,
        maxLines: 4,
        onSubmitted: (_) => onSend(),
        decoration: InputDecoration(
          isDense: true,
          hintText: 'Add a comment',
          suffixIcon: IconButton(
            tooltip: 'Post comment',
            icon: const Icon(Icons.send_rounded, color: Hms.ember),
            onPressed: onSend,
          ),
        ),
      );
}

class _HistoryTile extends StatelessWidget {
  const _HistoryTile(this.h);
  final HistoryEntry h;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Icon(Icons.circle, size: 8, color: Hms.mist),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(h.what, style: T.body(13.5)),
                  Text('${h.who} · ${fmtDay(h.at)}',
                      style: T.body(12, color: Hms.muted)),
                ],
              ),
            ),
          ],
        ),
      );
}

// ─── Approvals ────────────────────────────────────────────────────────────

/// Asks for an explicit confirmation, then records the decision.
Future<void> decideRequest(
    BuildContext context, ApprovalRequest r, bool approve) async {
  final s = AppScope.read(context);
  final note = await confirmSensitive(
    context,
    title: approve ? 'Approve ${r.id}?' : 'Reject ${r.id}?',
    body: approve
        ? 'You approve “${r.title}”${r.amount > 0 ? ' for ${inr(r.amount)}' : ''} on behalf of ${s.org.name}. '
            'It is recorded in the workspace history with your name and cannot be undone.'
        : 'You reject “${r.title}” on behalf of ${s.org.name}. ${r.requestedBy} sees your reason.',
    confirm: approve ? 'Approve' : 'Reject',
    acknowledge: approve && r.sensitive
        ? r.amount > 0
            ? 'I have checked the evidence and agree to pay ${inr(r.amount)}'
            : 'I have read the evidence and what this changes'
        : null,
    requireNote: !approve,
    noteLabel: approve ? 'Note (optional)' : 'Reason',
    destructive: !approve,
  );
  if (note == null || !context.mounted) return;
  s.decideApproval(r, approve: approve, note: note);
  showHmsSnack(context, '${r.id} ${approve ? 'approved' : 'rejected'}');
}

class ApprovalsTab extends StatelessWidget {
  const ApprovalsTab({super.key, required this.workspaceId});
  final String workspaceId;

  Future<void> _new(BuildContext context) async {
    final s = AppScope.read(context);
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.back_hand_rounded, color: Hms.ember),
              title: const Text('Extra work (scope hold)'),
              subtitle: const Text('Checked against the contract first'),
              onTap: () => Navigator.pop(ctx, 'hold'),
            ),
            ListTile(
              leading: const Icon(Icons.how_to_vote_outlined),
              title: const Text('Something else'),
              subtitle: const Text('A deliverable, a date, an expense…'),
              onTap: () => Navigator.pop(ctx, 'other'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (!context.mounted) return;
    if (choice == 'hold') {
      Navigator.of(context).push(MaterialPageRoute(
        builder: (_) =>
            NewHoldScreen(contractId: s.primaryContract(workspaceId).id),
      ));
    } else if (choice == 'other') {
      await showDialog<void>(
        context: context,
        builder: (_) => _RequestDialog(workspaceId: workspaceId),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final many = s.ws(workspaceId).contractIds.length > 1;
    final requests = s.approvalsIn(workspaceId);
    final holds = s.holdsIn(workspaceId)
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final forMe = requests.where(s.canDecide).toList();
    final othersRequests = requests
        .where((r) => r.status == ApprovalStatus.pending && !s.canDecide(r))
        .toList();
    final openHolds =
        holds.where((h) => h.status == HoldStatus.awaiting).toList();
    final history = <(DateTime, Widget)>[
      for (final h in holds.where((h) => h.status != HoldStatus.awaiting))
        (h.decidedAt ?? h.createdAt, _HoldCard(h, many: many)),
      for (final r in requests.where((r) => r.status != ApprovalStatus.pending))
        (r.decidedAt ?? r.at, _RequestCard(r)),
    ]..sort((a, b) => b.$1.compareTo(a.$1));

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'approval',
        backgroundColor: Hms.orange,
        foregroundColor: Hms.ink,
        onPressed: () => _new(context),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Request approval'),
      ),
      body: ListView(
        padding: _pad,
        children: [
          _Section('Waiting for your decision · ${forMe.length}'),
          if (forMe.isEmpty)
            const _Empty(
                Icons.verified_outlined, 'Nothing needs your decision.')
          else
            ...forMe.map(_RequestCard.new),
          _Section(
              'Waiting for others · ${openHolds.length + othersRequests.length}'),
          if (openHolds.isEmpty && othersRequests.isEmpty)
            const _Empty(Icons.hourglass_empty_rounded, 'Nothing is waiting.')
          else ...[
            for (final h in openHolds) _HoldCard(h, many: many),
            ...othersRequests.map(_RequestCard.new),
          ],
          if (history.isNotEmpty) ...[
            _Section('History · ${history.length}'),
            for (final h in history) h.$2,
          ],
        ],
      ),
    );
  }
}

class _RequestCard extends StatelessWidget {
  const _RequestCard(this.r);
  final ApprovalRequest r;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final mine = s.canDecide(r);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: HmsCard(
        accent: mine,
        padding: const EdgeInsets.all(14),
        onTap: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) =>
              ApprovalDetailScreen(workspaceId: r.workspaceId, id: r.id),
        )),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                      '${r.id} · from ${r.requestedBy} (${r.requestedByOrg})',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: T.body(12.5, color: Hms.muted)),
                ),
                _DecisionPill(r.status),
              ],
            ),
            const SizedBox(height: 6),
            Text(r.title, style: T.body(15.5, weight: FontWeight.w700)),
            if (r.amount > 0) Text(inr(r.amount), style: T.display(18)),
            const SizedBox(height: 4),
            Text(r.detail,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: T.body(13, color: Hms.slate)),
            if (r.evidence.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final e in r.evidence)
                    Pill(e.name,
                        bg: Hms.doneBg,
                        fg: Hms.ink,
                        icon: Icons.attach_file_rounded),
                ],
              ),
            ],
            const SizedBox(height: 10),
            if (mine)
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => decideRequest(context, r, false),
                      child: const Text('Reject'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                          backgroundColor: Hms.orange,
                          foregroundColor: Hms.ink),
                      onPressed: () => decideRequest(context, r, true),
                      child: const Text('Approve'),
                    ),
                  ),
                ],
              )
            else if (r.status == ApprovalStatus.pending)
              Text('Only ${s.whoDecides(r)} can decide.',
                  style: T.body(12.5, color: Hms.muted))
            else
              Text(
                  '${r.status == ApprovalStatus.approved ? 'Approved' : 'Rejected'} by ${r.decidedBy} · ${fmtDay(r.decidedAt!)}'
                  '${r.decisionNote == null ? '' : ' · “${r.decisionNote}”'}',
                  style: T.body(12.5,
                      weight: FontWeight.w700,
                      color: r.status == ApprovalStatus.approved
                          ? Hms.coveredFg
                          : Hms.slate)),
          ],
        ),
      ),
    );
  }
}

class _DecisionPill extends StatelessWidget {
  const _DecisionPill(this.status);
  final ApprovalStatus status;

  @override
  Widget build(BuildContext context) => switch (status) {
        ApprovalStatus.pending =>
          const Pill('Pending', bg: Hms.additionalBg, fg: Hms.additionalFg),
        ApprovalStatus.approved =>
          const Pill('Approved', bg: Hms.coveredBg, fg: Hms.coveredFg),
        ApprovalStatus.rejected =>
          const Pill('Rejected', bg: Hms.doneBg, fg: Hms.slate),
      };
}

class _HoldCard extends StatelessWidget {
  const _HoldCard(this.h, {required this.many});
  final Hold h;
  final bool many;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final c = s.contract(h.contractId);
    final wid = s.workspaceOfContract(h.contractId)!.id;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: HmsCard(
        padding: const EdgeInsets.all(14),
        onTap: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => ApprovalDetailScreen(workspaceId: wid, id: h.id),
        )),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(many ? '${h.id} · ${c.title}' : '${h.id} · scope hold',
                    style: T.body(12.5, color: Hms.muted)),
                const SizedBox(width: 8),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: VerdictBadge(h.verdict),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(h.request, style: T.body(15.5, weight: FontWeight.w700)),
            if (h.amount > 0) ...[
              const SizedBox(height: 4),
              Text('${fmtHours(h.hours)} · ${inr(h.amount)}',
                  style: T.display(18)),
            ],
            const SizedBox(height: 6),
            Text(h.clause,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: T.body(12.5, color: Hms.slate)),
            const SizedBox(height: 8),
            if (h.status == HoldStatus.awaiting)
              Row(
                children: [
                  Expanded(
                    child: Text(
                        'Only ${c.clientContact} (${c.client}) can approve.',
                        style: T.body(12.5, color: Hms.muted)),
                  ),
                  TextButton(
                    onPressed: () =>
                        Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) =>
                          ClientApprovalScreen(holdId: h.id, preview: true),
                    )),
                    child: const Text('Client view'),
                  ),
                ],
              )
            else
              Text(
                '${h.status == HoldStatus.approved ? 'Approved' : 'Declined'} by ${h.decidedBy ?? c.clientContact} · ${fmtDay(h.decidedAt ?? h.createdAt)}',
                style: T.body(13,
                    weight: FontWeight.w700,
                    color: h.status == HoldStatus.approved
                        ? Hms.coveredFg
                        : Hms.slate),
              ),
          ],
        ),
      ),
    );
  }
}

class _RequestDialog extends StatefulWidget {
  const _RequestDialog({required this.workspaceId});
  final String workspaceId;

  @override
  State<_RequestDialog> createState() => _RequestDialogState();
}

class _RequestDialogState extends State<_RequestDialog> {
  final _title = TextEditingController();
  final _detail = TextEditingController();
  final _amount = TextEditingController();
  String? _org;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _detail.dispose();
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final orgs = s
        .ws(widget.workspaceId)
        .organizations
        .where((o) => o != s.org.name)
        .toList();
    _org ??= orgs.firstOrNull;
    return AlertDialog(
      title: Text('Request approval', style: T.display(20)),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _title,
                autofocus: true,
                decoration: InputDecoration(
                    labelText: 'What should they approve?', errorText: _error),
              ),
              TextField(
                controller: _detail,
                minLines: 1,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Details'),
              ),
              TextField(
                controller: _amount,
                keyboardType: TextInputType.number,
                decoration:
                    const InputDecoration(labelText: 'Amount in ₹ (optional)'),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: _org,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Who approves'),
                items: [
                  for (final o in orgs)
                    DropdownMenuItem(value: o, child: Text(o)),
                ],
                onChanged: (v) => setState(() => _org = v),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            if (_title.text.trim().isEmpty || _org == null) {
              setState(() => _error = 'Say what needs approving');
              return;
            }
            s.requestApproval(widget.workspaceId,
                title: _title.text,
                detail: _detail.text,
                approverOrg: _org!,
                amount: int.tryParse(_amount.text.replaceAll(',', '')) ?? 0);
            Navigator.pop(context);
          },
          child: const Text('Send request'),
        ),
      ],
    );
  }
}

/// A scope hold or an approval request with its evidence, comments and full
/// history.
class ApprovalDetailScreen extends StatefulWidget {
  const ApprovalDetailScreen(
      {super.key, required this.workspaceId, required this.id});
  final String workspaceId;
  final String id;

  @override
  State<ApprovalDetailScreen> createState() => _ApprovalDetailScreenState();
}

class _ApprovalDetailScreenState extends State<ApprovalDetailScreen> {
  final _comment = TextEditingController();

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final r = s.approvalById(widget.id);
    final h =
        r == null ? s.holds.where((x) => x.id == widget.id).firstOrNull : null;
    if (r == null && h == null) {
      return Scaffold(
          appBar: AppBar(), body: const Center(child: Text('Not found')));
    }
    final String? cid = r == null ? h!.contractId : r.contractId;
    final ref =
        r?.clauseRef ?? RegExp(r'§[\w.]+').firstMatch(h!.clause)?.group(0);
    final clause = cid == null || ref == null ? null : s.clauseAt(cid, ref);
    final comments = r?.comments ?? h!.comments;
    final history = r?.history ?? s.holdHistory(h!);

    return Scaffold(
      backgroundColor: Hms.paper,
      appBar: AppBar(title: Text(r?.id ?? h!.id)),
      body: ListView(
        padding: _pad,
        children: [
          const SizedBox(height: 12),
          if (r != null) ...[
            _DecisionPill(r.status),
            const SizedBox(height: 8),
            Text(r.title, style: T.display(24)),
            if (r.amount > 0) Text(inr(r.amount), style: T.display(20)),
            const SizedBox(height: 6),
            Text(r.detail, style: T.body(14.5, color: Hms.slate)),
            const SizedBox(height: 8),
            Text(
                'Asked by ${r.requestedBy} (${r.requestedByOrg}) · ${fmtDay(r.at)}'
                '${r.dueBy == null ? '' : ' · answer by ${fmtDay(r.dueBy!, withTime: false)}'}',
                style: T.body(12.5, color: Hms.muted)),
            Text('Decided by: ${s.whoDecides(r)}',
                style: T.body(12.5, color: Hms.muted)),
          ] else ...[
            VerdictBadge(h!.verdict),
            const SizedBox(height: 8),
            Text(h.request, style: T.display(24)),
            if (h.amount > 0)
              Text('${fmtHours(h.hours)} · ${inr(h.amount)}',
                  style: T.display(20)),
            const SizedBox(height: 6),
            Text(h.reason, style: T.body(14.5, color: Hms.slate)),
            const SizedBox(height: 8),
            Text(
                'Only ${s.contract(h.contractId).clientContact} (${s.contract(h.contractId).client}) can approve.',
                style: T.body(12.5, color: Hms.muted)),
          ],
          if (clause != null) ...[
            const SizedBox(height: 16),
            SignedQuote(clause.text, label: 'Signed $ref · ${clause.heading}'),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) =>
                      ClauseScreen(contractId: cid!, clauseRef: ref!),
                )),
                child: const Text('Open clause and related discussions'),
              ),
            ),
          ],
          _Section('Evidence'),
          if (r != null && r.evidence.isNotEmpty)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [for (final f in r.evidence) AttachmentView(f)],
            )
          else if (h != null && h.evidence.isNotEmpty)
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final e in h.evidence)
                  Pill(e,
                      bg: Hms.doneBg,
                      fg: Hms.ink,
                      icon: Icons.attach_file_rounded),
              ],
            )
          else
            Text('No evidence attached.',
                style: T.body(13.5, color: Hms.muted)),
          if (r != null && s.canDecide(r)) ...[
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => decideRequest(context, r, false),
                    child: const Text('Reject'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                        backgroundColor: Hms.orange, foregroundColor: Hms.ink),
                    onPressed: () => decideRequest(context, r, true),
                    child: const Text('Approve'),
                  ),
                ),
              ],
            ),
          ],
          if (h != null && h.status == HoldStatus.awaiting) ...[
            const SizedBox(height: 14),
            OutlinedButton.icon(
              icon: const Icon(Icons.visibility_outlined),
              label: const Text('See what the client sees'),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) =>
                    ClientApprovalScreen(holdId: h.id, preview: true),
              )),
            ),
          ],
          _Section('Comments · ${comments.length}'),
          for (final c in comments) _CommentTile(c),
          _CommentInput(
            controller: _comment,
            onSend: () {
              if (r != null) {
                s.commentOnApproval(r, _comment.text);
              } else {
                s.commentOnHold(h!, _comment.text);
              }
              _comment.clear();
            },
          ),
          _Section('History'),
          for (final e in history.reversed) _HistoryTile(e),
        ],
      ),
    );
  }
}
