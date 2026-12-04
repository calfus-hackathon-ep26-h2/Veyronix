import 'package:flutter/material.dart';

import '../data/app_state.dart';
import '../models/models.dart';
import '../theme/colors.dart';
import '../theme/theme.dart';
import '../utils/format.dart';
import 'workspace/workspace_screen.dart';

/// In-app notifications: approvals asked of you, tasks assigned to you,
/// comments, messages while you were elsewhere, meetings about to start.
class NotificationsScreen extends StatelessWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final ids = s.myWorkspaces.map((w) => w.id).toSet();
    final list = s.notifications
        .where((n) => n.workspaceId == null || ids.contains(n.workspaceId))
        .toList();
    return Scaffold(
      backgroundColor: Hms.paper,
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: [
          if (list.any((n) => !n.read))
            TextButton(
              onPressed: s.markNotificationsRead,
              child: const Text('Mark all read'),
            ),
        ],
      ),
      body: list.isEmpty
          ? Center(
              child: Text('Nothing new.', style: T.body(14, color: Hms.muted)))
          : ListView.separated(
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: list.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (_, i) => _Tile(list[i]),
            ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile(this.n);
  final AppNotification n;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.read(context);
    return ListTile(
      tileColor: n.read ? null : Hms.additionalBg.withValues(alpha: 0.35),
      leading: CircleAvatar(
        backgroundColor: n.read ? Hms.doneBg : Hms.orange,
        child: Icon(n.icon, color: Hms.ink, size: 20),
      ),
      title: Text(n.title,
          style: T.body(14.5,
              weight: n.read ? FontWeight.w500 : FontWeight.w700)),
      subtitle: Text('${n.body}\n${fmtDay(n.at)}',
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: T.body(12.5, color: Hms.slate)),
      isThreeLine: true,
      onTap: () {
        s.readNotification(n);
        final wid = n.workspaceId;
        if (wid == null) return;
        Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => WorkspaceScreen(workspaceId: wid, initialTab: n.tab),
        ));
      },
    );
  }
}
