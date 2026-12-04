import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import '../core/realtime/realtime.dart';
import '../data/app_state.dart';
import '../models/models.dart';
import '../theme/colors.dart';
import '../theme/theme.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import 'client_approval_screen.dart';
import 'workspace/contract_screens.dart';
import 'workspace/evidence.dart';
import 'workspace/workspace_widgets.dart';

/// Messages loaded per page. Older pages load as you scroll up.
const chatPageSize = 30;

/// The workspace group chat: you, your team, the other organizations and the
/// Group Manager. Client requests are checked against the contract.
class ChatTab extends StatefulWidget {
  const ChatTab({
    super.key,
    required this.workspaceId,
    this.onOpenContract,
    this.focus,
  });
  final String workspaceId;
  final VoidCallback? onOpenContract;

  /// Set to a message id to scroll to it and highlight it.
  final ValueNotifier<String?>? focus;

  @override
  State<ChatTab> createState() => _ChatTabState();
}

class _ChatTabState extends State<ChatTab> with AutomaticKeepAliveClientMixin {
  final _input = TextEditingController();
  final _items = ItemScrollController();
  final _positions = ItemPositionsListener.create();
  bool _asClient = false;
  bool _askAi = false;
  bool _showTips = false;
  int _limit = chatPageSize;
  bool _loadingMore = false;
  ChatMessage? _replyTo;
  ChatMessage? _editing;
  String? _flash;
  String? _firstUnreadId;
  int _unreadAtOpen = 0;
  Timer? _typingOff;
  bool _typingSent = false;
  List<String> _rowIds = const [];

