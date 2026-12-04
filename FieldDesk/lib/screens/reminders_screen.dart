import 'package:flutter/material.dart';

import '../data/app_state.dart';
import '../models/models.dart';
import '../theme/colors.dart';
import '../theme/theme.dart';
import '../utils/format.dart';
import '../widgets/common.dart';

class RemindersScreen extends StatelessWidget {
  const RemindersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final todos = <(Contract, TodoItem)>[
      for (final c in s.contracts)
        for (final t in c.todos) (c, t),
    ]..sort((a, b) => a.$2.due.compareTo(b.$2.due));
    final reminders = <(Contract, Reminder)>[
      for (final c in s.contracts)
        for (final r in c.reminders) (c, r),
    ]..sort((a, b) => a.$2.at.compareTo(b.$2.at));

    return Scaffold(
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          const PageHeader(eyebrow: 'Every promise', title: 'Reminders'),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: HmsCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text('To do', style: T.display(22)),
                      const Spacer(),
                      Text('${todos.where((t) => !t.$2.done).length} open',
                          style: T.body(14, color: Hms.slate)),
                    ],
                  ),
                  const SizedBox(height: 6),
                  for (final (c, t) in todos)
                    InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => s.toggleTodo(t),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          children: [
                            Checkbox(
                                value: t.done,
                                onChanged: (_) => s.toggleTodo(t)),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    t.title,
                                    style: T
                                        .body(15,
                                            weight: FontWeight.w600,
                                            color: t.done ? Hms.muted : Hms.ink)
                                        .copyWith(
                                            decoration: t.done
                                                ? TextDecoration.lineThrough
                                                : null),
                                  ),
                                  Text('${c.name} · due ${fmtDate(t.due)}',
                                      style: T.body(13, color: Hms.slate)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: HmsCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Coming up', style: T.display(22)),
                  const SizedBox(height: 10),
                  for (final (c, r) in reminders)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          Container(
                            width: 52,
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            decoration: BoxDecoration(
                              color: Hms.paper,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: Hms.line),
                            ),
                            child: Column(
                              children: [
                                Text(
                                    fmtDate(r.at)
                                        .split(' ')
                                        .first
                                        .toUpperCase(),
                                    style: T.eyebrow(size: 10)),
                                Text('${r.at.day}', style: T.display(20)),
                              ],
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(r.title,
                                    style: T.body(15, weight: FontWeight.w600)),
                                Text(c.name,
                                    style: T.body(13, color: Hms.slate)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 32),
        ],
      ),
    );
  }
}
