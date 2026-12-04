import 'package:flutter/material.dart';

import '../data/app_state.dart';
import '../models/models.dart';
import '../theme/colors.dart';
import '../theme/theme.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import 'ask_contract_screen.dart';
import 'client_approval_screen.dart';
import 'new_hold_screen.dart';

class ContractDetailScreen extends StatefulWidget {
  const ContractDetailScreen({super.key, required this.contractId});
  final String contractId;

  @override
  State<ContractDetailScreen> createState() => _ContractDetailScreenState();
}

class _ContractDetailScreenState extends State<ContractDetailScreen> {
  String _filter = 'All';

  static const _filterKinds = <String, Set<EventKind>>{
    'Done': {EventKind.done},
    'Decided': {EventKind.decided},
    'Holds': {EventKind.hold},
    'Money': {EventKind.payment, EventKind.billOverdue},
    'Complaints': {EventKind.complaint},
  };

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final c = s.contract(widget.contractId);
    final events = s
        .timelineFor(c.id)
        .where(
            (e) => _filter == 'All' || _filterKinds[_filter]!.contains(e.kind))
        .toList();
    final leakage = s.leakageFor(c.id);
    final openHolds = s.openHoldsFor(c.id);
    final complaint = s.openComplaintFor(c.id);
    final overdue = s
        .invoicesFor(c.id)
        .where((i) => i.status == InvoiceStatus.overdue)
        .length;
    final unbilled =
        openHolds.where((h) => h.verdict == Verdict.additional).length;

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            backgroundColor: Hms.ink,
            foregroundColor: Hms.paper,
            toolbarHeight: 68,
            leading: Padding(
              padding: const EdgeInsets.only(left: 12),
              child: IconButton.filled(
                style: IconButton.styleFrom(backgroundColor: Hms.ink2),
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.chevron_left_rounded, color: Hms.paper),
              ),
            ),
            leadingWidth: 64,
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${s.org.name} · ${c.client}',
                    style: T.body(13, color: Hms.fog)),
                Text(c.title, style: T.display(20, color: Hms.paper)),
              ],
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 40),
            sliver: SliverList.list(
              children: [
                Eyebrow('${c.kindLabel} · sample data'),
                const SizedBox(height: 8),
                Text(c.name, style: T.display(30)),
                const SizedBox(height: 6),
                Text(
                  '${fmtMonthYear(c.start)} – ${fmtMonthYear(c.end)} · Owner: ${c.owner} · Client contact: ${c.clientContact}',
                  style: T.body(14, color: Hms.slate),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: HmsButton('Proof Pack PDF',
                          kind: BtnKind.outline,
                          height: 50,
                          fontSize: 16,
                          icon: Icons.picture_as_pdf_outlined,
                          onPressed: () => _proofPack(context, c)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: HmsButton('New hold',
                          height: 50,
                          fontSize: 16,
                          icon: Icons.add_rounded,
                          onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                  builder: (_) =>
                                      NewHoldScreen(contractId: c.id)))),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: _StatCard(
                          dark: true,
                          label: 'Leakage Meter',
                          value: Money(leakage, size: 28, color: Hms.orange),
                          caption:
                              'at risk: $unbilled unbilled ${unbilled == 1 ? 'hold' : 'holds'}, $overdue overdue',
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _StatCard(
                          label: 'Open holds',
                          value:
                              Text('${openHolds.length}', style: T.display(30)),
                          caption: 'avg approval time 1 h 50 m',
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: _StatCard(
                          label: 'Payments',
                          value:
                              Money(s.receivedFor(c.id), size: 28, short: true),
                          caption:
                              'received of ${inrShort(s.billedFor(c.id))} billed',
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _StatCard(
                          label: 'SLA Clock',
                          value: complaint == null
                              ? Text('All clear',
                                  style: T.display(24, color: Hms.coveredFg))
                              : SlaCountdown(
                                  deadline: complaint.deadline,
                                  style: T.display(28, color: Hms.ember)),
                          caption: complaint == null
                              ? 'no open complaints'
                              : 'issue #${complaint.id.substring(2)}: ${complaint.title.toLowerCase()}',
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                _AskCard(contractId: c.id),
                const SizedBox(height: 18),
                HmsCard(
                  padding: const EdgeInsets.fromLTRB(0, 20, 0, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        child: Text('Timeline', style: T.display(26)),
                      ),
                      const SizedBox(height: 14),
                      FilterChips(
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        options: const [
                          'All',
                          'Done',
                          'Decided',
                          'Holds',
                          'Money',
                          'Complaints'
                        ],
                        selected: _filter,
                        onSelected: (v) => setState(() => _filter = v),
                      ),
                      const SizedBox(height: 8),
                      if (events.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(18),
                          child: Text('Nothing here yet.',
                              style: T.body(14, color: Hms.muted)),
                        ),
                      for (final e in events) _TimelineRow(event: e),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                if (c.todos.isNotEmpty) ...[
                  HmsCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('To do', style: T.display(22)),
                        const SizedBox(height: 6),
                        for (final t in c.todos)
                          InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => s.toggleTodo(t),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Row(
                                children: [
                                  Checkbox(
                                      value: t.done,
                                      onChanged: (_) => s.toggleTodo(t)),
                                  Expanded(
                                    child: Text(
                                      '${t.title} · due ${fmtDate(t.due)}',
                                      style: T
                                          .body(15,
                                              color:
                                                  t.done ? Hms.muted : Hms.ink)
                                          .copyWith(
                                              decoration: t.done
                                                  ? TextDecoration.lineThrough
                                                  : null),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                ],
                if (c.reminders.isNotEmpty)
                  HmsCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Reminders', style: T.display(22)),
                        const SizedBox(height: 10),
                        for (final r in c.reminders)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 7),
                            child: Row(
                              children: [
                                const Icon(Icons.notifications_none_rounded,
                                    size: 20, color: Hms.slate),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(r.title, style: T.body(15)),
                                ),
                                Text(fmtDate(r.at),
                                    style: T.body(14,
                                        color: Hms.slate,
                                        weight: FontWeight.w600)),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _proofPack(BuildContext context, Contract c) {
    final s = AppScope.read(context);
    final holds = s.holdsFor(c.id);
    final approvals =
        holds.where((h) => h.status == HoldStatus.approved).length;
    final decisions = c.events.where((e) => e.kind == EventKind.decided).length;
    final evidence = holds.fold<int>(0, (a, h) => a + h.evidence.length);

    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Eyebrow('Proof Pack'),
              const SizedBox(height: 6),
              Text('Dispute PDF in one click', style: T.display(24)),
              const SizedBox(height: 6),
              Text(c.name, style: T.body(14, color: Hms.slate)),
              const SizedBox(height: 18),
              _PackLine(
                  Icons.verified_outlined, '$approvals time-stamped approvals'),
              _PackLine(Icons.gavel_rounded, '$decisions recorded decisions'),
              _PackLine(
                  Icons.attach_file_rounded, '$evidence pieces of evidence'),
              _PackLine(Icons.receipt_long_outlined,
                  '${s.invoicesFor(c.id).length} invoices and payments'),
              const SizedBox(height: 20),
              HmsButton('Generate PDF', kind: BtnKind.ink, onPressed: () {
                Navigator.pop(ctx);
                showHmsSnack(context,
                    'Proof Pack ready (sample app: no file generated).',
                    icon: Icons.picture_as_pdf_rounded);
              }),
            ],
          ),
        ),
      ),
    );
  }
}

class _PackLine extends StatelessWidget {
  const _PackLine(this.icon, this.text);
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Icon(icon, size: 20, color: Hms.ember),
          const SizedBox(width: 12),
          Text(text, style: T.body(15)),
        ]),
      );
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.label,
    required this.value,
    required this.caption,
    this.dark = false,
  });
  final String label;
  final Widget value;
  final String caption;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    return HmsCard(
      dark: dark,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: T.body(13, color: dark ? Hms.fog : Hms.slate)),
          const SizedBox(height: 8),
          value,
          const SizedBox(height: 6),
          Text(caption,
              style:
                  T.body(12.5, color: dark ? Hms.fog : Hms.slate, height: 1.3)),
        ],
      ),
    );
  }
}

