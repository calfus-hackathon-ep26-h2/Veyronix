import 'package:flutter/material.dart';

import '../../data/app_state.dart';
import '../../models/models.dart';
import '../../theme/colors.dart';
import '../../theme/theme.dart';
import '../../utils/format.dart';
import '../../widgets/common.dart';
import 'evidence.dart';
import 'meeting_screens.dart';
import 'workspace_widgets.dart';

// ─── Shared bits ──────────────────────────────────────────────────────────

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
        padding: const EdgeInsets.symmetric(vertical: 36),
        child: Column(
          children: [
            Icon(icon, size: 36, color: Hms.mist),
            const SizedBox(height: 10),
            Text(text,
                textAlign: TextAlign.center,
                style: T.body(14, color: Hms.muted)),
          ],
        ),
      );
}

const _listPadding = EdgeInsets.fromLTRB(16, 4, 16, 110);

// ─── Files ────────────────────────────────────────────────────────────────

class FilesTab extends StatefulWidget {
  const FilesTab({super.key, required this.workspaceId});
  final String workspaceId;

  @override
  State<FilesTab> createState() => _FilesTabState();
}

class _FilesTabState extends State<FilesTab> {
  String _filter = 'All';

  Future<void> _upload() async {
    final f = await pickAttachment(context, widget.workspaceId);
    if (f == null || !mounted) return;
    final access = await showAccessSheet(context, widget.workspaceId,
        current: DocAccess.everyone, title: 'Who can open ${f.name}?');
    if (access == null || !mounted) return;
    AppScope.read(context)
        .uploadDocument(widget.workspaceId, f, access.$1, access.$2);
    showHmsSnack(context, '${f.name} uploaded');
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final files = s
        .filesFor(widget.workspaceId)
        .where((f) => switch (_filter) {
              'Contracts' => f.signedOriginal ||
                  (f.contractId != null && f.kind == AttachmentKind.document),
              'Photos' => f.kind == AttachmentKind.photo,
              'Documents' => f.kind == AttachmentKind.document,
              'Restricted' =>
                !f.signedOriginal && f.access != DocAccess.everyone,
              _ => true,
            })
        .toList();

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'upload',
        backgroundColor: Hms.orange,
        foregroundColor: Hms.ink,
        onPressed: _upload,
        icon: const Icon(Icons.upload_rounded),
        label: const Text('Upload'),
      ),
      body: ListView(
        padding: _listPadding,
        children: [
          const SizedBox(height: 12),
          FilterChips(
            padding: EdgeInsets.zero,
            options: const [
              'All',
              'Contracts',
              'Photos',
              'Documents',
              'Restricted'
            ],
            selected: _filter,
            onSelected: (v) => setState(() => _filter = v),
          ),
          const SizedBox(height: 6),
          Text('You only see files you are allowed to open.',
              style: T.body(12, color: Hms.muted)),
          const SizedBox(height: 10),
          if (files.isEmpty)
            const _Empty(Icons.folder_open_rounded, 'No files here yet.')
          else
            for (final f in files)
              Card(
                elevation: 0,
                color: Hms.card,
                margin: const EdgeInsets.only(bottom: 8),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(
                      color: f.signedOriginal ? Hms.coveredFg : Hms.line),
                ),
                child: ListTile(
                  onTap: () => openAttachment(context, f),
                  leading: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(
                      width: 44,
                      height: 44,
                      child: f.kind == AttachmentKind.photo && f.bytes != null
                          ? Image.memory(f.bytes!, fit: BoxFit.cover)
                          : ColoredBox(
                              color: f.signedOriginal
                                  ? Hms.coveredBg
                                  : f.kind == AttachmentKind.photo
                                      ? Hms.shade2
                                      : Hms.additionalBg,
                              child: Icon(
                                f.kind == AttachmentKind.photo
                                    ? Icons.image_outlined
                                    : Icons.picture_as_pdf_outlined,
                                color: f.signedOriginal
                                    ? Hms.coveredFg
                                    : f.kind == AttachmentKind.photo
                                        ? Hms.fog
                                        : Hms.ember,
                              ),
                            ),
                    ),
                  ),
                  title: Text(f.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: T.body(14.5, weight: FontWeight.w600)),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                          '${fileSize(f.sizeBytes)} · ${f.by} · ${fmtDay(f.at, withTime: false)}',
                          style: T.body(12.5, color: Hms.muted)),
                      Row(
                        children: [
                          Icon(
                              f.signedOriginal
                                  ? Icons.verified_rounded
                                  : f.access == DocAccess.everyone
                                      ? Icons.groups_outlined
                                      : Icons.lock_outline_rounded,
                              size: 13,
                              color:
                                  f.signedOriginal ? Hms.coveredFg : Hms.slate),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(s.accessLabel(f),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: T.body(12, color: Hms.slate)),
                          ),
                        ],
                      ),
                    ],
                  ),
                  trailing: s.canManageAccess(f)
                      ? IconButton(
                          tooltip: 'Who can open this',
                          icon: const Icon(Icons.manage_accounts_outlined),
                          onPressed: () async {
                            final a = await showAccessSheet(
                                context, widget.workspaceId,
                                current: f.access,
                                people: f.allowed,
                                title: 'Who can open ${f.name}?');
                            if (a != null) s.setAccess(f, a.$1, a.$2);
                          },
                        )
                      : null,
                ),
              ),
        ],
      ),
    );
  }
}

