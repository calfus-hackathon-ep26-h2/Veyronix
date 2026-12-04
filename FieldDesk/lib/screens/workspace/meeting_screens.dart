import 'package:flutter/material.dart';

import '../../core/calls/call_session.dart';
import '../../data/app_state.dart';
import '../../models/models.dart';
import '../../theme/colors.dart';
import '../../theme/theme.dart';
import '../../utils/format.dart';
import '../../widgets/common.dart';
import 'call_screen.dart';
import 'contract_screens.dart';
import 'workspace_widgets.dart';

const _pad = EdgeInsets.fromLTRB(16, 4, 16, 110);

class _Section extends StatelessWidget {
  const _Section(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 22, 4, 10),
        child: Eyebrow(title, color: Hms.slate),
      );
}

class MeetingsTab extends StatelessWidget {
  const MeetingsTab({super.key, required this.workspaceId});
  final String workspaceId;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final all = s.meetingsFor(workspaceId);
    final live = s.activeCalls[workspaceId];
    final upcoming = all.where((m) => m.upcoming).toList()
      ..sort((a, b) => a.at.compareTo(b.at));
    final past = all.where((m) => !m.upcoming).toList();

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'meeting',
        backgroundColor: Hms.orange,
        foregroundColor: Hms.ink,
        onPressed: () => showDialog<void>(
          context: context,
          builder: (_) => ScheduleMeetingDialog(workspaceId: workspaceId),
        ),
        icon: const Icon(Icons.event_available_rounded),
        label: const Text('Schedule'),
      ),
      body: ListView(
        padding: _pad,
        children: [
          if (live != null) ...[
            const SizedBox(height: 12),
            HmsCard(
              dark: true,
              child: Row(
                children: [
                  const Icon(Icons.fiber_manual_record, color: Hms.orange),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Live now',
                            style: T.body(15.5,
                                color: Hms.paper, weight: FontWeight.w700)),
                        Text(
                            'Started by ${live.startedBy} at ${hm(live.startedAt)}${live.aiInvited ? ' · AI notes on' : ''}',
                            style: T.body(12.5, color: Hms.fog)),
                      ],
                    ),
                  ),
                  FilledButton(
                    style: FilledButton.styleFrom(
                        backgroundColor: Hms.orange, foregroundColor: Hms.ink),
                    onPressed: () =>
                        openCall(context, workspaceId, video: live.video),
                    child: const Text('Join'),
                  ),
                ],
              ),
            ),
          ],
          _Section('Upcoming · ${upcoming.length}'),
          if (upcoming.isEmpty)
            Text('No meetings scheduled.', style: T.body(14, color: Hms.muted))
          else
            ...upcoming.map(MeetingCard.new),
          _Section('Past · ${past.length}'),
          if (past.isEmpty)
            Text('No meetings yet.', style: T.body(14, color: Hms.muted))
          else
            ...past.map(MeetingCard.new),
        ],
      ),
    );
  }
}

