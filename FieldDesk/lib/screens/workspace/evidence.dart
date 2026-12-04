import 'package:flutter/material.dart';

import '../../data/app_state.dart';
import '../../models/models.dart';
import '../../theme/colors.dart';
import '../../theme/theme.dart';
import 'contract_screens.dart';
import 'meeting_screens.dart';
import 'work_screens.dart';
import 'workspace_screen.dart';
import 'workspace_widgets.dart';

/// Lets a deep link inside a workspace switch tabs or jump to a message
/// without opening the workspace again.
class WorkspaceNav extends InheritedWidget {
  const WorkspaceNav({
    super.key,
    required this.workspaceId,
    required this.openTab,
    required this.focusMessage,
    required super.child,
  });
  final String workspaceId;
  final ValueChanged<int> openTab;
  final ValueChanged<String> focusMessage;

  static WorkspaceNav? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<WorkspaceNav>();

  @override
  bool updateShouldNotify(WorkspaceNav old) => old.workspaceId != workspaceId;
}

IconData evidenceIcon(EvidenceKind k) => switch (k) {
      EvidenceKind.clause => Icons.gavel_rounded,
      EvidenceKind.message => Icons.chat_bubble_outline_rounded,
      EvidenceKind.meeting => Icons.videocam_outlined,
      EvidenceKind.invoice => Icons.receipt_long_outlined,
      EvidenceKind.approval => Icons.how_to_vote_outlined,
      EvidenceKind.task => Icons.task_alt_rounded,
      EvidenceKind.document => Icons.description_outlined,
      EvidenceKind.amendment => Icons.edit_note_rounded,
    };

/// Opens the record an AI answer points to.
void openEvidence(BuildContext context, EvidenceRef r) {
  final s = AppScope.read(context);
  final nav = WorkspaceNav.maybeOf(context);
  final here = nav != null && nav.workspaceId == r.workspaceId;
  void push(Widget w) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));
  void tab(int t) => here
      ? nav.openTab(t)
      : push(WorkspaceScreen(workspaceId: r.workspaceId, initialTab: t));
  final id = r.targetId;

  switch (r.kind) {
    case EvidenceKind.clause:
      final parts = id?.split('|');
      if (parts == null || parts.length != 2) return;
      push(ClauseScreen(contractId: parts[0], clauseRef: parts[1]));
    case EvidenceKind.message:
      if (id == null) {
        if (r.quote != null) {
          showEvidence(context, source: r.label, detail: r.quote!);
        } else {
          tab(WorkspaceTabs.chat);
        }
      } else if (here) {
        nav.focusMessage(id);
      } else {
        push(WorkspaceScreen(
            workspaceId: r.workspaceId,
            initialTab: WorkspaceTabs.chat,
            focusMessageId: id));
      }
    case EvidenceKind.meeting:
      if (id != null && s.meetingById(id) != null) {
        push(MeetingDetailScreen(meetingId: id));
      } else {
        tab(WorkspaceTabs.meetings);
      }
    case EvidenceKind.invoice:
      tab(WorkspaceTabs.invoices);
    case EvidenceKind.approval:
      if (id == null) return tab(WorkspaceTabs.approvals);
      push(ApprovalDetailScreen(workspaceId: r.workspaceId, id: id));
    case EvidenceKind.task:
      if (id == null) return tab(WorkspaceTabs.tasks);
      push(TaskDetailScreen(workspaceId: r.workspaceId, taskId: id));
    case EvidenceKind.amendment:
      final cid = id?.split('|').first;
      if (cid == null) return tab(WorkspaceTabs.contracts);
      push(ContractView(workspaceId: r.workspaceId, contractId: cid));
    case EvidenceKind.document:
      final f = s.filesFor(r.workspaceId).where((f) => f.id == id).firstOrNull;
      if (f != null) openAttachment(context, f);
  }
}

