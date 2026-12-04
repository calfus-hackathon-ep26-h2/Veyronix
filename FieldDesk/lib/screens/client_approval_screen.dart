import 'package:flutter/material.dart';

import '../data/app_state.dart';
import '../models/models.dart';
import '../theme/colors.dart';
import '../theme/theme.dart';
import '../utils/format.dart';
import '../widgets/brand.dart';
import '../widgets/common.dart';

/// What the client sees when they open the approval link.
class ClientApprovalScreen extends StatelessWidget {
  const ClientApprovalScreen(
      {super.key, required this.holdId, this.preview = false});
  final String holdId;

  /// True when the contractor is previewing the client link inside the app.
  final bool preview;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final h = s.hold(holdId);
    final c = s.contract(h.contractId);
    final clarify = h.verdict == Verdict.clarify;

    return Scaffold(
      backgroundColor: Hms.card,
      body: SafeArea(
        child: Column(
          children: [
            if (preview)
              Container(
                width: double.infinity,
                color: Hms.ink,
                padding: const EdgeInsets.fromLTRB(8, 4, 16, 4),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded, color: Hms.paper),
                    ),
                    Expanded(
                      child: Text(
                          'Preview · this is what ${c.clientContact} sees',
                          style: T.body(13, color: Hms.fog)),
                    ),
                    Text(h.id, style: T.display(13, color: Hms.orange)),
                  ],
                ),
              ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(22, 22, 22, 24),
                children: [
                  Row(
                    children: [
                      const HmsLogo(size: 34),
                      const SizedBox(width: 12),
                      Text('${s.org.name} via ',
                          style: T.body(15, color: Hms.slate)),
                      const Wordmark(size: 15),
                    ],
                  ),
                  const SizedBox(height: 22),
                  Eyebrow(
                      switch (h.status) {
                        HoldStatus.awaiting =>
                          clarify ? 'Quick question' : 'Approval needed',
                        HoldStatus.approved => 'Approved',
                        HoldStatus.declined => 'Declined',
                      },
                      color: h.status == HoldStatus.approved
                          ? Hms.coveredFg
                          : Hms.ember),
                  const SizedBox(height: 8),
                  Text(
                    clarify
                        ? 'Is this part of your ${c.title.toLowerCase()}?'
                        : 'Extra work on your ${c.title.toLowerCase()}',
                    style: T.display(32),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      for (var i = 0; i < 3; i++) ...[
                        if (i > 0) const SizedBox(width: 10),
                        Expanded(
                          child: EvidenceTile(
                            height: 96,
                            label: i < h.evidence.length ? h.evidence[i] : '',
                            icon: const [
                              Icons.mail_outline_rounded,
                              Icons.draw_outlined,
                              Icons.mic_none_rounded
                            ][i],
                            shade: const [
                              Hms.shade1,
                              Hms.shade2,
                              Hms.shade3
                            ][i],
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Hms.paper,
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('What we found',
                            style: T.body(17, weight: FontWeight.w600)),
                        const SizedBox(height: 4),
                        Text(h.found, style: T.body(16, color: Hms.slate)),
                        const SizedBox(height: 16),
                        Text(clarify ? 'Why we’re asking' : 'Why it’s extra',
                            style: T.body(17, weight: FontWeight.w600)),
                        const SizedBox(height: 4),
                        Text(h.reason, style: T.body(16, color: Hms.slate)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  if (h.amount > 0)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Text(
                              '${fmtHours(h.hours)} at the agreed rate, incl. GST',
                              style: T.body(16, color: Hms.slate)),
                        ),
                        const SizedBox(width: 12),
                        Flexible(child: Money(h.amount, size: 40)),
                      ],
                    ),
                  if (h.questions.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    for (final q in h.questions)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: HmsCard(
                          padding: const EdgeInsets.all(14),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(Icons.chat_bubble_outline_rounded,
                                  size: 18, color: Hms.clarifyFg),
                              const SizedBox(width: 10),
                              Expanded(child: Text(q, style: T.body(15))),
                            ],
                          ),
                        ),
                      ),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 8, 22, 16),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                child: h.status == HoldStatus.awaiting
                    ? Column(
                        key: const ValueKey('actions'),
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          HmsButton(
                            clarify
                                ? 'Yes, it’s extra'
                                : 'Approve ${inr(h.amount)}',
                            kind: BtnKind.ink,
                            onPressed: () {
                              s.approve(h.id);
                              showHmsSnack(context,
                                  'Approved and saved to the Proof Pack.');
                            },
                          ),
                          const SizedBox(height: 12),
                          HmsButton(
                            'Ask a question',
                            kind: BtnKind.outline,
                            onPressed: () => _ask(context, h),
                          ),
                          TextButton(
                            onPressed: () {
                              s.decline(h.id);
                              showHmsSnack(context,
                                  'Declined. The team won’t start this work.',
                                  icon: Icons.block_rounded);
                            },
                            child: Text('Decline',
                                style: T.body(14,
                                    color: Hms.slate, weight: FontWeight.w600)),
                          ),
                          Text(
                            'Your approval is time-stamped and saved to this contract’s Proof Pack.',
                            textAlign: TextAlign.center,
                            style: T.body(13, color: Hms.slate),
                          ),
                        ],
                      )
                    : _Decided(hold: h),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _ask(BuildContext context, Hold h) {
    final controller = TextEditingController();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
            20, 0, 20, MediaQuery.viewInsetsOf(ctx).bottom + 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Ask a question', style: T.display(22)),
            const SizedBox(height: 4),
            Text('The team replies here. Nothing starts until you approve.',
                style: T.body(14, color: Hms.slate)),
            const SizedBox(height: 14),
            TextField(
              controller: controller,
              autofocus: true,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(
                  hintText: 'e.g. Can it be done in 12 hours instead?'),
            ),
            const SizedBox(height: 14),
            HmsButton('Send', kind: BtnKind.ink, onPressed: () {
              final q = controller.text.trim();
              if (q.isEmpty) return;
              AppScope.read(context).askQuestion(h.id, q);
              Navigator.pop(ctx);
            }),
          ],
        ),
      ),
    ).whenComplete(controller.dispose);
  }
}

class _Decided extends StatelessWidget {
  const _Decided({required this.hold});
  final Hold hold;

  @override
  Widget build(BuildContext context) {
    final ok = hold.status == HoldStatus.approved;
    return Container(
      key: const ValueKey('decided'),
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: ok ? Hms.coveredBg : Hms.doneBg,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          Icon(ok ? Icons.check_circle_rounded : Icons.block_rounded,
              color: ok ? Hms.coveredFg : Hms.slate, size: 28),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(ok ? 'Approved' : 'Declined',
                    style: T.display(20, color: ok ? Hms.coveredFg : Hms.ink)),
                Text(
                  '${fmtDay(hold.decidedAt ?? DateTime.now())} · saved to the Proof Pack',
                  style: T.body(14, color: Hms.slate),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
