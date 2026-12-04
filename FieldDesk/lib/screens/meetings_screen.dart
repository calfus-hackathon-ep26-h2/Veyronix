/// Meetings tab: every group call and meeting across your contract rooms.
///
/// Layer: presentation. Reads [AppState] (meetings, active calls, your
/// workspaces) and reuses the workspace meeting widgets ([MeetingCard],
/// [ScheduleMeetingDialog]) and the call flow ([openCall]). Calls are always
/// for a whole room: there are no one-to-one calls. Visual reference: the
/// prototype's Meetings tab (`App.tabs.meetings` in messaging-app-ui).
library;

import 'package:flutter/material.dart';

import '../data/app_state.dart';
import '../models/models.dart';
import '../theme/colors.dart';
import '../theme/theme.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import '../widgets/tab_header.dart';
import 'workspace/call_screen.dart';
import 'workspace/meeting_screens.dart';

/// Live calls first, then a way to start one, then upcoming and past.
class MeetingsScreen extends StatelessWidget {
  const MeetingsScreen({super.key});

  /// How many past meetings are listed before "older" ones are hidden.
  static const pastLimit = 10;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final rooms = s.myWorkspaces;
    final ids = rooms.map((w) => w.id).toSet();
    final live = s.activeCalls.values
        .where((c) => ids.contains(c.workspaceId))
        .toList()
      ..sort((a, b) => b.startedAt.compareTo(a.startedAt));
    final mine = s.meetings.where((m) => ids.contains(m.workspaceId));
    final upcoming = mine.where((m) => m.upcoming).toList()
      ..sort((a, b) => a.at.compareTo(b.at));
    final past = mine.where((m) => !m.upcoming).toList()
      ..sort((a, b) => b.at.compareTo(a.at));

    return Scaffold(
      floatingActionButton: rooms.isEmpty
          ? null
          : FloatingActionButton.extended(
              heroTag: 'meetings-tab',
              backgroundColor: Hms.orange,
              foregroundColor: Hms.ink,
              onPressed: () => _schedule(context),
              icon: const Icon(Icons.event_available_rounded),
              label: const Text('Schedule'),
            ),
      body: CustomScrollView(
        slivers: [
          const SliverToBoxAdapter(child: TabHeader(title: 'Meetings')),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
            sliver: SliverList.list(
              children: [
                for (final c in live) _LiveCallCard(c),
                if (rooms.isEmpty)
                  const _Empty(
                    icon: Icons.groups_2_outlined,
                    text:
                        'Calls happen inside a contract room. Create or join one first.',
                  )
                else
                  const _StartCallCard(),
                _SectionTitle('Upcoming', upcoming.length),
                if (upcoming.isEmpty)
                  const _Empty(
                    icon: Icons.event_outlined,
                    text: 'Nothing scheduled. Tap Schedule to plan one.',
                  )
                else
                  for (final m in upcoming) _RoomMeeting(m),
                _SectionTitle('Past', past.length),
                if (past.isEmpty)
                  const _Empty(
                      icon: Icons.history_rounded, text: 'No calls yet.')
                else
                  for (final m in past.take(pastLimit)) _RoomMeeting(m),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Picks the room, then opens the existing schedule dialog for it.
  Future<void> _schedule(BuildContext context) async {
    final wid = await pickRoom(context, title: 'Schedule in which room?');
    if (wid == null || !context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) => ScheduleMeetingDialog(workspaceId: wid),
    );
  }
}

/// Bottom sheet listing your rooms. Returns the chosen workspace id, or
/// null when dismissed.
Future<String?> pickRoom(BuildContext context, {required String title}) {
  final rooms = AppScope.read(context).myWorkspaces;
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (sheet) => SafeArea(
      child: ConstrainedBox(
        constraints:
            BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * 0.7),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Text(title, style: T.display(20)),
            ),
            for (final w in rooms)
              ListTile(
                leading: InitialTile(w.initial,
                    color: w.accent ?? Hms.paper, size: 40),
                title: Text(w.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: T.body(15, weight: FontWeight.w600)),
                subtitle: Text(
                    '${w.participants.where((p) => !p.invited).length} people · ${w.organizations.join(' · ')}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: T.body(12.5, color: Hms.muted)),
                onTap: () => Navigator.of(sheet).pop(w.id),
              ),
          ],
        ),
      ),
    ),
  );
}

/// A call in progress in one of your rooms, with Join.
class _LiveCallCard extends StatelessWidget {
  const _LiveCallCard(this.call);
  final ActiveCall call;

  @override
  Widget build(BuildContext context) {
    final w = AppScope.of(context).ws(call.workspaceId);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: HmsCard(
        dark: true,
        padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
        child: Row(
          children: [
            const Icon(Icons.fiber_manual_record, color: Hms.orange, size: 14),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Live now · ${w.name}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: T.body(15,
                          color: Hms.paper, weight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(
                      'Started by ${call.startedBy} at ${hm(call.startedAt)}${call.aiInvited ? ' · AI notes on' : ''}',
                      style: T.body(12.5, color: Hms.fog)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: Hms.orange, foregroundColor: Hms.ink),
              onPressed: () =>
                  openCall(context, call.workspaceId, video: call.video),
              child: const Text('Join'),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Start a call now": choose a room, then video or audio. Everyone in the
/// room is invited; the Group Manager can take notes.
class _StartCallCard extends StatelessWidget {
  const _StartCallCard();

  /// Asks which room, then which kind of call, then opens pre-join.
  Future<void> _start(BuildContext context, {required bool video}) async {
    final wid = await pickRoom(context,
        title: video ? 'Video call which room?' : 'Audio call which room?');
    if (wid == null || !context.mounted) return;
    openCall(context, wid, video: video);
  }

  @override
  Widget build(BuildContext context) {
    return HmsCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: Hms.orange,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.groups_rounded, color: Hms.ink),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Start a group call',
                        style: T.body(16, weight: FontWeight.w700)),
                    Text(
                        'Everyone in the room is invited. The Group Manager can take notes.',
                        style: T.body(13, color: Hms.slate)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _start(context, video: true),
                  icon: const Icon(Icons.videocam_outlined),
                  label: const Text('Video'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _start(context, video: false),
                  icon: const Icon(Icons.call_outlined),
                  label: const Text('Audio'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A meeting card with the room it belongs to above it.
class _RoomMeeting extends StatelessWidget {
  const _RoomMeeting(this.m);
  final Meeting m;

  @override
  Widget build(BuildContext context) {
    final w = AppScope.of(context).ws(m.workspaceId);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 6),
          child: Text(w.name.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: T.eyebrow(color: Hms.muted, size: 11)),
        ),
        MeetingCard(m),
      ],
    );
  }
}

/// Section heading with a count, e.g. "UPCOMING · 3".
class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title, this.count);
  final String title;
  final int count;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 24, 4, 10),
        child: Text('${title.toUpperCase()} · $count',
            style: T.eyebrow(color: Hms.slate, size: 12)),
      );
}

/// Quiet empty state inside a section.
class _Empty extends StatelessWidget {
  const _Empty({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Icon(icon, color: Hms.muted),
            const SizedBox(width: 10),
            Expanded(child: Text(text, style: T.body(14, color: Hms.muted))),
          ],
        ),
      );
}