  String get wid => widget.workspaceId;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    final s = AppScope.read(context);
    _unreadAtOpen = s.unreadFor(wid);
    if (_unreadAtOpen > 0) {
      final others = s
          .mainMessagesFor(wid)
          .where((m) => m.sender != Sender.me && m.sender != Sender.system)
          .toList();
      if (others.isNotEmpty) {
        _firstUnreadId = others[max(0, others.length - _unreadAtOpen)].id;
      }
    }
    _positions.itemPositions.addListener(_maybeLoadMore);
    widget.focus?.addListener(_onFocus);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      AppScope.read(context).markRead(wid);
      _onFocus();
    });
  }

  @override
  void dispose() {
    _typingOff?.cancel();
    widget.focus?.removeListener(_onFocus);
    _positions.itemPositions.removeListener(_maybeLoadMore);
    _input.dispose();
    super.dispose();
  }

  // ── Paging ──
  void _maybeLoadMore() {
    if (_loadingMore || !mounted) return;
    final total = AppScope.read(context).mainMessagesFor(wid).length;
    if (_limit >= total) return;
    final top =
        _positions.itemPositions.value.fold<int>(0, (a, p) => max(a, p.index));
    if (top >= _rowIds.length - 2) _loadMore();
  }

  /// In production this is GET /workspaces/{id}/messages?before=…; here the
  /// older page is already on the device, so it only waits a moment.
  Future<void> _loadMore() async {
    setState(() => _loadingMore = true);
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (!mounted) return;
    setState(() {
      _limit += chatPageSize;
      _loadingMore = false;
    });
  }

  // ── Jump to a message ──
  void _onFocus() {
    final id = widget.focus?.value;
    if (id == null || !mounted) return;
    widget.focus!.value = null;
    jumpTo(id);
  }

  void jumpTo(String id) {
    final s = AppScope.read(context);
    final m = s.messageById(id);
    if (m == null) return;
    if (m.threadId != null) {
      _openThread(m.threadId!, highlight: m.id);
      return;
    }
    final all = s.mainMessagesFor(wid);
    final idx = all.indexWhere((x) => x.id == id);
    if (idx < 0) return;
    final needed = all.length - idx + 5;
    setState(() {
      if (needed > _limit) _limit = needed;
      _flash = id;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_items.isAttached) return;
      final row = _rowIds.indexOf(id);
      if (row >= 0) {
        _items.scrollTo(
          index: _rowIds.length - 1 - row,
          duration: const Duration(milliseconds: 450),
          curve: Curves.easeOutCubic,
          alignment: 0.4,
        );
      }
    });
    Timer(const Duration(milliseconds: 2200), () {
      if (mounted && _flash == id) setState(() => _flash = null);
    });
  }

  void _openThread(String rootId, {String? highlight}) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) =>
          ThreadScreen(workspaceId: wid, rootId: rootId, highlight: highlight),
    ));
  }

  // ── Sending ──
  void _onChanged(String _) {
    final s = AppScope.read(context);
    if (!_typingSent && !_askAi && !_asClient) {
      _typingSent = true;
      s.setTyping(wid, true);
    }
    _typingOff?.cancel();
    _typingOff = Timer(const Duration(seconds: 3), _stopTyping);
  }

  void _stopTyping() {
    if (!_typingSent || !mounted) return;
    _typingSent = false;
    AppScope.read(context).setTyping(wid, false);
  }

  void _send() {
    final s = AppScope.read(context);
    final text = _input.text;
    if (text.trim().isEmpty) return;
    if (_editing != null) {
      s.editMessage(_editing!, text);
      setState(() => _editing = null);
    } else if (_askAi) {
      s.askManager(wid, text);
    } else {
      s.send(wid, text, asClient: _asClient, replyToId: _replyTo?.id);
      setState(() => _replyTo = null);
    }
    _stopTyping();
    _input.clear();
    if (_items.isAttached) {
      _items.scrollTo(index: 0, duration: const Duration(milliseconds: 250));
    }
  }

  Future<void> _attach() async {
    final file = await pickAttachment(context, wid);
    if (file == null || !mounted) return;
    AppScope.read(context).shareFile(wid, file, caption: _input.text.trim());
    _input.clear();
  }

  Future<void> _search() async {
    final id = await Navigator.of(context).push<String>(MaterialPageRoute(
      builder: (_) => ChatSearchScreen(workspaceId: wid),
    ));
    if (id != null && mounted) jumpTo(id);
  }

  Future<void> _actions(ChatMessage m) async {
    final r = await showMessageActions(context, m, inThread: false);
    if (!mounted || r == null) return;
    switch (r) {
      case MessageAction.reply:
        setState(() {
          _replyTo = m;
          _editing = null;
        });
      case MessageAction.thread:
        _openThread(m.id);
      case MessageAction.edit:
        setState(() {
          _editing = m;
          _replyTo = null;
          _askAi = false;
          _asClient = false;
          _input.text = m.text;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final s = AppScope.of(context);
    final c = s.primaryContract(wid);
    final w = s.ws(wid);
    final all = s.mainMessagesFor(w.id);
    final visible = all.sublist(max(0, all.length - _limit));
    final hasMore = visible.length < all.length;
    final waiting = s.openHoldsIn(w.id);
    final waitingAmount = waiting.fold<int>(0, (a, h) => a + h.amount);
    final tips = s.suggestionsFor(w.id);
    final typing = s.typingIn[w.id] ?? const <String>{};

    // Rows oldest-first; shown in a reversed list so the newest is at the bottom.
    final rows = <Widget>[];
    final ids = <String>[];
    void add(String id, Widget w) {
      rows.add(w);
      ids.add(id);
    }

    add(
        'top',
        hasMore
            ? _LoadingEarlier(loading: _loadingMore, onTap: _loadMore)
            : _StartOfChat(w));
    DateTime? day;
    for (final m in visible) {
      final d = DateTime(m.at.year, m.at.month, m.at.day);
      if (day != d) {
        add('day-$d', _DayChip(fmtDay(m.at, withTime: false)));
        day = d;
      }
      if (m.id == _firstUnreadId) {
        add('unread', _UnreadDivider(_unreadAtOpen));
      }
      add(
          m.id,
          MessageRow(
            message: m,
            contract: c,
            highlighted: _flash == m.id,
            onLongPress: () => _actions(m),
            onOpenThread: () => _openThread(m.id),
            onJumpTo: jumpTo,
          ));
    }
    _rowIds = ids;

    return Column(
      children: [
        _ContractStrip(
          meta: w.contractIds.length > 1
              ? '${w.contractIds.length} contracts · ${w.organizations.length} organizations'
              : c.meta,
          scope: w.contractIds.length > 1
              ? s.contractsIn(w.id).map((x) => x.title).join(' · ')
              : c.scopeSummary,
          waiting: waiting.length,
          waitingAmount: waitingAmount,
          onTap: widget.onOpenContract ?? () {},
          onSearch: _search,
        ),
        if (s.realtimeStatus != RealtimeStatus.online)
          _ConnectionBar(s.realtimeStatus),
        if (tips.isNotEmpty)
          _SuggestionStrip(
            tips: tips,
            open: _showTips,
            onToggle: () => setState(() => _showTips = !_showTips),
          ),
        Expanded(
          child: all.isEmpty
              ? Center(
                  child: Text('No messages yet. Say hello 👋',
                      style: T.body(14, color: Hms.muted)),
                )
              : ScrollablePositionedList.builder(
                  reverse: true,
                  itemScrollController: _items,
                  itemPositionsListener: _positions,
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                  itemCount: rows.length,
                  itemBuilder: (_, i) => rows[rows.length - 1 - i],
                ),
        ),
        if (typing.isNotEmpty) _TypingRow(typing),
        if (_replyTo != null || _editing != null)
          _ComposerContext(
            editing: _editing != null,
            message: _editing ?? _replyTo!,
            onClose: () => setState(() {
              if (_editing != null) _input.clear();
              _editing = null;
              _replyTo = null;
            }),
          ),
        _Composer(
          controller: _input,
          asClient: _asClient,
          askAi: _askAi,
          editing: _editing != null,
          clientName: s.clientOf(w.id).name,
          onChanged: _onChanged,
          onToggleSender: () => setState(() {
            _asClient = !_asClient;
            if (_asClient) _askAi = false;
          }),
          onToggleAi: () => setState(() {
            _askAi = !_askAi;
            if (_askAi) _asClient = false;
          }),
          onAttach: _attach,
          onSend: _send,
        ),
      ],
    );
  }
}

// ─── Message row ──────────────────────────────────────────────────────────

/// One message of any kind: human bubble, AI answer or system note.
class MessageRow extends StatelessWidget {
  const MessageRow({
    super.key,
    required this.message,
    required this.contract,
    this.highlighted = false,
    this.onLongPress,
    this.onOpenThread,
    this.onJumpTo,
    this.showThreadSummary = true,
  });
  final ChatMessage message;
  final Contract contract;
  final bool highlighted;
  final VoidCallback? onLongPress;
  final VoidCallback? onOpenThread;
  final ValueChanged<String>? onJumpTo;
  final bool showThreadSummary;

  @override
  Widget build(BuildContext context) {
    final m = message;
    final child = switch (m.sender) {
      Sender.system => _SystemNote(m),
      Sender.ai => _AiBubble(m),
      _ => _Bubble(
          message: m,
          contract: contract,
          onJumpTo: onJumpTo,
          onOpenThread: showThreadSummary ? onOpenThread : null,
        ),
    };
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      decoration: BoxDecoration(
        color: highlighted
            ? Hms.orange.withValues(alpha: 0.18)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
      ),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onLongPress: m.sender == Sender.system ? null : onLongPress,
        child: child,
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.message,
    required this.contract,
    this.onJumpTo,
    this.onOpenThread,
  });
  final ChatMessage message;
  final Contract contract;
  final ValueChanged<String>? onJumpTo;
  final VoidCallback? onOpenThread;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final m = message;
    final mine = m.sender == Sender.me;
    final nameColor = m.sender == Sender.client ? Hms.clarifyFg : Hms.ember;
    final hasScope = !m.deleted && (m.holdId != null || m.check != null);
    final quoted = m.replyToId == null ? null : s.messageById(m.replyToId!);
    final replies =
        onOpenThread == null ? const <ChatMessage>[] : s.threadReplies(m.id);
    final fg = mine ? Hms.paper : Hms.ink;
    final dim = mine ? Hms.mist : Hms.muted;
    final org = s
        .ws(m.workspaceId)
        .participants
        .where((p) => p.name == m.name)
        .firstOrNull
        ?.org;

    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Column(
        crossAxisAlignment:
            mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: (MediaQuery.sizeOf(context).width * 0.8).clamp(0, 520),
            ),
            child: Container(
              margin: const EdgeInsets.symmetric(vertical: 3),
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
              decoration: BoxDecoration(
                color: mine ? Hms.ink : Hms.card,
                border: mine ? null : Border.all(color: Hms.line),
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(16),
                  topRight: const Radius.circular(16),
                  bottomLeft: Radius.circular(mine ? 16 : 4),
                  bottomRight: Radius.circular(mine ? 4 : 16),
                ),
              ),
              child: IntrinsicWidth(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!mine)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Text(
                          org == null || org == s.org.name
                              ? m.name
                              : '${m.name} · $org',
                          style: T.body(12.5,
                              color: nameColor, weight: FontWeight.w700),
                        ),
                      ),
                    if (quoted != null && !m.deleted)
                      _Quoted(quoted,
                          onDark: mine,
                          onTap: onJumpTo == null
                              ? null
                              : () => onJumpTo!(quoted.id)),
                    if (m.deleted)
                      Text(
                        m.deletedBy != null && m.deletedBy!.contains('admin')
                            ? 'Removed by an admin'
                            : 'This message was deleted',
                        style: T
                            .body(14.5, color: dim)
                            .copyWith(fontStyle: FontStyle.italic),
                      )
                    else ...[
                      if (m.attachment != null) ...[
                        const SizedBox(height: 4),
                        AttachmentView(m.attachment!, onDark: mine),
                        const SizedBox(height: 4),
                      ],
                      if (m.text.isNotEmpty)
                        Text(m.text, style: T.body(15, color: fg)),
                    ],
                    if (hasScope) ...[
                      const SizedBox(height: 8),
                      _ScopeCard(message: m),
                    ],
                    const SizedBox(height: 2),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (m.editedAt != null && !m.deleted) ...[
                          InkWell(
                            onTap: () => _showEdits(context, m),
                            child: Text('edited',
                                style: T.body(11, color: dim).copyWith(
                                    decoration: TextDecoration.underline)),
                          ),
                          const SizedBox(width: 6),
                        ],
                        Text(hm(m.at), style: T.body(11, color: dim)),
                        if (mine) ...[
                          const SizedBox(width: 4),
                          DeliveryIcon(m.status),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (replies.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 4, left: 4, right: 4),
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: onOpenThread,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.forum_outlined,
                          size: 15, color: Hms.ember),
                      const SizedBox(width: 5),
                      Text(
                          '${replies.length} ${replies.length == 1 ? 'reply' : 'replies'} · last ${hm(replies.last.at)}',
                          style: T.body(12.5,
                              color: Hms.ember, weight: FontWeight.w700)),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

void _showEdits(BuildContext context, ChatMessage m) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (_) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Edit history', style: T.display(20)),
            const SizedBox(height: 4),
            Text(
                'Every version is kept so the conversation stays a reliable record.',
                style: T.body(12.5, color: Hms.muted)),
            const SizedBox(height: 12),
            for (final (i, t) in m.edits.indexed)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading:
                    Text('v${i + 1}', style: T.body(12.5, color: Hms.muted)),
                title: Text(t, style: T.body(14)),
              ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: Text('now', style: T.body(12.5, color: Hms.ember)),
              title: Text(m.text, style: T.body(14, weight: FontWeight.w600)),
              subtitle: Text('Edited ${fmtDay(m.editedAt!)}',
                  style: T.body(12, color: Hms.muted)),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Clock → one tick → two ticks → two orange ticks.
class DeliveryIcon extends StatelessWidget {
  const DeliveryIcon(this.status, {super.key});
  final DeliveryState status;

  @override
  Widget build(BuildContext context) {
    final (icon, color, label) = switch (status) {
      DeliveryState.sending => (Icons.schedule_rounded, Hms.mist, 'Sending'),
      DeliveryState.sent => (Icons.done_rounded, Hms.mist, 'Sent'),
      DeliveryState.delivered => (
          Icons.done_all_rounded,
          Hms.mist,
          'Delivered'
        ),
      DeliveryState.read => (Icons.done_all_rounded, Hms.orange, 'Read'),
      DeliveryState.failed => (
          Icons.error_outline_rounded,
          Hms.additionalFg,
          'Not sent'
        ),
    };
    return Semantics(
      label: label,
      child: Icon(icon, size: 15, color: color),
    );
  }
}

class _Quoted extends StatelessWidget {
  const _Quoted(this.m, {required this.onDark, this.onTap});
  final ChatMessage m;
  final bool onDark;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.only(bottom: 6, top: 2),
          padding: const EdgeInsets.fromLTRB(8, 5, 8, 5),
          decoration: BoxDecoration(
            color: onDark ? Hms.ink2 : Hms.paper,
            borderRadius: BorderRadius.circular(8),
            border: const Border(left: BorderSide(color: Hms.orange, width: 3)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(m.name,
                  style: T.body(12,
                      color: onDark ? Hms.orange : Hms.ember,
                      weight: FontWeight.w700)),
              Text(
                m.deleted
                    ? 'Deleted message'
                    : m.text.isEmpty
                        ? (m.attachment?.name ?? '')
                        : m.text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: T.body(12.5, color: onDark ? Hms.fog : Hms.slate),
              ),
            ],
          ),
        ),
      );
}