/// Choose who can open a file. Returns the access level and, for
/// [DocAccess.named], the chosen people.
Future<(DocAccess, List<String>)?> showAccessSheet(
  BuildContext context,
  String wid, {
  required DocAccess current,
  List<String> people = const [],
  required String title,
}) =>
    showModalBottomSheet<(DocAccess, List<String>)>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _AccessSheet(
          workspaceId: wid, current: current, people: people, title: title),
    );

class _AccessSheet extends StatefulWidget {
  const _AccessSheet({
    required this.workspaceId,
    required this.current,
    required this.people,
    required this.title,
  });
  final String workspaceId;
  final DocAccess current;
  final List<String> people;
  final String title;

  @override
  State<_AccessSheet> createState() => _AccessSheetState();
}

class _AccessSheetState extends State<_AccessSheet> {
  late DocAccess _access = widget.current;
  late final Set<String> _people = {...widget.people};

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final others = s
        .participantsIn(widget.workspaceId)
        .where((p) => !p.isMe && !p.invited)
        .toList();
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.title, style: T.display(20)),
              const SizedBox(height: 4),
              Text(
                  'The server enforces this. Signed contracts are always open to every party.',
                  style: T.body(12.5, color: Hms.muted)),
              RadioGroup<DocAccess>(
                groupValue: _access,
                onChanged: (v) => setState(() => _access = v ?? _access),
                child: Column(
                  children: [
                    const RadioListTile(
                      contentPadding: EdgeInsets.zero,
                      value: DocAccess.everyone,
                      title: Text('Everyone in this workspace'),
                    ),
                    RadioListTile(
                      contentPadding: EdgeInsets.zero,
                      value: DocAccess.myOrg,
                      title: Text('Only ${s.org.name}'),
                    ),
                    const RadioListTile(
                      contentPadding: EdgeInsets.zero,
                      value: DocAccess.named,
                      title: Text('Only people I choose'),
                    ),
                  ],
                ),
              ),
              if (_access == DocAccess.named)
                for (final p in others)
                  CheckboxListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.only(left: 24),
                    value: _people.contains(p.name),
                    onChanged: (v) => setState(() => v == true
                        ? _people.add(p.name)
                        : _people.remove(p.name)),
                    title: Text(p.name),
                    subtitle: Text(p.org),
                  ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.pop(
                      context, (_access, _people.toList()..sort())),
                  child: const Text('Save'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─── Invoices ─────────────────────────────────────────────────────────────

class InvoicesTab extends StatelessWidget {
  const InvoicesTab({super.key, required this.workspaceId});
  final String workspaceId;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final list = s.invoicesIn(workspaceId)
      ..sort((a, b) => b.due.compareTo(a.due));
    final overdue = list
        .where((i) => i.status == InvoiceStatus.overdue)
        .fold<int>(0, (a, i) => a + i.amount);

    return ListView(
      padding: _listPadding,
      children: [
        const SizedBox(height: 12),
        HmsCard(
          dark: true,
          child: Row(
            children: [
              _Stat(
                  'Received',
                  inrShort(list
                      .where((i) => i.status == InvoiceStatus.paid)
                      .fold<int>(0, (a, i) => a + i.amount)),
                  Hms.paper),
              _Stat('Billed',
                  inrShort(list.fold<int>(0, (a, i) => a + i.amount)), Hms.fog),
              _Stat('Overdue', inrShort(overdue),
                  overdue > 0 ? Hms.orange : Hms.fog),
            ],
          ),
        ),
        _Section('Invoices · ${list.length}'),
        if (list.isEmpty)
          const _Empty(Icons.receipt_long_outlined, 'No invoices yet.')
        else
          for (final i in list)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: HmsCard(
                padding: const EdgeInsets.all(14),
                accent: i.status == InvoiceStatus.overdue,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text('${i.label} · ${i.id}',
                              style: T.body(14.5, weight: FontWeight.w700)),
                        ),
                        switch (i.status) {
                          InvoiceStatus.paid => const Pill('Paid',
                              bg: Hms.coveredBg, fg: Hms.coveredFg),
                          InvoiceStatus.due =>
                            const Pill('Due', bg: Hms.doneBg, fg: Hms.ink),
                          InvoiceStatus.overdue => const Pill('Overdue',
                              bg: Hms.additionalBg, fg: Hms.additionalFg),
                        },
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(inr(i.amount), style: T.display(22)),
                    const SizedBox(height: 4),
                    Text(
                      i.status == InvoiceStatus.paid
                          ? 'Paid ${fmtDay(i.paidAt ?? i.due, withTime: false)}'
                          : 'Due ${fmtDate(i.due)}${i.remindersSent > 0 ? ' · ${i.remindersSent} of 3 reminders sent' : ''}',
                      style: T.body(12.5, color: Hms.muted),
                    ),
                    if (i.status != InvoiceStatus.paid) ...[
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: i.remindersSent >= 3
                                  ? null
                                  : () {
                                      s.sendReminder(i);
                                      showHmsSnack(context,
                                          'Reminder ${i.remindersSent} of 3 sent');
                                    },
                              child: Text(i.remindersSent >= 3
                                  ? 'All reminders sent'
                                  : 'Reminder ${i.remindersSent + 1} of 3'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: FilledButton(
                              style: FilledButton.styleFrom(
                                  backgroundColor: Hms.ink,
                                  foregroundColor: Hms.paper),
                              onPressed: () async {
                                final ok = await confirmAction(
                                  context,
                                  title: 'Mark ${i.id} as paid?',
                                  body:
                                      'Only do this once ${inr(i.amount)} is in your account. It updates the money records for everyone in this workspace.',
                                  confirm: 'Mark paid',
                                );
                                if (ok) s.markPaid(i);
                              },
                              child: const Text('Mark paid'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value, this.color);
  final String label, value;
  final Color color;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: T.body(12, color: Hms.mist)),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(value, style: T.display(20, color: color)),
            ),
          ],
        ),
      );
}

// ─── Activity: decisions and conversations ─────────────────────────────────

class ActivityTab extends StatefulWidget {
  const ActivityTab({super.key, required this.workspaceId});
  final String workspaceId;

  @override
  State<ActivityTab> createState() => _ActivityTabState();
}

class _ActivityTabState extends State<ActivityTab> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final q = _q.trim().toLowerCase();
    final events = s
        .timelineIn(widget.workspaceId)
        .where((e) =>
            q.isEmpty ||
            e.title.toLowerCase().contains(q) ||
            e.detail.toLowerCase().contains(q))
        .toList();
    final hits = q.isEmpty
        ? <ChatMessage>[]
        : (s
            .messagesFor(widget.workspaceId)
            .where((m) => m.text.toLowerCase().contains(q))
            .toList()
          ..sort((a, b) => b.at.compareTo(a.at)));

    return ListView(
      padding: _listPadding,
      children: [
        const SizedBox(height: 12),
        TextField(
          onChanged: (v) => setState(() => _q = v),
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: Hms.card,
            prefixIcon: const Icon(Icons.search_rounded),
            hintText: 'Search messages and decisions',
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: Hms.line),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: Hms.line),
            ),
          ),
        ),
        if (q.isNotEmpty) ...[
          _Section('Messages · ${hits.length}'),
          if (hits.isEmpty)
            Text('No messages match.', style: T.body(14, color: Hms.muted))
          else
            for (final m in hits)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: HmsCard(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (m.sender == Sender.ai)
                            const AiLabel()
                          else
                            Text(m.name,
                                style: T.body(12.5,
                                    weight: FontWeight.w700,
                                    color: m.sender == Sender.client
                                        ? Hms.clarifyFg
                                        : Hms.ember)),
                          const Spacer(),
                          Text(fmtDay(m.at),
                              style: T.body(12, color: Hms.muted)),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(m.text, style: T.body(14)),
                    ],
                  ),
                ),
              ),
        ],
        _Section(q.isEmpty
            ? 'Decisions & events'
            : 'Decisions & events · ${events.length}'),
        if (events.isEmpty)
          Text('Nothing matches.', style: T.body(14, color: Hms.muted))
        else
          for (final e in events)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 74,
                    child: Text(fmtDay(e.at, withTime: false),
                        style: T.body(12.5, color: Hms.muted)),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        EventPill(e),
                        const SizedBox(height: 6),
                        Text(e.title,
                            style: T.body(14.5, weight: FontWeight.w600)),
                        const SizedBox(height: 2),
                        Text(e.detail, style: T.body(13, color: Hms.slate)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
      ],
    );
  }
}

