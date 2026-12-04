import 'package:flutter/material.dart';

import '../data/app_state.dart';
import '../models/models.dart';
import '../theme/colors.dart';
import '../theme/theme.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import 'complaints_screen.dart';
import 'notifications_screen.dart';
import 'personal_assistant_screen.dart';
import 'reminders_screen.dart';
import 'workspace/call_screen.dart';
import 'workspace/workspace_screen.dart';
import 'workspace/workspace_widgets.dart';

void openWorkspace(BuildContext context, String wid, [int tab = 0]) =>
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => WorkspaceScreen(workspaceId: wid, initialTab: tab),
    ));

/// What matters across all your workspaces, most urgent first.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final actions = s.pendingActions;
    final approvals = s.myPendingApprovals;
    final unread = s.workspacesWithUnread;
    final deadlines = s.upcomingDeadlines;
    final alerts = s.aiAlerts;
    final meetings = s.recentMeetings;
    final recent = s.recentWorkspaces;
    final hour = DateTime.now().hour;
    final greet = hour < 12
        ? 'Good morning'
        : hour < 17
            ? 'Good afternoon'
            : 'Good evening';

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Container(
              color: Hms.ink,
              padding: EdgeInsets.fromLTRB(
                  20, MediaQuery.paddingOf(context).top + 18, 20, 22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(s.org.name.toUpperCase(),
                            style: T.eyebrow(color: Hms.orange)),
                      ),
                      Text(fmtDay(DateTime.now(), withTime: false),
                          style: T.body(13, color: Hms.mist)),
                      const SizedBox(width: 4),
                      IconButton(
                        tooltip: 'Notifications',
                        icon: Badge(
                          isLabelVisible: s.unreadNotifications > 0,
                          label: Text('${s.unreadNotifications}'),
                          backgroundColor: Hms.orange,
                          textColor: Hms.ink,
                          child: const Icon(Icons.notifications_none_rounded,
                              color: Hms.paper),
                        ),
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute(
                              builder: (_) => const NotificationsScreen()),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text('$greet, ${s.profile.name.split(' ').first}',
                      style: T.display(28, color: Hms.paper)),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      _Stat('Unread', '${s.totalUnread}'),
                      _Stat('Approvals', '${approvals.length}'),
                      _Stat('Due soon', '${deadlines.length}'),
                      _Stat('AI alerts', '${alerts.length}'),
                    ],
                  ),
                  const SizedBox(height: 18),
                  const _AssistantEntry(),
                ],
              ),
            ),
          ),
          if (s.myWorkspaces.isEmpty)
            const SliverToBoxAdapter(child: _NoWorkspaces())
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
              sliver: SliverList.list(
                children: [
                  _Header('Recent workspaces'),
                  SizedBox(
                    height: 128,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: recent.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 10),
                      itemBuilder: (_, i) => _WorkspaceCard(recent[i]),
                    ),
                  ),
                  _Header('Needs your action',
                      count: actions.length,
                      link: s.openComplaints.isEmpty
                          ? null
                          : (
                              'Complaints',
                              () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                      builder: (_) => const ComplaintsScreen()))
                            )),
                  if (actions.isEmpty)
                    const _Nothing('Nothing needs you right now.')
                  else
                    for (final a in actions.take(5)) _ItemTile(a),
                  _Header('Pending approvals', count: approvals.length),
                  if (approvals.isEmpty)
                    const _Nothing('No approvals waiting.')
                  else
                    for (final h in approvals.take(3))
                      _ItemTile(HomeItem(
                        icon: Icons.back_hand_rounded,
                        title: h.request,
                        subtitle:
                            '${s.workspaceOfContract(h.contractId)?.name ?? ''} · ${h.amount > 0 ? inr(h.amount) : 'needs an answer'} · ${daysAgo(h.createdAt)}',
                        workspaceId: s.workspaceOfContract(h.contractId)?.id,
                        tab: WorkspaceTabs.approvals,
                      )),
                  _Header('Unread messages', count: s.totalUnread),
                  if (unread.isEmpty)
                    const _Nothing('You are all caught up.')
                  else
                    for (final w in unread)
                      _ItemTile(
                        HomeItem(
                          icon: Icons.chat_bubble_outline_rounded,
                          title: w.name,
                          subtitle: () {
                            final m = s.lastMessageFor(w.id)!;
                            return m.sender == Sender.me
                                ? 'You: ${m.text}'
                                : '${m.name.split(' ').first}: ${m.text}';
                          }(),
                          workspaceId: w.id,
                          tab: WorkspaceTabs.chat,
                        ),
                        badge: s.unreadFor(w.id),
                      ),
                  _Header('Upcoming deadlines', count: deadlines.length, link: (
                    'All reminders',
                    () => Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => const RemindersScreen()))
                  )),
                  if (deadlines.isEmpty)
                    const _Nothing('Nothing due in the next two weeks.')
                  else
                    for (final d in deadlines.take(5))
                      _ItemTile(d, dated: true),
                  _Header('AI alerts', count: alerts.length),
                  if (alerts.isEmpty)
                    const _Nothing('The Group Managers have nothing to flag.')
                  else
                    for (final (w, a) in alerts.take(4)) _AlertTile(w, a),
                  _Header('Meetings'),
                  if (meetings.isEmpty)
                    const _Nothing('No meetings yet.')
                  else
                    for (final m in meetings) _MeetingTile(m),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value);
  final String label, value;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Semantics(
          label: '$value $label',
          excludeSemantics: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(value, style: T.display(24, color: Hms.paper)),
              Text(label, style: T.body(12, color: Hms.mist)),
            ],
          ),
        ),
      );
}