class _AskCard extends StatelessWidget {
  const _AskCard({required this.contractId});
  final String contractId;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    const q = 'Are design revisions included?';
    final a = s.ask(contractId, q);
    return HmsCard(
      dark: true,
      padding: const EdgeInsets.all(20),
      onTap: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => AskContractScreen(contractId: contractId))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                  child: Eyebrow('Ask the Contract', color: Hms.orange)),
              const Icon(Icons.arrow_forward_rounded,
                  color: Hms.orange, size: 20),
            ],
          ),
          const SizedBox(height: 10),
          Text('“$q”', style: T.body(16, color: Hms.fog)),
          const SizedBox(height: 8),
          Text('${a.text} (${a.source})',
              style: T.body(17, color: Hms.paper, weight: FontWeight.w500)),
        ],
      ),
    );
  }
}

class _TimelineRow extends StatelessWidget {
  const _TimelineRow({required this.event});
  final TimelineEvent event;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: event.holdId == null
          ? null
          : () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) =>
                  ClientApprovalScreen(holdId: event.holdId!, preview: true))),
      child: Container(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: Hms.line)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                EventPill(event),
                const Spacer(),
                Text(fmtDay(event.at), style: T.body(13, color: Hms.slate)),
              ],
            ),
            const SizedBox(height: 10),
            Text(event.title,
                style: T.body(16, weight: FontWeight.w600, height: 1.3)),
            const SizedBox(height: 4),
            Text(event.detail, style: T.body(14, color: Hms.slate)),
          ],
        ),
      ),
    );
  }
}