// ─── AI: Group Manager ────────────────────────────────────────────────────

class AiTab extends StatefulWidget {
  const AiTab({super.key, required this.workspaceId, required this.onOpenChat});
  final String workspaceId;
  final VoidCallback onOpenChat;

  @override
  State<AiTab> createState() => _AiTabState();
}

class _AiTabState extends State<AiTab> {
  final _q = TextEditingController();

  static const _starters = [
    'What does the contract cover?',
    'Summarise the last meeting',
    'What did we decide about the launch?',
    'Analyse our invoices',
    'What is waiting for approval?',
    'Who is responsible for the content?',
  ];

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  void _ask(String text) {
    if (text.trim().isEmpty) return;
    AppScope.read(context).askManager(widget.workspaceId, text);
    _q.clear();
    widget.onOpenChat();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final tips = s.suggestionsFor(widget.workspaceId);

    return ListView(
      padding: _listPadding,
      children: [
        const SizedBox(height: 12),
        HmsCard(
          dark: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const AiLabel(text: 'Group Manager'),
              const SizedBox(height: 8),
              Text('Shared AI for this workspace',
                  style: T.display(20, color: Hms.paper)),
              const SizedBox(height: 6),
              Text(
                'It reads only this workspace: contracts, chat history, meetings, tasks, approvals and invoices. '
                'Its answers are posted in the chat with their sources, so everyone here sees them. '
                'It never sees your Personal Assistant conversation.',
                style: T.body(13.5, color: Hms.fog),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _q,
                onSubmitted: _ask,
                style: T.body(15, color: Hms.paper),
                cursorColor: Hms.orange,
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: Hms.ink2,
                  hintText: 'Ask about this workspace',
                  hintStyle: T.body(15, color: Hms.mist),
                  suffixIcon: IconButton(
                    tooltip: 'Ask',
                    icon: const Icon(Icons.auto_awesome_rounded,
                        color: Hms.orange),
                    onPressed: () => _ask(_q.text),
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final q in _starters)
                    ActionChip(
                      label: Text(q),
                      labelStyle: T.body(12.5, color: Hms.paper),
                      backgroundColor: Hms.ink3,
                      side: BorderSide.none,
                      onPressed: () => _ask(q),
                    ),
                ],
              ),
            ],
          ),
        ),
        _Section('Suggestions · ${tips.length}'),
        if (tips.isEmpty)
          const _Empty(Icons.check_circle_outline_rounded,
              'Nothing needs your attention right now.')
        else
          for (final t in tips)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: HmsCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(t.icon, color: Hms.ember, size: 22),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(t.title,
                              style: T.body(14.5, weight: FontWeight.w600)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    InkWell(
                      onTap: () => t.ref != null
                          ? openEvidence(context, t.ref!)
                          : showEvidence(context,
                              source: 'From this workspace',
                              detail: t.evidence),
                      child: Row(
                        children: [
                          const Icon(Icons.link_rounded,
                              size: 16, color: Hms.slate),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(t.evidence,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: T.body(12.5, color: Hms.slate)),
                          ),
                        ],
                      ),
                    ),
                    if (t.action != null) ...[
                      const SizedBox(height: 10),
                      Align(
                        alignment: Alignment.centerRight,
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                              backgroundColor: Hms.orange,
                              foregroundColor: Hms.ink),
                          onPressed: t.action,
                          child: Text(t.actionLabel ?? 'Do it'),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
      ],
    );
  }
}