class MeetingCard extends StatelessWidget {
  const MeetingCard(this.m, {super.key});
  final Meeting m;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: HmsCard(
        accent: m.upcoming,
        padding: const EdgeInsets.all(14),
        onTap: m.upcoming
            ? null
            : () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => MeetingDetailScreen(meetingId: m.id),
                )),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(m.video ? Icons.videocam_outlined : Icons.call_outlined,
                    color: Hms.ember),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(m.title,
                      style: T.body(15.5, weight: FontWeight.w700)),
                ),
                if (m.upcoming)
                  FilledButton(
                    style: FilledButton.styleFrom(
                        backgroundColor: Hms.orange, foregroundColor: Hms.ink),
                    onPressed: () =>
                        openCall(context, m.workspaceId, video: m.video),
                    child: const Text('Join'),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${fmtDay(m.at)} · ${m.length.inMinutes} min · ${m.attendees.join(', ')}',
              style: T.body(12.5, color: Hms.muted),
            ),
            if (m.aiPresent) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  const Icon(Icons.record_voice_over_outlined,
                      size: 16, color: Hms.clarifyFg),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      m.upcoming
                          ? 'The Group Manager will join to take notes. Everyone is told when it joins.'
                          : 'The Group Manager took notes. Everyone was told.',
                      style: T.body(12.5, color: Hms.clarifyFg),
                    ),
                  ),
                ],
              ),
            ],
            if (!m.upcoming) ...[
              const SizedBox(height: 10),
              if (m.summary == null)
                Text(
                    m.aiPresent
                        ? 'No summary: nothing was transcribed.'
                        : 'No summary: the Group Manager was not in this call.',
                    style: T.body(13, color: Hms.muted))
              else
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Hms.paper,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const AiLabel(text: 'Summary · Group Manager · AI'),
                      const SizedBox(height: 6),
                      Text(m.summary!,
                          maxLines: 4,
                          overflow: TextOverflow.ellipsis,
                          style: T.body(14)),
                      if (m.decisions.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text('Decisions',
                            style: T.body(12.5, weight: FontWeight.w700)),
                        for (final d in m.decisions)
                          Text('• $d', style: T.body(13.5)),
                      ],
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// After a call: AI summary, decisions, action items, scope flags and the
/// transcript (the record).
class MeetingDetailScreen extends StatelessWidget {
  const MeetingDetailScreen({
    super.key,
    required this.meetingId,
    this.justEnded = false,
    this.suggestions = const [],
  });
  final String meetingId;
  final bool justEnded;
  final List<CallSuggestion> suggestions;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final m = s.meetingById(meetingId);
    if (m == null) {
      return Scaffold(
          appBar: AppBar(),
          body: const Center(child: Text('Meeting not found')));
    }
    final wid = m.workspaceId;
    final cid = s.primaryContract(wid).id;
    final flagged = [
      for (final l in m.transcript)
        if (!l.isAi &&
            AppState.looksLikeRequest(l.text) &&
            s.judge(cid, l.text).verdict != Verdict.covered)
          l,
    ];
    final people = s.peopleFor(wid);

    return Scaffold(
      backgroundColor: Hms.paper,
      appBar: AppBar(title: Text(justEnded ? 'Call ended' : m.title)),
      body: ListView(
        padding: _pad,
        children: [
          const SizedBox(height: 12),
          Text(m.title, style: T.display(24)),
          const SizedBox(height: 4),
          Text(
              '${fmtDay(m.at)} · ${m.length.inMinutes} min ${m.length.inSeconds % 60} s · ${m.attendees.join(', ')}',
              style: T.body(13, color: Hms.muted)),
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(
                  m.aiPresent
                      ? Icons.record_voice_over_outlined
                      : Icons.voice_over_off_outlined,
                  size: 16,
                  color: Hms.clarifyFg),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                    m.aiPresent
                        ? 'The Group Manager transcribed this call. Everyone saw the AI badge.'
                        : 'No AI was in this call.',
                    style: T.body(12.5, color: Hms.clarifyFg)),
              ),
            ],
          ),
          if (m.summary != null) ...[
            _Section('Summary'),
            InterpretationBox(
              title: 'Group Manager · AI summary',
              note: 'An interpretation. The transcript below is the record.',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(m.summary!, style: T.body(14.5)),
                  if (m.decisions.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text('Decisions',
                        style: T.body(13, weight: FontWeight.w700)),
                    for (final d in m.decisions)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text('• $d', style: T.body(14)),
                      ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 10),
            if (s.postedSummaries.contains(m.id))
              Text('Shared in the group chat.',
                  style:
                      T.body(13, color: Hms.coveredFg, weight: FontWeight.w600))
            else
              OutlinedButton.icon(
                icon: const Icon(Icons.forum_outlined),
                label: const Text('Share summary in the group chat'),
                onPressed: () async {
                  final ok = await confirmAction(context,
                      title: 'Share the summary?',
                      body:
                          'Everyone in ${s.ws(wid).name} will see this AI summary in the chat.',
                      confirm: 'Share');
                  if (ok) s.postMeetingSummary(m);
                },
              ),
          ] else ...[
            const SizedBox(height: 16),
            Text(
                m.aiPresent
                    ? 'No summary: nothing was transcribed.'
                    : 'No summary: the Group Manager was not in this call.',
                style: T.body(14, color: Hms.muted)),
          ],
          if (m.actionItems.isNotEmpty) ...[
            _Section('Action items · ${m.actionItems.length}'),
            for (final a in m.actionItems)
              _ActionItem(wid: wid, text: a, people: people),
          ],
          if (flagged.isNotEmpty) ...[
            _Section('Possible extra work · ${flagged.length}'),
            for (final l in flagged)
              _FlagTile(meeting: m, line: l, contractId: cid),
          ],
          if (m.transcript.isNotEmpty) ...[
            _Section('Transcript · ${m.transcript.length} lines'),
            for (final l in m.transcript)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 48,
                      child:
                          Text(hm(l.at), style: T.body(11.5, color: Hms.muted)),
                    ),
                    Expanded(
                      child: Text.rich(TextSpan(children: [
                        TextSpan(
                            text: '${l.speaker}  ',
                            style: T.body(13, weight: FontWeight.w700)),
                        TextSpan(text: l.text, style: T.body(13.5)),
                      ])),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _ActionItem extends StatefulWidget {
  const _ActionItem(
      {required this.wid, required this.text, required this.people});
  final String wid;
  final String text;
  final List<String> people;

  @override
  State<_ActionItem> createState() => _ActionItemState();
}

class _ActionItemState extends State<_ActionItem> {
  bool _added = false;

  @override
  Widget build(BuildContext context) {
    // "Riya: send Amendment 1" → Riya is responsible.
    final first = widget.text.split(':').first.trim();
    final who =
        widget.people.where((p) => p.split(' ').first == first).firstOrNull ??
            widget.people.first;
    final title = widget.text.contains(':')
        ? widget.text.substring(widget.text.indexOf(':') + 1).trim()
        : widget.text;
    return Card(
      elevation: 0,
      color: Hms.card,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Hms.line),
      ),
      child: ListTile(
        title: Text(title, style: T.body(14, weight: FontWeight.w600)),
        subtitle: Text(who, style: T.body(12.5, color: Hms.muted)),
        trailing: _added
            ? const Icon(Icons.check_circle, color: Hms.coveredFg)
            : TextButton(
                onPressed: () {
                  AppScope.read(context).addTask(widget.wid, title, who,
                      DateTime.now().add(const Duration(days: 3)));
                  setState(() => _added = true);
                },
                child: const Text('Make task'),
              ),
      ),
    );
  }
}

class _FlagTile extends StatefulWidget {
  const _FlagTile(
      {required this.meeting, required this.line, required this.contractId});
  final Meeting meeting;
  final TranscriptLine line;
  final String contractId;

  @override
  State<_FlagTile> createState() => _FlagTileState();
}

class _FlagTileState extends State<_FlagTile> {
  String? _holdId;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final r = s.judge(widget.contractId, widget.line.text);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: HmsCard(
        accent: _holdId == null,
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('${widget.line.speaker} · ${hm(widget.line.at)}',
                      style: T.body(12.5, color: Hms.muted)),
                ),
                VerdictBadge(r.verdict),
              ],
            ),
            const SizedBox(height: 6),
            Text('“${widget.line.text}”', style: T.body(14.5)),
            const SizedBox(height: 6),
            Text(r.clause, style: T.body(12.5, color: Hms.slate)),
            const SizedBox(height: 8),
            if (_holdId != null)
              Text('Held as $_holdId, sent for approval.',
                  style:
                      T.body(13, color: Hms.coveredFg, weight: FontWeight.w600))
            else
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                      backgroundColor: Hms.orange, foregroundColor: Hms.ink),
                  icon: const Icon(Icons.back_hand_rounded, size: 18),
                  label: Text(r.amount > 0
                      ? 'Hold it · ${inr(r.amount)}'
                      : 'Hold it · clarify'),
                  onPressed: () {
                    final h = s.holdFromTranscript(widget.meeting.workspaceId,
                        widget.line, widget.meeting);
                    setState(() => _holdId = h.id);
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Schedules an audio or video meeting in one workspace.
class ScheduleMeetingDialog extends StatefulWidget {
  const ScheduleMeetingDialog({super.key, required this.workspaceId});
  final String workspaceId;

  @override
  State<ScheduleMeetingDialog> createState() => _ScheduleMeetingDialogState();
}

class _ScheduleMeetingDialogState extends State<ScheduleMeetingDialog> {
  final _title = TextEditingController();
  DateTime _at = DateTime.now().add(const Duration(days: 1));
  TimeOfDay _time = const TimeOfDay(hour: 11, minute: 0);
  bool _video = true;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final when =
        DateTime(_at.year, _at.month, _at.day, _time.hour, _time.minute);
    return AlertDialog(
      title: Text('Schedule a meeting', style: T.display(20)),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _title,
              autofocus: true,
              decoration:
                  InputDecoration(labelText: 'Title', errorText: _error),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event_rounded),
              title: Text('${fmtDate(when)} ${when.year}'),
              onTap: () async {
                final d = await showDatePicker(
                  context: context,
                  initialDate: _at,
                  firstDate: DateTime.now(),
                  lastDate: DateTime.now().add(const Duration(days: 365)),
                );
                if (d != null) setState(() => _at = d);
              },
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.schedule_rounded),
              title: Text(hm(when)),
              onTap: () async {
                final t =
                    await showTimePicker(context: context, initialTime: _time);
                if (t != null) setState(() => _time = t);
              },
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _video,
              onChanged: (v) => setState(() => _video = v),
              title: const Text('Video'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            if (_title.text.trim().isEmpty) {
              setState(() => _error = 'Give the meeting a title');
              return;
            }
            if (when.isBefore(DateTime.now())) {
              setState(() => _error = 'Pick a time in the future');
              return;
            }
            AppScope.read(context).scheduleMeeting(
                widget.workspaceId, _title.text, when,
                video: _video);
            Navigator.pop(context);
          },
          child: const Text('Schedule'),
        ),
      ],
    );
  }
}