// ─── Message actions ──────────────────────────────────────────────────────

enum MessageAction { reply, thread, edit }

/// Long-press menu. Handles copy, delete and info itself; returns the
/// actions the chat must handle.
Future<MessageAction?> showMessageActions(BuildContext context, ChatMessage m,
    {required bool inThread}) async {
  final s = AppScope.read(context);
  final lock = s.lockReason(m);
  final mine = m.sender == Sender.me;
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!m.deleted) ...[
            ListTile(
              leading: const Icon(Icons.reply_rounded),
              title: const Text('Reply'),
              onTap: () => Navigator.pop(ctx, 'reply'),
            ),
            if (!inThread && m.threadId == null)
              ListTile(
                leading: const Icon(Icons.forum_outlined),
                title: const Text('Reply in thread'),
                onTap: () => Navigator.pop(ctx, 'thread'),
              ),
            if (m.text.isNotEmpty)
              ListTile(
                leading: const Icon(Icons.copy_rounded),
                title: const Text('Copy text'),
                onTap: () => Navigator.pop(ctx, 'copy'),
              ),
          ],
          if (s.canEdit(m))
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Edit'),
              subtitle: const Text('Possible for 15 minutes after sending'),
              onTap: () => Navigator.pop(ctx, 'edit'),
            ),
          if (s.canDelete(m))
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded,
                  color: Hms.additionalFg),
              title: Text(mine ? 'Delete for everyone' : 'Remove (admin)'),
              onTap: () => Navigator.pop(ctx, 'delete'),
            ),
          if (mine && m.isHuman)
            ListTile(
              leading: const Icon(Icons.info_outline_rounded),
              title: const Text('Message info'),
              onTap: () => Navigator.pop(ctx, 'info'),
            ),
          if (lock != null && m.isHuman && !m.deleted)
            ListTile(
              leading: const Icon(Icons.lock_outline_rounded),
              title: Text(lock, style: T.body(13, color: Hms.muted)),
            ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
  if (!context.mounted) return null;
  switch (choice) {
    case 'reply':
      return MessageAction.reply;
    case 'thread':
      return MessageAction.thread;
    case 'edit':
      return MessageAction.edit;
    case 'copy':
      await Clipboard.setData(ClipboardData(text: m.text));
      if (context.mounted) showHmsSnack(context, 'Copied');
    case 'delete':
      final ok = await confirmAction(
        context,
        title: mine ? 'Delete for everyone?' : 'Remove this message?',
        body: mine
            ? 'Everyone in the workspace will see “This message was deleted”.'
            : 'Everyone will see that an admin removed it. ${m.name} is not notified separately.',
        confirm: mine ? 'Delete' : 'Remove',
      );
      if (ok && context.mounted) AppScope.read(context).deleteMessage(m);
    case 'info':
      _showInfo(context, m);
  }
  return null;
}