// ─── Overview: purpose, organizations, participants ───────────────────────

class OverviewTab extends StatelessWidget {
  const OverviewTab(
      {super.key, required this.workspaceId, required this.onOpenTab});
  final String workspaceId;
  final ValueChanged<int> onOpenTab;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final w = s.ws(workspaceId);
    final next = s.meetingsFor(workspaceId).where((m) => m.upcoming).toList()
      ..sort((a, b) => a.at.compareTo(b.at));
    final tips = s.suggestionsFor(workspaceId);
    final openTasks = s.tasksFor(workspaceId).where((t) => !t.done).length;

    Widget stat(String label, int n, int tab) => Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => onOpenTab(tab),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                children: [
                  Text('$n', style: T.display(22, color: Hms.paper)),
                  Text(label, style: T.body(12, color: Hms.mist)),
                ],
              ),
            ),
          ),
        );

    return ListView(
      padding: _listPadding,
      children: [
        const SizedBox(height: 12),
        HmsCard(
          dark: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(w.purpose, style: T.body(15, color: Hms.paper)),
              const SizedBox(height: 6),
              Text('Since ${fmtDate(w.createdAt)} ${w.createdAt.year}',
                  style: T.body(12.5, color: Hms.mist)),
              const SizedBox(height: 14),
              Row(
                children: [
                  stat('Contracts', w.contractIds.length,
                      WorkspaceTabs.contracts),
                  stat('People', w.participants.length, WorkspaceTabs.overview),
                  stat('Waiting', s.openHoldsIn(workspaceId).length,
                      WorkspaceTabs.approvals),
                  stat('Tasks', openTasks, WorkspaceTabs.tasks),
                ],
              ),
            ],
          ),
        ),
        if (next.isNotEmpty) ...[
          _Section('Next meeting'),
          MeetingCard(next.first),
        ],
        if (tips.isNotEmpty) ...[
          _Section('Group Manager says'),
          HmsCard(
            padding: const EdgeInsets.all(14),
            onTap: () => onOpenTab(WorkspaceTabs.ai),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const AiLabel(),
                const SizedBox(height: 6),
                Text(tips.first.title,
                    style: T.body(14.5, weight: FontWeight.w600)),
                if (tips.length > 1)
                  Text('+ ${tips.length - 1} more suggestions',
                      style: T.body(12.5, color: Hms.muted)),
              ],
            ),
          ),
        ],
        _Section('Organizations · ${w.organizations.length}'),
        for (final o in w.organizations)
          Card(
            elevation: 0,
            color: Hms.card,
            margin: const EdgeInsets.only(bottom: 8),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: o == s.org.name ? Hms.orange : Hms.line),
            ),
            child: ListTile(
              leading: InitialTile(o[0], size: 38),
              title: Text(o, style: T.body(15, weight: FontWeight.w600)),
              subtitle: Text(
                '${w.participants.where((p) => p.org == o).length} people${o == s.org.name ? ' · your organization' : ''}',
                style: T.body(12.5, color: Hms.muted),
              ),
            ),
          ),
        _Section('Participants · ${w.participants.length}',
            trailing: TextButton.icon(
              icon: const Icon(Icons.person_add_alt_rounded, size: 18),
              label: const Text('Invite'),
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) =>
                    _InviteParticipantDialog(workspaceId: workspaceId),
              ),
            )),
        for (final p in w.participants)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: CircleAvatar(
              backgroundColor: p.isMe
                  ? Hms.ink
                  : p.org == s.org.name
                      ? Hms.additionalBg
                      : Hms.clarifyBg,
              child: Text(
                p.isMe ? 'Me' : p.name[0],
                style: T.body(13,
                    weight: FontWeight.w700,
                    color: p.isMe
                        ? Hms.paper
                        : p.org == s.org.name
                            ? Hms.additionalFg
                            : Hms.clarifyFg),
              ),
            ),
            title: Text(p.isMe ? '${p.name} (you)' : p.name,
                style: T.body(14.5, weight: FontWeight.w600)),
            subtitle: Text('${p.title.isEmpty ? '' : '${p.title} · '}${p.org}',
                style: T.body(12.5, color: Hms.muted)),
            trailing: p.invited
                ? const Pill('Invited', bg: Hms.doneBg, fg: Hms.slate)
                : p.role == OrgRole.member
                    ? null
                    : Pill(p.role.label, bg: Hms.doneBg, fg: Hms.ink),
          ),
        _Section('Invite code'),
        Row(
          children: [
            Expanded(
              child: Text(
                'Share ${w.inviteCode} with a partner organization so they can join.',
                style: T.body(13.5, color: Hms.slate),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _InviteParticipantDialog extends StatefulWidget {
  const _InviteParticipantDialog({required this.workspaceId});
  final String workspaceId;

  @override
  State<_InviteParticipantDialog> createState() =>
      _InviteParticipantDialogState();
}

class _InviteParticipantDialogState extends State<_InviteParticipantDialog> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _title = TextEditingController();
  late String _org = AppScope.read(context).org.name;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.read(context);
    final w = s.ws(widget.workspaceId);
    return AlertDialog(
      title: Text('Invite to workspace', style: T.display(20)),
      content: SizedBox(
        width: 380,
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _name,
                autofocus: true,
                validator: (v) =>
                    (v ?? '').trim().isEmpty ? 'Enter a name' : null,
                decoration: const InputDecoration(labelText: 'Name'),
              ),
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                validator: (v) {
                  final t = (v ?? '').trim().toLowerCase();
                  if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$').hasMatch(t)) {
                    return 'Enter a valid email';
                  }
                  return w.participants.any((p) => p.email == t)
                      ? 'Already in this workspace'
                      : null;
                },
                decoration: const InputDecoration(labelText: 'Work email'),
              ),
              TextFormField(
                controller: _title,
                decoration: const InputDecoration(labelText: 'Role or title'),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: _org,
                decoration: const InputDecoration(labelText: 'Organization'),
                items: [
                  for (final o in w.organizations)
                    DropdownMenuItem(value: o, child: Text(o)),
                ],
                onChanged: (v) => setState(() => _org = v ?? _org),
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
            if (!_form.currentState!.validate()) return;
            s.inviteParticipant(widget.workspaceId,
                name: _name.text,
                email: _email.text,
                orgName: _org,
                title: _title.text);
            Navigator.pop(context);
          },
          child: const Text('Send invite'),
        ),
      ],
    );
  }
}
