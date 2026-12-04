import 'package:flutter/material.dart';

import '../data/app_state.dart';
import '../models/models.dart';
import '../theme/colors.dart';
import '../theme/theme.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import '../widgets/tab_header.dart';
import 'client_approval_screen.dart';
import 'new_hold_screen.dart';

class HoldsScreen extends StatefulWidget {
  const HoldsScreen({super.key});

  @override
  State<HoldsScreen> createState() => _HoldsScreenState();
}

class _HoldsScreenState extends State<HoldsScreen> {
  String _filter = 'Waiting';

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final holds = s.holds.where((h) {
      return switch (_filter) {
        'Waiting' => h.status == HoldStatus.awaiting,
        'Approved' => h.status == HoldStatus.approved,
        'Declined' => h.status == HoldStatus.declined,
        _ => true,
      };
    }).toList();

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: TabHeader(
              title: 'Holds',
              actions: [
                HeaderIconButton(
                  icon: Icons.add_rounded,
                  tooltip: 'New hold',
                  onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const NewHoldScreen())),
                ),
              ],
            ),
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
                    const Eyebrow('Waiting on approval', color: Hms.orange),
                    const SizedBox(height: 6),
                    Money(s.awaitingAmount, size: 40, color: Hms.paper),
                    const SizedBox(height: 4),
                    Text(
                      '${s.openHolds.length} open holds · then pick up the wrench',
                      style: T.body(14, color: Hms.fog),
                    ),
                  ],
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: 18),
              child: FilterChips(
                options: const ['Waiting', 'Approved', 'Declined', 'All'],
                selected: _filter,
                onSelected: (v) => setState(() => _filter = v),
              ),
            ),
          ),
          if (holds.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(40),
                child: Column(
                  children: [
                    const Icon(Icons.back_hand_outlined,
                        size: 40, color: Hms.mist),
                    const SizedBox(height: 10),
                    Text('No holds here.', style: T.body(15, color: Hms.slate)),
                  ],
                ),
              ),
            ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
            sliver: SliverList.separated(
              itemCount: holds.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (context, i) => HoldCard(hold: holds[i]),
            ),
          ),
        ],
      ),
    );
  }
}

class HoldCard extends StatelessWidget {
  const HoldCard({super.key, required this.hold});
  final Hold hold;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final c = s.contract(hold.contractId);
    final status = switch (hold.status) {
      HoldStatus.awaiting => 'Waiting on client',
      HoldStatus.approved =>
        'Approved ${fmtDay(hold.decidedAt ?? hold.createdAt, withTime: false)}',
      HoldStatus.declined => 'Declined',
    };

    return HmsCard(
      accent: hold.status == HoldStatus.awaiting &&
          hold.verdict == Verdict.additional,
      onTap: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) =>
              ClientApprovalScreen(holdId: hold.id, preview: true))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FittedBox(
                      fit: BoxFit.scaleDown, child: VerdictBadge(hold.verdict)),
                ),
              ),
              const SizedBox(width: 8),
              Text(fmtDay(hold.createdAt), style: T.body(13, color: Hms.slate)),
            ],
          ),
          const SizedBox(height: 12),
          Text(hold.request, style: T.display(19, height: 1.2)),
          const SizedBox(height: 4),
          Text(c.name, style: T.body(14, color: Hms.slate)),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Icon(
                      hold.status == HoldStatus.awaiting
                          ? Icons.hourglass_top_rounded
                          : hold.status == HoldStatus.approved
                              ? Icons.check_circle_outline_rounded
                              : Icons.block_rounded,
                      size: 16,
                      color: Hms.slate,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(status,
                          style: T.body(14,
                              color: Hms.slate, weight: FontWeight.w500)),
                    ),
                  ],
                ),
              ),
              if (hold.amount > 0) Money(hold.amount, size: 24),
            ],
          ),
        ],
      ),
    );
  }
}