void _showInfo(BuildContext context, ChatMessage m) {
  final s = AppScope.read(context);
  final rows = s.receiptsFor(m);
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (_) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Message info', style: T.display(20)),
            const SizedBox(height: 4),
            Text('Sent ${fmtDay(m.at)}', style: T.body(13, color: Hms.muted)),
            const SizedBox(height: 10),
            for (final r in rows)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: Icon(
                    r.read != null
                        ? Icons.done_all_rounded
                        : r.delivered != null
                            ? Icons.done_all_rounded
                            : Icons.done_rounded,
                    color: r.read != null ? Hms.orange : Hms.mist),
                title:
                    Text(r.name, style: T.body(14.5, weight: FontWeight.w600)),
                subtitle: Text(
                  r.read != null
                      ? 'Read ${fmtDay(r.read!)}'
                      : r.delivered != null
                          ? 'Delivered ${fmtDay(r.delivered!)}'
                          : 'Not delivered yet',
                  style: T.body(12.5, color: Hms.muted),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

// ─── AI answer ────────────────────────────────────────────────────────────

/// Group Manager message: visibly AI, shared, with the sources it used.
class _AiBubble extends StatelessWidget {
  const _AiBubble(this.message);
  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final a = message.answer;
    final source = message.evidence ?? 'Not found in this workspace';
    String detail() {
      final hits = <String>[
        for (final c in s.contractsIn(message.workspaceId))
          for (final clause in [c.revisionClause, c.scopeClause])
            if (source.contains(clause.split(':').first)) clause,
      ];
      return hits.isEmpty ? message.text : hits.join('\n\n');
    }

    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: (MediaQuery.sizeOf(context).width * 0.88).clamp(0, 560),
        ),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          decoration: BoxDecoration(
            color: Hms.card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Hms.orange, width: 1.4),
            boxShadow: [
              BoxShadow(
                color: Hms.orange.withValues(alpha: 0.12),
                blurRadius: 12,
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const AssistantLabel(AssistantKind.groupManager),
              const SizedBox(height: 6),
              Text(message.text, style: T.body(15)),
              const SizedBox(height: 8),
              if (a != null && a.refs.isNotEmpty) ...[
                Text('Sources', style: T.body(11.5, color: Hms.muted)),
                const SizedBox(height: 4),
                EvidenceChips(a.refs),
              ] else if (a != null && !a.found)
                Text('No source in this workspace answers this.',
                    style: T.body(12, color: Hms.muted))
              else if (a == null)
                ActionChip(
                  avatar: const Icon(Icons.link_rounded, size: 16),
                  label:
                      Text('Source: $source', overflow: TextOverflow.ellipsis),
                  labelStyle: T.body(12.5, weight: FontWeight.w600),
                  visualDensity: VisualDensity.compact,
                  onPressed: () =>
                      showEvidence(context, source: source, detail: detail()),
                ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  if (a != null) Flexible(child: AnswerFeedback(a)),
                  const SizedBox(width: 8),
                  Text(hm(message.at), style: T.body(11, color: Hms.muted)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─── Strips above the conversation ───────────────────────────────────────

class _ContractStrip extends StatelessWidget {
  const _ContractStrip({
    required this.meta,
    required this.scope,
    required this.waiting,
    required this.waitingAmount,
    required this.onTap,
    required this.onSearch,
  });
  final String meta, scope;
  final int waiting, waitingAmount;
  final VoidCallback onTap;
  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Hms.card,
      child: Container(
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: Hms.line)),
        ),
        child: Row(
          children: [
            Expanded(
              child: InkWell(
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
                  child: Row(
                    children: [
                      const Icon(Icons.push_pin_outlined,
                          size: 16, color: Hms.slate),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(meta,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: T.body(12.5,
                                    color: Hms.ink, weight: FontWeight.w600)),
                            Text(scope,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: T.body(12, color: Hms.slate)),
                          ],
                        ),
                      ),
                      if (waiting > 0)
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Pill(
                              waitingAmount > 0
                                  ? '$waiting waiting · ${inr(waitingAmount)}'
                                  : '$waiting waiting',
                              bg: Hms.additionalBg,
                              fg: Hms.additionalFg,
                              icon: Icons.back_hand_rounded,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Search messages',
              icon: const Icon(Icons.search_rounded, color: Hms.slate),
              onPressed: onSearch,
            ),
          ],
        ),
      ),
    );
  }
}

class _ConnectionBar extends StatelessWidget {
  const _ConnectionBar(this.status);
  final RealtimeStatus status;

  @override
  Widget build(BuildContext context) {
    final offline = status == RealtimeStatus.offline;
    return Container(
      width: double.infinity,
      color: offline ? Hms.additionalBg : Hms.doneBg,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(
        children: [
          if (offline)
            const Icon(Icons.cloud_off_rounded,
                size: 15, color: Hms.additionalFg)
          else
            const SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              offline
                  ? 'Offline. Messages you send now go out when you reconnect.'
                  : 'Connecting…',
              style: T.body(12.5,
                  color: offline ? Hms.additionalFg : Hms.slate,
                  weight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

/// Group Manager suggestions, collapsed into one line until opened.
class _SuggestionStrip extends StatelessWidget {
  const _SuggestionStrip(
      {required this.tips, required this.open, required this.onToggle});
  final List<AiSuggestion> tips;
  final bool open;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Hms.additionalBg.withValues(alpha: 0.45),
        border: const Border(bottom: BorderSide(color: Hms.line)),
      ),
      child: Column(
        children: [
          InkWell(
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
              child: Row(
                children: [
                  Flexible(
                    child: AiLabel(
                        text:
                            'Group Manager · ${tips.length} suggestion${tips.length == 1 ? '' : 's'}'),
                  ),
                  const Spacer(),
                  Icon(open ? Icons.expand_less : Icons.expand_more,
                      color: Hms.ember),
                ],
              ),
            ),
          ),
          if (open)
            SizedBox(
              height: 168,
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                scrollDirection: Axis.horizontal,
                itemCount: tips.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, i) => _SuggestionCard(tips[i]),
              ),
            ),
        ],
      ),
    );
  }
}

class _SuggestionCard extends StatelessWidget {
  const _SuggestionCard(this.t);
  final AiSuggestion t;

  @override
  Widget build(BuildContext context) => Container(
        width: 270,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Hms.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Hms.orange.withValues(alpha: 0.6)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(t.icon, size: 18, color: Hms.ember),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(t.title,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: T.body(13, weight: FontWeight.w600)),
                ),
              ],
            ),
            const SizedBox(height: 6),
            InkWell(
              onTap: () => t.ref != null
                  ? openEvidence(context, t.ref!)
                  : showEvidence(context,
                      source: 'From this workspace', detail: t.evidence),
              child: Text('Evidence: ${t.evidence}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: T
                      .body(11.5, color: Hms.slate)
                      .copyWith(decoration: TextDecoration.underline)),
            ),
            const Spacer(),
            if (t.action != null)
              SizedBox(
                height: 32,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                      backgroundColor: Hms.orange,
                      foregroundColor: Hms.ink,
                      padding: const EdgeInsets.symmetric(horizontal: 12)),
                  onPressed: t.action,
                  child: Text(t.actionLabel ?? 'Do it',
                      style: T.body(12.5, weight: FontWeight.w700)),
                ),
              ),
          ],
        ),
      );
}