/// The sources behind an AI answer, each one tappable.
class EvidenceChips extends StatelessWidget {
  const EvidenceChips(this.refs, {super.key, this.onDark = false});
  final List<EvidenceRef> refs;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    if (refs.isEmpty) return const SizedBox.shrink();
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final r in refs.take(6))
          ActionChip(
            avatar: Icon(evidenceIcon(r.kind), size: 15),
            label: Text(r.label, overflow: TextOverflow.ellipsis),
            labelStyle: T.body(12, weight: FontWeight.w600),
            visualDensity: VisualDensity.compact,
            tooltip: r.quote,
            onPressed: () => openEvidence(context, r),
          ),
      ],
    );
  }
}

/// "Group Manager · AI · shared" or "Personal Assistant · AI · private".
class AssistantLabel extends StatelessWidget {
  const AssistantLabel(this.kind, {super.key});
  final AssistantKind kind;

  @override
  Widget build(BuildContext context) {
    final group = kind == AssistantKind.groupManager;
    return Text.rich(
      TextSpan(children: [
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Padding(
            padding: const EdgeInsets.only(right: 5),
            child: Icon(
                group ? Icons.auto_awesome_rounded : Icons.lock_person_outlined,
                size: 14,
                color: group ? Hms.orange : Hms.clarifyFg),
          ),
        ),
        TextSpan(
            text: group
                ? 'Group Manager · AI · everyone here sees this'
                : 'Personal Assistant · AI · only you see this'),
      ]),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: T.body(12.5,
          color: group ? Hms.ember : Hms.clarifyFg, weight: FontWeight.w700),
    );
  }
}

/// Thumbs up / down on an AI answer. Your rating is private.
class AnswerFeedback extends StatelessWidget {
  const AnswerFeedback(this.answer, {super.key});
  final AiAnswer answer;

  static const reasons = [
    'Wrong or out of date',
    'Wrong source',
    'Missing information',
    'Not what I asked',
  ];

  Future<void> _down(BuildContext context) async {
    final res = await showModalBottomSheet<(String, String)>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => const _FeedbackSheet(reasons: reasons),
    );
    if (res == null || !context.mounted) return;
    AppScope.read(context)
        .rateAnswer(answer, helpful: false, reason: res.$1, note: res.$2);
  }

  @override
  Widget build(BuildContext context) {
    final f = answer.feedback;
    if (f != null) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(f.helpful ? Icons.thumb_up_alt : Icons.thumb_down_alt,
              size: 14, color: Hms.muted),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              f.helpful
                  ? 'You found this helpful'
                  : 'Thanks. Reported: ${f.reason ?? 'not helpful'}',
              style: T.body(11.5, color: Hms.muted),
            ),
          ),
        ],
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Helpful?', style: T.body(11.5, color: Hms.muted)),
        IconButton(
          tooltip: 'Helpful',
          visualDensity: VisualDensity.compact,
          iconSize: 17,
          icon: const Icon(Icons.thumb_up_alt_outlined, color: Hms.slate),
          onPressed: () =>
              AppScope.read(context).rateAnswer(answer, helpful: true),
        ),
        IconButton(
          tooltip: 'Not helpful',
          visualDensity: VisualDensity.compact,
          iconSize: 17,
          icon: const Icon(Icons.thumb_down_alt_outlined, color: Hms.slate),
          onPressed: () => _down(context),
        ),
      ],
    );
  }
}

class _FeedbackSheet extends StatefulWidget {
  const _FeedbackSheet({required this.reasons});
  final List<String> reasons;

  @override
  State<_FeedbackSheet> createState() => _FeedbackSheetState();
}

class _FeedbackSheetState extends State<_FeedbackSheet> {
  final _note = TextEditingController();
  String? _reason;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(
            20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('What was wrong?', style: T.display(20)),
            const SizedBox(height: 4),
            Text('Only you and the team improving the AI see this.',
                style: T.body(12.5, color: Hms.muted)),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final r in widget.reasons)
                  ChoiceChip(
                    label: Text(r),
                    selected: _reason == r,
                    onSelected: (_) => setState(() => _reason = r),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _note,
              decoration:
                  const InputDecoration(labelText: 'Anything else? (optional)'),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _reason == null
                    ? null
                    : () => Navigator.pop(context, (_reason!, _note.text)),
                child: const Text('Send feedback'),
              ),
            ),
          ],
        ),
      );
}
