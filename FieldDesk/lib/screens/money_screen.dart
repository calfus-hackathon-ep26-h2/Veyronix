import 'package:flutter/material.dart';

import '../data/app_state.dart';
import '../models/models.dart';
import '../theme/colors.dart';
import '../theme/theme.dart';
import '../utils/format.dart';
import '../widgets/common.dart';

class MoneyScreen extends StatelessWidget {
  const MoneyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final received = s.receivedFor(null);
    final billed = s.billedFor(null);
    final overdue = s.invoices.where((i) => i.status == InvoiceStatus.overdue);
    final due = s.invoices.where((i) => i.status == InvoiceStatus.due);
    final sorted = [...s.invoices]..sort((a, b) {
        int rank(Invoice i) => switch (i.status) {
              InvoiceStatus.overdue => 0,
              InvoiceStatus.due => 1,
              InvoiceStatus.paid => 2,
            };
        final r = rank(a).compareTo(rank(b));
        return r != 0 ? r : b.due.compareTo(a.due);
      });

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          const SliverToBoxAdapter(
            child:
                PageHeader(eyebrow: 'Every penny', title: 'Bills & payments'),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            sliver: SliverToBoxAdapter(
              child: HmsCard(
                dark: true,
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Received', style: T.body(14, color: Hms.fog)),
                    const SizedBox(height: 4),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(inrShort(received),
                              style: T.display(42, color: Hms.paper)),
                          const SizedBox(width: 8),
                          Text('of ${inrShort(billed)} billed',
                              style: T.body(15, color: Hms.fog)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: billed == 0 ? 0 : received / billed,
                        minHeight: 10,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Expanded(
                          child: _MiniStat(
                            label: 'Overdue',
                            value: inr(
                                overdue.fold<int>(0, (a, i) => a + i.amount)),
                            color: Hms.orange,
                          ),
                        ),
                        Expanded(
                          child: _MiniStat(
                            label: 'Due soon',
                            value:
                                inr(due.fold<int>(0, (a, i) => a + i.amount)),
                            color: Hms.paper,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 8),
            sliver: SliverToBoxAdapter(
              child:
                  Eyebrow('Invoices · ${s.invoices.length}', color: Hms.slate),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 40),
            sliver: SliverList.separated(
              itemCount: sorted.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (context, i) => _InvoiceCard(invoice: sorted[i]),
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat(
      {required this.label, required this.value, required this.color});
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: T.body(13, color: Hms.mist)),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(value, style: T.display(22, color: color)),
          ),
        ],
      );
}

class _InvoiceCard extends StatelessWidget {
  const _InvoiceCard({required this.invoice});
  final Invoice invoice;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final c = s.contract(invoice.contractId);
    final i = invoice;
    final (bg, fg, label) = switch (i.status) {
      InvoiceStatus.paid => (Hms.coveredBg, Hms.coveredFg, 'Paid'),
      InvoiceStatus.due => (Hms.doneBg, Hms.ink, 'Due ${fmtDate(i.due)}'),
      InvoiceStatus.overdue => (
          Hms.additionalBg,
          Hms.additionalFg,
          '${daysAgo(i.due)} overdue'
        ),
    };

    return HmsCard(
      accent: i.status == InvoiceStatus.overdue,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Pill(label, bg: bg, fg: fg),
              const Spacer(),
              Text(i.id,
                  style: T.body(13, color: Hms.slate, weight: FontWeight.w600)),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(i.label, style: T.body(16, weight: FontWeight.w600)),
                    Text(c.name, style: T.body(14, color: Hms.slate)),
                  ],
                ),
              ),
              Money(i.amount, size: 24),
            ],
          ),
          if (i.status == InvoiceStatus.overdue) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: HmsButton(
                    i.remindersSent >= 3
                        ? 'All 3 reminders sent'
                        : 'Send reminder ${i.remindersSent + 1} of 3',
                    height: 46,
                    fontSize: 15,
                    kind: BtnKind.ink,
                    icon: Icons.send_rounded,
                    onPressed: i.remindersSent >= 3
                        ? null
                        : () {
                            s.sendReminder(i);
                            showHmsSnack(context,
                                'Reminder ${i.remindersSent} of 3 sent on WhatsApp and email.');
                          },
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 120,
                  child: HmsButton('Mark paid',
                      height: 46,
                      fontSize: 15,
                      kind: BtnKind.outline,
                      onPressed: () => s.markPaid(i)),
                ),
              ],
            ),
          ] else if (i.status == InvoiceStatus.due) ...[
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => s.markPaid(i),
                icon: const Icon(Icons.check_rounded, size: 18, color: Hms.ink),
                label: Text('Mark paid',
                    style: T.body(14, weight: FontWeight.w600)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