// ─── Rows ─────────────────────────────────────────────────────────────────

class _LoadingEarlier extends StatelessWidget {
  const _LoadingEarlier({required this.loading, required this.onTap});
  final bool loading;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: loading
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : TextButton.icon(
                  onPressed: onTap,
                  icon: const Icon(Icons.history_rounded, size: 16),
                  label: const Text('Load earlier messages'),
                ),
        ),
      );
}

class _StartOfChat extends StatelessWidget {
  const _StartOfChat(this.w);
  final Workspace w;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(
          'Start of the conversation · workspace created ${fmtDay(w.createdAt, withTime: false).toLowerCase()}',
          textAlign: TextAlign.center,
          style: T.body(12, color: Hms.muted),
        ),
      );
}

class _UnreadDivider extends StatelessWidget {
  const _UnreadDivider(this.n);
  final int n;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            const Expanded(child: Divider(color: Hms.orange)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text('$n unread',
                  style: T.body(12, color: Hms.ember, weight: FontWeight.w700)),
            ),
            const Expanded(child: Divider(color: Hms.orange)),
          ],
        ),
      );
}

class _TypingRow extends StatelessWidget {
  const _TypingRow(this.names);
  final Set<String> names;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        color: Hms.paper,
        padding: const EdgeInsets.fromLTRB(18, 2, 18, 4),
        child: Text(
          names.length == 1
              ? '${names.first} is typing…'
              : '${names.join(', ')} are typing…',
          style: T
              .body(12.5, color: Hms.slate)
              .copyWith(fontStyle: FontStyle.italic),
        ),
      );
}

