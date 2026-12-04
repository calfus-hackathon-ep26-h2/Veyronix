import 'package:flutter/material.dart';

import '../data/app_state.dart';
import '../models/models.dart';
import '../theme/colors.dart';
import '../theme/theme.dart';
import '../utils/format.dart';
import '../widgets/common.dart';

class ComplaintsScreen extends StatelessWidget {
  const ComplaintsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final open = s.openComplaints
      ..sort((a, b) => a.deadline.compareTo(b.deadline));
    final resolved = s.complaints.where((c) => c.resolved).toList();

    return Scaffold(
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          const PageHeader(eyebrow: 'SLA Clock', title: 'Complaints'),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
            child: Text(
              open.isEmpty
                  ? 'No clocks running. Nice.'
                  : '${open.length} clocks running. Fix inside the SLA and it’s on record.',
              style: T.body(15, color: Hms.slate),
            ),
          ),
          for (final c in open)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: _ComplaintCard(complaint: c),
            ),
          if (resolved.isNotEmpty) ...[
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 16, 20, 10),
              child: Eyebrow('Resolved', color: Hms.slate),
            ),
            for (final c in resolved)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: _ComplaintCard(complaint: c),
              ),
          ],
          const SizedBox(height: 32),
        ],
      ),
    );
  }
}

class _ComplaintCard extends StatelessWidget {
  const _ComplaintCard({required this.complaint});
  final Complaint complaint;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final c = complaint;
    final contract = s.contract(c.contractId);
    final total = Duration(hours: c.slaHours).inSeconds;
    final used = DateTime.now().difference(c.raisedAt).inSeconds;
    final progress = (used / total).clamp(0.0, 1.0);

    return Opacity(
      opacity: c.resolved ? 0.6 : 1,
      child: HmsCard(
        accent: !c.resolved,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Pill(c.resolved ? 'Resolved' : 'Complaint',
                    bg: c.resolved ? Hms.coveredBg : Hms.clarifyBg,
                    fg: c.resolved ? Hms.coveredFg : Hms.clarifyFg,
                    icon: c.resolved
                        ? Icons.check_rounded
                        : Icons.timer_outlined),
                const Spacer(),
                Text('#${c.id.substring(2)}',
                    style:
                        T.body(13, color: Hms.slate, weight: FontWeight.w600)),
              ],
            ),
            const SizedBox(height: 12),
            Text(c.title, style: T.display(20)),
            const SizedBox(height: 4),
            Text('${contract.name} · SLA ${c.slaHours} h under ${c.clause}',
                style: T.body(14, color: Hms.slate)),
            Text('Raised ${fmtDay(c.raisedAt)} · assigned to ${c.assignee}',
                style: T.body(14, color: Hms.slate)),
            if (!c.resolved) ...[
              const SizedBox(height: 14),
              SlaCountdown(
                  deadline: c.deadline, style: T.display(36, color: Hms.ember)),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 8,
                  backgroundColor: Hms.line,
                  color: progress > 0.75 ? Hms.ember : Hms.orange,
                ),
              ),
              const SizedBox(height: 16),
              HmsButton('Mark resolved',
                  kind: BtnKind.ink,
                  height: 48,
                  fontSize: 16,
                  icon: Icons.check_rounded, onPressed: () {
                s.resolve(c);
                showHmsSnack(
                    context, 'Resolved inside the SLA. Saved to the timeline.');
              }),
            ],
          ],
        ),
      ),
    );
  }
}
