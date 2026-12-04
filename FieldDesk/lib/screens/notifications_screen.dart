import 'package:flutter/material.dart';

import '../data/app_state.dart';
import '../models/models.dart';
import '../theme/colors.dart';
import '../theme/theme.dart';
import '../utils/format.dart';
import 'workspace/workspace_screen.dart';

/// In-app notifications: approvals asked of you, tasks assigned to you,
/// comments, messages while you were elsewhere, meetings about to start.
///
/// All / Unread filter chips match the prototype's notifications sheet.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  bool _unreadOnly = false;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final ids = s.myWorkspaces.map((w) => w.id).toSet();
    final all = s.notifications
        .where((n) => n.workspaceId == null || ids.contains(n.workspaceId))
        .toList();
    final unread = all.where((n) => !n.read).length;
    final list = _unreadOnly ? all.where((n) => !n.read).toList() : all;
    return Scaffold(
      backgroundColor: Hms.paper,
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: [
          if (unread > 0)
            TextButton(
              onPressed: s.markNotificationsRead,
              child: const Text('Mark all read'),
            ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Row(
              children: [
                ChoiceChip(
                  label: Text('All · ${all.length}'),
                  selected: !_unreadOnly,
                  onSelected: (_) => setState(() => _unreadOnly = false),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: Text('Unread · $unread'),
                  selected: _unreadOnly,
                  onSelected: (_) => setState(() => _unreadOnly = true),
                ),
              ],
            ),
          ),
          Expanded(
            child: list.isEmpty
                ? Center(
                    child: Text(
                        _unreadOnly ? 'You are all caught up.' : 'Nothing new.',
                        style: T.body(14, color: Hms.muted)))
                : ListView.separated(
                    padding: const EdgeInsets.only(bottom: 8),
                    itemCount: list.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, i) => _Tile(list[i]),
                  ),
          ),
        ],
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
          style:
              T.body(14.5, weight: n.read ? FontWeight.w500 : FontWeight.w700)),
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
