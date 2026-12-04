import 'package:flutter/material.dart';

import '../data/app_state.dart';
import '../models/models.dart';
import '../theme/colors.dart';
import '../theme/theme.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import '../widgets/tab_header.dart';
import 'new_room/new_room_screen.dart';
import 'workspace/workspace_screen.dart';
import 'workspace/workspace_widgets.dart';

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
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'chats-tab',
        backgroundColor: Hms.orange,
        foregroundColor: Hms.ink,
        onPressed: () => Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const NewRoomScreen())),
        icon: const Icon(Icons.add_rounded),
        label: const Text('New contract room'),
      ),
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: TabHeader(
              title: 'Chats',
              bottom: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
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
          if (groups.isEmpty)
            SliverToBoxAdapter(
              child: _EmptyChats(searching: q.isNotEmpty),
            ),
          SliverList.separated(
            itemCount: groups.length,
            separatorBuilder: (_, __) =>
                const Divider(height: 1, indent: 82, color: Hms.line),
            itemBuilder: (context, i) => _GroupTile(groups[i]),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 110)),
        ],
      ),
    );
  }
}

/// Shown when there are no rooms, or the search matches none.
class _EmptyChats extends StatelessWidget {
  const _EmptyChats({required this.searching});
  final bool searching;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(28, 48, 28, 0),
        child: Column(
          children: [
            Icon(searching ? Icons.search_off_rounded : Icons.forum_outlined,
                size: 44, color: Hms.muted),
            const SizedBox(height: 12),
            Text(searching ? 'No rooms match' : 'No contract rooms yet',
                style: T.display(20)),
            const SizedBox(height: 6),
            Text(
              searching
                  ? 'Try a room name or a person in it.'
                  : 'Upload a contract to start a room, or join one with a code from a client.',
              textAlign: TextAlign.center,
              style: T.body(14.5, color: Hms.slate),
            ),
            if (!searching) ...[
              const SizedBox(height: 14),
              TextButton.icon(
                onPressed: () => showJoinWorkspaceDialog(context),
                icon: const Icon(Icons.vpn_key_outlined),
                label: const Text('Join with a code'),
              ),
            ],
          ],
        ),
      );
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