class _AssistantEntry extends StatelessWidget {
  const _AssistantEntry();

  @override
  Widget build(BuildContext context) {
    void open([String? q]) => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => PersonalAssistantScreen(initialQuestion: q),
        ));
    return Material(
      color: Hms.ink2,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: open,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const CircleAvatar(
                    radius: 16,
                    backgroundColor: Hms.clarifyBg,
                    child: Icon(Icons.auto_awesome_rounded,
                        size: 18, color: Hms.clarifyFg),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Personal Assistant',
                            style: T.body(15,
                                color: Hms.paper, weight: FontWeight.w700)),
                        Text('Private to you · across your workspaces',
                            style: T.body(12, color: Hms.mist)),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded, color: Hms.mist),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final q in const [
                    'What is due this week?',
                    'What is waiting for approval?',
                  ])
                    ActionChip(
                      label: Text(q),
                      labelStyle: T.body(12.5, color: Hms.paper),
                      backgroundColor: Hms.ink3,
                      side: BorderSide.none,
                      onPressed: () => open(q),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.title, {this.count, this.link});
  final String title;
  final int? count;
  final (String, VoidCallback)? link;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 22, 4, 8),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  count == null || count == 0 ? title : '$title · $count',
                  style: T.display(17),
                ),
              ),
            ),
            if (link != null)
              TextButton(onPressed: link!.$2, child: Text(link!.$1)),
          ],
        ),
      );
}

class _Nothing extends StatelessWidget {
  const _Nothing(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 2, 4, 6),
        child: Text(text, style: T.body(14, color: Hms.muted)),
      );
}

class _ItemTile extends StatelessWidget {
  const _ItemTile(this.item, {this.badge = 0, this.dated = false});
  final HomeItem item;
  final int badge;
  final bool dated;

  @override
  Widget build(BuildContext context) {
    final late = dated && item.at != null && item.at!.isBefore(DateTime.now());
    return Card(
      elevation: 0,
      color: Hms.card,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Hms.line),
      ),
      child: ListTile(
        onTap: item.workspaceId == null
            ? null
            : () => openWorkspace(context, item.workspaceId!, item.tab),
        leading: Icon(item.icon, color: Hms.ember),
        title: Text(item.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: T.body(14.5, weight: FontWeight.w600)),
        subtitle: Text(item.subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: T.body(12.5, color: Hms.muted)),
        trailing: badge > 0
            ? Badge(
                label: Text('$badge'),
                backgroundColor: Hms.orange,
                textColor: Hms.ink,
              )
            : dated && item.at != null
                ? Text(
                    late ? 'Late' : fmtDay(item.at!, withTime: false),
                    style: T.body(12.5,
                        weight: FontWeight.w700,
                        color: late ? Hms.ember : Hms.slate),
                  )
                : const Icon(Icons.chevron_right_rounded, color: Hms.muted),
      ),
    );
  }
}

