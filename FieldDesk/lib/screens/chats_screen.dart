import 'package:flutter/material.dart';

import '../data/app_state.dart';
import '../models/models.dart';
import '../theme/colors.dart';
import '../theme/theme.dart';
import '../utils/format.dart';
import '../widgets/brand.dart';
import '../widgets/common.dart';
import 'workspace/workspace_screen.dart';

/// One group chat per workspace, latest conversation first.
class ChatsScreen extends StatefulWidget {
  const ChatsScreen({super.key});

  @override
  State<ChatsScreen> createState() => _ChatsScreenState();
}

class _ChatsScreenState extends State<ChatsScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final q = _query.toLowerCase();
    final groups = s.chatOrder
        .where((w) =>
            q.isEmpty ||
            w.name.toLowerCase().contains(q) ||
            w.participants.any((p) => p.name.toLowerCase().contains(q)))
        .toList();

    return Scaffold(
      backgroundColor: Hms.card,
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Container(
              color: Hms.ink,
              padding: EdgeInsets.fromLTRB(
                  20, MediaQuery.paddingOf(context).top + 16, 20, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const HmsLogo(size: 30, onDark: true),
                      const SizedBox(width: 10),
                      const Wordmark(size: 18, onDark: true),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(s.org.name,
                            textAlign: TextAlign.right,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: T.body(13, color: Hms.mist)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Text('Chats', style: T.display(32, color: Hms.paper)),
                  const SizedBox(height: 14),
                  TextField(
                    onChanged: (v) => setState(() => _query = v),
                    style: T.body(15, color: Hms.paper),
                    cursorColor: Hms.orange,
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: Hms.ink2,
                      hintText: 'Search groups',
                      hintStyle: T.body(15, color: Hms.mist),
                      prefixIcon: const Icon(Icons.search_rounded,
                          color: Hms.mist, size: 20),
                      contentPadding: const EdgeInsets.symmetric(vertical: 12),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverList.separated(
            itemCount: groups.length,
            separatorBuilder: (_, __) =>
                const Divider(height: 1, indent: 82, color: Hms.line),
            itemBuilder: (context, i) => _GroupTile(groups[i]),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 40)),
        ],
      ),
    );
  }
}

class _GroupTile extends StatelessWidget {
  const _GroupTile(this.workspace);
  final Workspace workspace;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final last = s.lastMessageFor(workspace.id);
    final unread = s.unreadFor(workspace.id);
    final openHolds = s.openHoldsIn(workspace.id).length;

    final preview = last == null
        ? 'No messages yet'
        : switch (last.sender) {
            Sender.me => 'You: ${last.text}',
            Sender.system => last.text,
            _ => '${last.name.split(' ').first}: ${last.text}',
          };

    return InkWell(
      onTap: () => Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => WorkspaceScreen(workspaceId: workspace.id),
      )),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
        child: Row(
          children: [
            InitialTile(workspace.initial,
                color: workspace.accent ?? Hms.paper, size: 48),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          workspace.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: T.body(16, weight: FontWeight.w600),
                        ),
                      ),
                      if (last != null)
                        Text(
                          _stamp(last.at),
                          style: T.body(12,
                              color: unread > 0 ? Hms.ember : Hms.muted,
                              weight: unread > 0
                                  ? FontWeight.w700
                                  : FontWeight.w400),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      if (last?.sender == Sender.me) ...[
                        const Icon(Icons.done_all_rounded,
                            size: 16, color: Hms.coveredFg),
                        const SizedBox(width: 4),
                      ],
                      Expanded(
                        child: Text(
                          last?.sender == Sender.me ? last!.text : preview,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: T.body(14, color: Hms.slate),
                        ),
                      ),
                      if (openHolds > 0) ...[
                        const SizedBox(width: 8),
                        Tooltip(
                          message: '$openHolds waiting for approval',
                          child: const Icon(Icons.back_hand_rounded,
                              size: 16, color: Hms.ember),
                        ),
                      ],
                      if (unread > 0) ...[
                        const SizedBox(width: 8),
                        Container(
                          constraints: const BoxConstraints(minWidth: 22),
                          height: 22,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: Hms.orange,
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: Text('$unread',
                              style: T.body(12,
                                  weight: FontWeight.w700, height: 1)),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "11:20" today, otherwise "Yesterday" / "Nov 28".
String _stamp(DateTime d) {
  final day = fmtDay(d, withTime: false);
  return day == 'Today' ? hm(d) : day;
}