class _DayChip extends StatelessWidget {
  const _DayChip(this.label);
  final String label;

  @override
  Widget build(BuildContext context) => Center(
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 10),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            color: Hms.card,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Hms.line),
          ),
          child: Text(label,
              style: T.body(12, color: Hms.slate, weight: FontWeight.w600)),
        ),
      );
}

class _SystemNote extends StatelessWidget {
  const _SystemNote(this.message);
  final ChatMessage message;

  @override
  Widget build(BuildContext context) => Center(
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 6, horizontal: 24),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: Hms.doneBg,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.verified_outlined, size: 14, color: Hms.slate),
              const SizedBox(width: 6),
              Flexible(
                child: Text('${message.text} · ${hm(message.at)}',
                    textAlign: TextAlign.center,
                    style: T.body(12, color: Hms.slate, height: 1.3)),
              ),
            ],
          ),
        ),
      );
}

/// Scope Judge result attached to a request, with the action to hold it.
class _ScopeCard extends StatelessWidget {
  const _ScopeCard({required this.message});
  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final hold = message.holdId == null ? null : s.hold(message.holdId!);
    final check = message.check;

    final verdict = hold?.verdict ?? check!.verdict;
    final clause = hold?.clause ?? check!.clause;
    final hours = hold?.hours ?? check!.hours;
    final amount = hold?.amount ?? check!.amount;
    final cid = hold?.contractId ??
        message.checkedContractId ??
        s.primaryContract(message.workspaceId).id;
    final ref = RegExp(r'§[\w.]+').firstMatch(clause)?.group(0);

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Hms.paper,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: verdict == Verdict.additional && hold == null
              ? Hms.orange
              : Hms.line,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              const AiLabel(text: 'Scope check · AI'),
              VerdictBadge(verdict),
            ],
          ),
          const SizedBox(height: 6),
          Text(clause,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: T.body(12.5, color: Hms.slate, height: 1.35)),
          if (ref != null && s.clauseAt(cid, ref) != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact),
                icon: const Icon(Icons.gavel_rounded, size: 15),
                label: Text('Evidence: signed $ref',
                    style: T.body(12.5, weight: FontWeight.w700)),
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => ClauseScreen(contractId: cid, clauseRef: ref),
                )),
              ),
            ),
          if (amount > 0) ...[
            const SizedBox(height: 2),
            Text('${fmtHours(hours)} · ${inr(amount)}', style: T.display(16)),
          ],
          const SizedBox(height: 8),
          if (hold != null)
            _HoldStatus(hold)
          else if (verdict == Verdict.covered)
            Text('Inside the contract. Go ahead.',
                style:
                    T.body(12.5, color: Hms.coveredFg, weight: FontWeight.w600))
          else
            SizedBox(
              height: 40,
              child: HmsButton(
                verdict == Verdict.clarify
                    ? 'Hold it · ask to clarify'
                    : 'Hold it · send for approval',
                icon: Icons.back_hand_rounded,
                height: 40,
                fontSize: 14,
                onPressed: () =>
                    AppScope.read(context).holdFromMessage(message),
              ),
            ),
        ],
      ),
    );
  }
}

class _HoldStatus extends StatelessWidget {
  const _HoldStatus(this.hold);
  final Hold hold;

  @override
  Widget build(BuildContext context) {
    final (bg, fg, icon, label) = switch (hold.status) {
      HoldStatus.awaiting => (
          Hms.additionalBg,
          Hms.additionalFg,
          Icons.hourglass_top_rounded,
          hold.verdict == Verdict.clarify
              ? 'Waiting for an answer'
              : 'Waiting for approval',
        ),
      HoldStatus.approved => (
          Hms.coveredBg,
          Hms.coveredFg,
          Icons.check_circle_rounded,
          hold.amount > 0 ? 'Approved' : 'Covered · logged',
        ),
      HoldStatus.declined => (
          Hms.doneBg,
          Hms.slate,
          Icons.cancel_outlined,
          'Declined',
        ),
    };
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: () => Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => ClientApprovalScreen(holdId: hold.id, preview: true),
      )),
      child: Row(
        children: [
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Pill('${hold.id} · $label', bg: bg, fg: fg, icon: icon),
            ),
          ),
          const Spacer(),
          const Icon(Icons.chevron_right_rounded, size: 18, color: Hms.muted),
        ],
      ),
    );
  }
}

