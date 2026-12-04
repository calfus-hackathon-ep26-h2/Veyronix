import 'package:flutter/material.dart';

import '../../data/app_state.dart';
import '../../models/models.dart';
import '../../theme/colors.dart';
import '../../theme/theme.dart';
import '../../widgets/common.dart';
import '../group_chat_screen.dart';
import '../new_hold_screen.dart';
import 'call_screen.dart';
import 'contract_screens.dart';
import 'evidence.dart';
import 'meeting_screens.dart';
import 'work_screens.dart';
import 'workspace_tabs.dart';

/// A workspace: the shared space of two or more organizations working
/// under one or more contracts. Opens on [initialTab] (see [WorkspaceTabs]).
class WorkspaceScreen extends StatefulWidget {
  const WorkspaceScreen(
      {super.key,
      required this.workspaceId,
      this.initialTab = WorkspaceTabs.chat,
      this.focusMessageId});
  final String workspaceId;
  final int initialTab;

  /// Scrolls the chat to this message and highlights it.
  final String? focusMessageId;

  @override
  State<WorkspaceScreen> createState() => _WorkspaceScreenState();
}

class _WorkspaceScreenState extends State<WorkspaceScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(
    length: WorkspaceTabs.count,
    vsync: this,
    initialIndex: widget.initialTab,
  )..addListener(_trackViewing);
  late final _focus = ValueNotifier<String?>(widget.focusMessageId);
  AppState? _state;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _state = AppScope.read(context);
    _trackViewing();
  }

  /// Tells the app which chat is on screen, so new messages there count as
  /// read and do not notify.
  void _trackViewing() {
    final s = _state;
    if (s == null) return;
    if (_tabs.index == WorkspaceTabs.chat) {
      s.viewing = widget.workspaceId;
    } else if (s.viewing == widget.workspaceId) {
      s.viewing = null;
    }
  }

  @override
  void dispose() {
    if (_state?.viewing == widget.workspaceId) _state?.viewing = null;
    _tabs.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _go(int tab) => _tabs.animateTo(tab);

  void _focusMessage(String id) {
    _go(WorkspaceTabs.chat);
    _focus.value = id;
  }

  void _call(bool video) => openCall(context, widget.workspaceId, video: video);

  Tab _tab(String label, [int count = 0]) => Tab(
        child: Semantics(
          label: count > 0 ? '$label, $count' : label,
          excludeSemantics: true,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label),
              if (count > 0) ...[
                const SizedBox(width: 6),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: Hms.orange,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Text('$count',
                      style: T.body(11, weight: FontWeight.w700, height: 1.3)),
                ),
              ],
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final w = s.ws(widget.workspaceId);
    final id = w.id;
    final openTasks = s.tasksFor(id).where((t) => !t.done).length;
    final overdue =
        s.invoicesIn(id).where((i) => i.status == InvoiceStatus.overdue).length;
    final upcoming = s.meetingsFor(id).where((m) => m.upcoming).length;
    final live = s.activeCalls[id];

    return WorkspaceNav(
      workspaceId: id,
      openTab: _go,
      focusMessage: _focusMessage,
      child: Scaffold(
        backgroundColor: Hms.paper,
        appBar: AppBar(
          backgroundColor: Hms.ink,
          foregroundColor: Hms.paper,
          titleSpacing: 0,
          title: InkWell(
            onTap: () => _go(WorkspaceTabs.overview),
            child: Row(
              children: [
                InitialTile(w.initial, color: w.accent ?? Hms.paper, size: 38),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(w.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: T.body(16,
                              color: Hms.paper, weight: FontWeight.w600)),
                      Text(s.membersFor(id),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: T.body(12.5, color: Hms.mist)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            if (live != null)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: ActionChip(
                  backgroundColor: Hms.orange,
                  side: BorderSide.none,
                  avatar: const Icon(Icons.fiber_manual_record,
                      size: 12, color: Hms.ink),
                  label: Text('Live',
                      style: T.body(12.5, weight: FontWeight.w800)),
                  onPressed: () => _call(live.video),
                ),
              ),
            IconButton(
              tooltip: 'Video call',
              icon: const Icon(Icons.videocam_outlined),
              onPressed: () => _call(true),
            ),
            IconButton(
              tooltip: 'Audio call',
              icon: const Icon(Icons.call_outlined),
              onPressed: () => _call(false),
            ),
            PopupMenuButton<String>(
              tooltip: 'More',
              iconColor: Hms.paper,
              onSelected: (v) {
                if (v == 'hold') {
                  Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) =>
                        NewHoldScreen(contractId: s.primaryContract(id).id),
                  ));
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'hold',
                  child: ListTile(
                    leading: Icon(Icons.back_hand_rounded, color: Hms.ember),
                    title: Text('Hold it: submit for approval'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ],
            ),
          ],
          bottom: TabBar(
            controller: _tabs,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            indicatorColor: Hms.orange,
            indicatorWeight: 3,
            labelColor: Hms.paper,
            unselectedLabelColor: Hms.mist,
            labelStyle: T.body(14, weight: FontWeight.w700),
            unselectedLabelStyle: T.body(14, weight: FontWeight.w600),
            dividerColor: Colors.transparent,
            tabs: [
              _tab('Overview'),
              _tab('Chat', s.unreadFor(id)),
              _tab('Contracts',
                  w.contractIds.length > 1 ? w.contractIds.length : 0),
              _tab('Files'),
              _tab('Meetings', upcoming),
              _tab('Tasks', openTasks),
              _tab('Approvals', s.openHoldsIn(id).length),
              _tab('Invoices', overdue),
              _tab('Activity'),
              _tab('AI', s.suggestionsFor(id).length),
            ],
          ),
        ),
        body: TabBarView(
          controller: _tabs,
          // Swiping would fight with horizontal gestures in chat and lists.
          physics: const NeverScrollableScrollPhysics(),
          children: [
            OverviewTab(workspaceId: id, onOpenTab: _go),
            ChatTab(
                workspaceId: id,
                focus: _focus,
                onOpenContract: () => _go(WorkspaceTabs.contracts)),
            ContractsTab(workspaceId: id),
            FilesTab(workspaceId: id),
            MeetingsTab(workspaceId: id),
            TasksTab(workspaceId: id),
            ApprovalsTab(workspaceId: id),
            InvoicesTab(workspaceId: id),
            ActivityTab(workspaceId: id),
            AiTab(workspaceId: id, onOpenChat: () => _go(WorkspaceTabs.chat)),
          ],
        ),
      ),
    );
  }
}