class _AlertTile extends StatelessWidget {
  const _AlertTile(this.workspace, this.alert);
  final Workspace workspace;
  final AiSuggestion alert;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: HmsCard(
          padding: const EdgeInsets.all(14),
          onTap: () => openWorkspace(context, workspace.id, WorkspaceTabs.ai),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Flexible(child: AiLabel()),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text('· ${workspace.name}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: T.body(12, color: Hms.muted)),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(alert.title, style: T.body(14.5, weight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text(alert.evidence,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: T.body(12.5, color: Hms.slate)),
            ],
          ),
        ),
      );
}

class _MeetingTile extends StatelessWidget {
  const _MeetingTile(this.m);
  final Meeting m;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final w = s.ws(m.workspaceId);
    return Card(
      elevation: 0,
      color: Hms.card,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: m.upcoming ? Hms.orange : Hms.line),
      ),
      child: ListTile(
        onTap: () => openWorkspace(context, w.id, WorkspaceTabs.meetings),
        leading: Icon(m.video ? Icons.videocam_outlined : Icons.call_outlined,
            color: m.upcoming ? Hms.ember : Hms.slate),
        title: Text(m.title, style: T.body(14.5, weight: FontWeight.w600)),
        subtitle: Text(
          '${w.name} · ${fmtDay(m.at)}${m.summary != null ? ' · AI summary' : ''}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: T.body(12.5, color: Hms.muted),
        ),
        trailing: m.upcoming
            ? FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: Hms.orange, foregroundColor: Hms.ink),
                onPressed: () => openCall(context, w.id, video: m.video),
                child: const Text('Join'),
              )
            : null,
      ),
    );
  }
}

class _WorkspaceCard extends StatelessWidget {
  const _WorkspaceCard(this.w);
  final Workspace w;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final contracts = w.contractIds.length;
    return SizedBox(
      width: 220,
      child: HmsCard(
        padding: const EdgeInsets.all(12),
        onTap: () => openWorkspace(context, w.id),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                InitialTile(w.initial, color: w.accent ?? Hms.paper, size: 32),
                const Spacer(),
                if (s.unreadFor(w.id) > 0)
                  Badge(
                    label: Text('${s.unreadFor(w.id)}'),
                    backgroundColor: Hms.orange,
                    textColor: Hms.ink,
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(w.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: T.body(14, weight: FontWeight.w700)),
            Text(
              '${w.organizations.length} orgs · $contracts contract${contracts == 1 ? '' : 's'}',
              style: T.body(12, color: Hms.muted),
            ),
          ],
        ),
      ),
    );
  }
}

class _NoWorkspaces extends StatefulWidget {
  const _NoWorkspaces();

  @override
  State<_NoWorkspaces> createState() => _NoWorkspacesState();
}

class _NoWorkspacesState extends State<_NoWorkspaces> {
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 36, 20, 40),
      child: Column(
        children: [
          const Icon(Icons.workspaces_outline, size: 48, color: Hms.mist),
          const SizedBox(height: 12),
          Text('No workspaces yet', style: T.display(20)),
          const SizedBox(height: 6),
          Text(
            'Join one with an invite code from a client or partner. Your activity will show up here.',
            textAlign: TextAlign.center,
            style: T.body(14, color: Hms.slate),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            style: FilledButton.styleFrom(
                backgroundColor: Hms.orange, foregroundColor: Hms.ink),
            icon: const Icon(Icons.group_add_outlined),
            label: const Text('Join a workspace'),
            onPressed: () => showJoinWorkspaceDialog(context),
          ),
        ],
      ),
    );
  }
}