// ─── Composer ─────────────────────────────────────────────────────────────

class _ComposerContext extends StatelessWidget {
  const _ComposerContext(
      {required this.editing, required this.message, required this.onClose});
  final bool editing;
  final ChatMessage message;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => Container(
        color: Hms.card,
        padding: const EdgeInsets.fromLTRB(16, 8, 4, 0),
        child: Row(
          children: [
            Icon(editing ? Icons.edit_outlined : Icons.reply_rounded,
                size: 18, color: Hms.ember),
            const SizedBox(width: 8),
            Expanded(
              child: Container(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
                decoration: const BoxDecoration(
                  border: Border(left: BorderSide(color: Hms.orange, width: 3)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        editing
                            ? 'Editing your message'
                            : 'Replying to ${message.name}',
                        style: T.body(12,
                            color: Hms.ember, weight: FontWeight.w700)),
                    Text(message.text,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: T.body(12.5, color: Hms.slate)),
                  ],
                ),
              ),
            ),
            IconButton(
              tooltip: editing ? 'Cancel edit' : 'Cancel reply',
              icon: const Icon(Icons.close_rounded, size: 20),
              onPressed: onClose,
            ),
          ],
        ),
      );
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.asClient,
    required this.askAi,
    required this.editing,
    required this.clientName,
    required this.onChanged,
    required this.onToggleSender,
    required this.onToggleAi,
    required this.onAttach,
    required this.onSend,
  });
  final TextEditingController controller;
  final bool asClient;
  final bool askAi;
  final bool editing;
  final String clientName;
  final ValueChanged<String> onChanged;
  final VoidCallback onToggleSender;
  final VoidCallback onToggleAi;
  final VoidCallback onAttach;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final hint = editing
        ? 'Edit message'
        : askAi
            ? 'Ask the Group Manager about this workspace'
            : asClient
                ? 'Message as $clientName (client)'
                : 'Message';
    final border = askAi ? Hms.orange : Hms.line;

    return Container(
      color: Hms.card,
      padding: EdgeInsets.fromLTRB(
          6, 6, 8, 8 + MediaQuery.paddingOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (askAi)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 2, 10, 6),
              child: Row(
                children: [
                  const Flexible(
                      child: AiLabel(text: 'Asking the Group Manager')),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '· answers use this workspace only, everyone here sees them',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: T.body(12, color: Hms.muted),
                    ),
                  ),
                ],
              ),
            ),
          Row(
            children: [
              IconButton(
                tooltip: 'Attach a photo or file',
                icon: const Icon(Icons.attach_file_rounded, color: Hms.slate),
                onPressed: askAi || editing ? null : onAttach,
              ),
              IconButton(
                tooltip: askAi
                    ? 'Stop asking the Group Manager'
                    : 'Ask the Group Manager',
                isSelected: askAi,
                style: IconButton.styleFrom(
                  backgroundColor: askAi ? Hms.additionalBg : null,
                ),
                icon: Icon(Icons.auto_awesome_rounded,
                    color: askAi ? Hms.ember : Hms.slate),
                onPressed: editing ? null : onToggleAi,
              ),
              Expanded(
                child: TextField(
                  controller: controller,
                  minLines: 1,
                  maxLines: 5,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => onSend(),
                  onChanged: onChanged,
                  style: T.body(15),
                  decoration: InputDecoration(
                    isDense: true,
                    filled: true,
                    fillColor: Hms.paper,
                    hintText: hint,
                    hintStyle: T.body(15, color: Hms.muted),
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 12),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(24),
                      borderSide: BorderSide(color: border),
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(24),
                      borderSide: BorderSide(color: border),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(24),
                      borderSide:
                          const BorderSide(color: Hms.orange, width: 1.5),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              // Demo only: type as the client to see scope checks.
              if (!editing)
                Tooltip(
                  message: asClient
                      ? 'Typing as $clientName (client). Tap to switch to you.'
                      : 'Typing as you. Tap to type as the client (demo).',
                  child: InkWell(
                    onTap: onToggleSender,
                    borderRadius: BorderRadius.circular(20),
                    child: CircleAvatar(
                      radius: 18,
                      backgroundColor: asClient ? Hms.clarifyBg : Hms.doneBg,
                      child: Text(
                        asClient ? clientName[0] : 'Me',
                        style: T.body(asClient ? 14 : 11,
                            color: asClient ? Hms.clarifyFg : Hms.ink,
                            weight: FontWeight.w700),
                      ),
                    ),
                  ),
                ),
              const SizedBox(width: 6),
              Material(
                color: Hms.orange,
                shape: const CircleBorder(),
                child: IconButton(
                  tooltip: editing ? 'Save edit' : 'Send',
                  icon: Icon(
                      editing
                          ? Icons.check_rounded
                          : askAi
                              ? Icons.auto_awesome_rounded
                              : Icons.send_rounded,
                      color: Hms.ink),
                  onPressed: onSend,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ─── Thread ───────────────────────────────────────────────────────────────

/// A side conversation under one message. Replies stay out of the main chat.
class ThreadScreen extends StatefulWidget {
  const ThreadScreen(
      {super.key,
      required this.workspaceId,
      required this.rootId,
      this.highlight});
  final String workspaceId;
  final String rootId;
  final String? highlight;

  @override
  State<ThreadScreen> createState() => _ThreadScreenState();
}

class _ThreadScreenState extends State<ThreadScreen> {
  final _input = TextEditingController();
  ChatMessage? _editing;
  ChatMessage? _replyTo;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _send() {
    final s = AppScope.read(context);
    if (_input.text.trim().isEmpty) return;
    if (_editing != null) {
      s.editMessage(_editing!, _input.text);
    } else {
      s.send(widget.workspaceId, _input.text,
          threadId: widget.rootId, replyToId: _replyTo?.id);
    }
    setState(() {
      _editing = null;
      _replyTo = null;
    });
    _input.clear();
  }

  Future<void> _actions(ChatMessage m) async {
    final r = await showMessageActions(context, m, inThread: true);
    if (!mounted || r == null) return;
    setState(() {
      if (r == MessageAction.edit) {
        _editing = m;
        _replyTo = null;
        _input.text = m.text;
      } else {
        _replyTo = m;
        _editing = null;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final root = s.messageById(widget.rootId);
    final c = s.primaryContract(widget.workspaceId);
    final replies = s.threadReplies(widget.rootId);

    return Scaffold(
      backgroundColor: Hms.paper,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Thread', style: T.body(16, weight: FontWeight.w700)),
            Text(s.ws(widget.workspaceId).name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: T.body(12, color: Hms.muted)),
          ],
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(12),
              children: [
                if (root != null)
                  MessageRow(
                    message: root,
                    contract: c,
                    showThreadSummary: false,
                    onLongPress: () => _actions(root),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      Text(
                          '${replies.length} ${replies.length == 1 ? 'reply' : 'replies'}',
                          style: T.body(12.5,
                              color: Hms.muted, weight: FontWeight.w700)),
                      const SizedBox(width: 8),
                      const Expanded(child: Divider()),
                    ],
                  ),
                ),
                for (final m in replies)
                  MessageRow(
                    message: m,
                    contract: c,
                    highlighted: m.id == widget.highlight,
                    showThreadSummary: false,
                    onLongPress: () => _actions(m),
                  ),
              ],
            ),
          ),
          if (_replyTo != null || _editing != null)
            _ComposerContext(
              editing: _editing != null,
              message: _editing ?? _replyTo!,
              onClose: () => setState(() {
                if (_editing != null) _input.clear();
                _editing = null;
                _replyTo = null;
              }),
            ),
          Container(
            color: Hms.card,
            padding: EdgeInsets.fromLTRB(
                12, 8, 8, 8 + MediaQuery.paddingOf(context).bottom),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _input,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _send(),
                    decoration: const InputDecoration(
                      isDense: true,
                      hintText: 'Reply in thread',
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Send reply',
                  icon: const Icon(Icons.send_rounded, color: Hms.ember),
                  onPressed: _send,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Search ───────────────────────────────────────────────────────────────

/// Searches this workspace's messages, threads included. Returns the id of
/// the chosen message.
class ChatSearchScreen extends StatefulWidget {
  const ChatSearchScreen({super.key, required this.workspaceId});
  final String workspaceId;

  @override
  State<ChatSearchScreen> createState() => _ChatSearchScreenState();
}

class _ChatSearchScreenState extends State<ChatSearchScreen> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final hits = s.searchMessages(widget.workspaceId, _q);
    return Scaffold(
      backgroundColor: Hms.paper,
      appBar: AppBar(
        titleSpacing: 0,
        title: TextField(
          autofocus: true,
          onChanged: (v) => setState(() => _q = v),
          decoration: const InputDecoration(
            hintText: 'Search messages, people, files',
            border: InputBorder.none,
          ),
        ),
      ),
      body: _q.trim().isEmpty
          ? Center(
              child: Text('Type to search this workspace',
                  style: T.body(14, color: Hms.muted)))
          : hits.isEmpty
              ? Center(
                  child: Text('No messages match “${_q.trim()}”',
                      style: T.body(14, color: Hms.muted)))
              : ListView.separated(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: hits.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final m = hits[i];
                    return ListTile(
                      onTap: () => Navigator.pop(context, m.id),
                      leading: Icon(
                        m.sender == Sender.ai
                            ? Icons.auto_awesome_rounded
                            : m.threadId != null
                                ? Icons.forum_outlined
                                : Icons.chat_bubble_outline_rounded,
                        color: m.sender == Sender.ai ? Hms.orange : Hms.slate,
                      ),
                      title: Row(
                        children: [
                          Expanded(
                            child: Text(
                                m.threadId != null
                                    ? '${m.name} · in a thread'
                                    : m.name,
                                style: T.body(13.5, weight: FontWeight.w700)),
                          ),
                          Text(fmtDay(m.at, withTime: false),
                              style: T.body(12, color: Hms.muted)),
                        ],
                      ),
                      subtitle: _Highlighted(
                          m.text.isEmpty ? (m.attachment?.name ?? '') : m.text,
                          _q.trim()),
                    );
                  },
                ),
    );
  }
}

class _Highlighted extends StatelessWidget {
  const _Highlighted(this.text, this.q);
  final String text, q;

  @override
  Widget build(BuildContext context) {
    final lower = text.toLowerCase();
    final i = lower.indexOf(q.toLowerCase());
    final base = T.body(13.5, color: Hms.slate);
    if (i < 0 || q.isEmpty) {
      return Text(text,
          maxLines: 3, overflow: TextOverflow.ellipsis, style: base);
    }
    return Text.rich(
      TextSpan(style: base, children: [
        TextSpan(text: text.substring(0, i)),
        TextSpan(
            text: text.substring(i, i + q.length),
            style: base.copyWith(
                backgroundColor: Hms.additionalBg,
                color: Hms.ink,
                fontWeight: FontWeight.w700)),
        TextSpan(text: text.substring(i + q.length)),
      ]),
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
    );
  }
}
