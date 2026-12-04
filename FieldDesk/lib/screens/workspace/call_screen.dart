import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/auth/session_controller.dart';
import '../../core/calls/call_session.dart';
import '../../core/calls/livekit_call.dart';
import '../../data/app_state.dart';
import '../../models/models.dart';
import '../../theme/colors.dart';
import '../../theme/theme.dart';
import '../../utils/format.dart';
import 'meeting_screens.dart';

/// Opens the pre-join screen for a new call, or for the call already live
/// in this workspace.
void openCall(BuildContext context, String workspaceId, {required bool video}) {
  Navigator.of(context).push(MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => PreJoinScreen(workspaceId: workspaceId, video: video),
  ));
}

/// Builds the right session: LiveKit when a backend is configured,
/// otherwise the on-device demo.
CallSession createCallSession(BuildContext context, String wid,
    {required bool video, required bool aiInvited}) {
  final s = AppScope.read(context);
  CallSuggestion? analyze(TranscriptLine line) {
    if (line.isAi || !AppState.looksLikeRequest(line.text)) return null;
    final c = s.primaryContract(wid);
    final r = s.judge(c.id, line.text);
    if (r.verdict == Verdict.covered) return null;
    final ref = RegExp(r'§[\w.]+').firstMatch(r.clause)?.group(0);
    return CallSuggestion(
      text: r.verdict == Verdict.additional
          ? '${line.speaker} asked for something outside the contract (about ${fmtHours(r.hours)}, ${inr(r.amount)}). Hold it after the call?'
          : '${line.speaker} asked for something the contract does not cover. Clarify before starting.',
      evidence: r.clause,
      clauseRef: ref,
      request: line.text,
      at: line.at,
    );
  }

  if (hmsApiUrl.isNotEmpty) {
    final session = SessionScope.read(context);
    return LiveKitCallSession(
      analyze: analyze,
      grant: () => fetchCallGrant(
        workspaceId: wid,
        bearer: session.bearer,
        video: video,
        aiInvited: aiInvited,
      ),
    );
  }
  final others = [
    for (final p in s.ws(wid).participants)
      if (!p.isMe && !p.invited) (p.name, p.org),
  ].take(3).toList();
  return DemoCallSession(
    me: 'You',
    others: others,
    aiInvited: aiInvited,
    analyze: analyze,
  );
}

// ─── Before joining ───────────────────────────────────────────────────────

class PreJoinScreen extends StatefulWidget {
  const PreJoinScreen(
      {super.key, required this.workspaceId, required this.video});
  final String workspaceId;
  final bool video;

  @override
  State<PreJoinScreen> createState() => _PreJoinScreenState();
}

class _PreJoinScreenState extends State<PreJoinScreen> {
  bool _mic = true;
  late bool _cam = widget.video;
  bool _ai = true;
  bool _consent = false;

  void _join() {
    final s = AppScope.read(context);
    final live = s.activeCalls[widget.workspaceId];
    final ai = live?.aiInvited ?? _ai;
    final video = live?.video ?? widget.video;
    s.startCall(widget.workspaceId, video: video, aiInvited: ai);
    final session = createCallSession(context, widget.workspaceId,
        video: video, aiInvited: ai);
    Navigator.of(context).pushReplacement(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => CallScreen(
        workspaceId: widget.workspaceId,
        session: session,
        video: video,
        mic: _mic,
        cam: _cam,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final w = s.ws(widget.workspaceId);
    final live = s.activeCalls[w.id];
    final aiOn = live?.aiInvited ?? _ai;
    final needsConsent = live != null && live.aiInvited;
    final canJoin = !needsConsent || _consent;

    return Scaffold(
      backgroundColor: Hms.ink,
      appBar: AppBar(
        backgroundColor: Hms.ink,
        foregroundColor: Hms.paper,
        title: Text(live != null
            ? 'Join call'
            : (widget.video ? 'Video call' : 'Audio call')),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 30),
        children: [
          Text(w.name, style: T.display(24, color: Hms.paper)),
          const SizedBox(height: 4),
          Text(
            live != null
                ? 'Live now · started by ${live.startedBy} at ${hm(live.startedAt)}'
                : 'Everyone in the workspace is invited: ${s.membersFor(w.id)}',
            style: T.body(13.5, color: Hms.fog),
          ),
          const SizedBox(height: 20),
          Container(
            height: 180,
            decoration: BoxDecoration(
              color: Hms.ink2,
              borderRadius: BorderRadius.circular(20),
            ),
            alignment: Alignment.center,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(_cam ? Icons.videocam_rounded : Icons.videocam_off_rounded,
                    color: _cam ? Hms.orange : Hms.mist, size: 40),
                const SizedBox(height: 8),
                Text(_cam ? 'Camera on when you join' : 'Camera off',
                    style: T.body(13.5, color: Hms.fog)),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _Toggle(
                  icon: _mic ? Icons.mic_rounded : Icons.mic_off_rounded,
                  label: _mic ? 'Mic on' : 'Mic off',
                  on: _mic,
                  onTap: () => setState(() => _mic = !_mic),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _Toggle(
                  icon: _cam
                      ? Icons.videocam_rounded
                      : Icons.videocam_off_rounded,
                  label: _cam ? 'Camera on' : 'Camera off',
                  on: _cam,
                  onTap: () => setState(() => _cam = !_cam),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'The first time, your phone asks for microphone${_cam ? ' and camera' : ''} access. You can change this later in Settings.',
            style: T.body(12.5, color: Hms.mist),
          ),
          const SizedBox(height: 22),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Hms.ink2,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: aiOn ? Hms.orange : Hms.ink3),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.record_voice_over_rounded,
                        color: Hms.orange, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text('Group Manager notes (AI)',
                          style: T.body(15,
                              color: Hms.paper, weight: FontWeight.w700)),
                    ),
                    if (live == null)
                      Switch(
                        value: _ai,
                        activeThumbColor: Hms.orange,
                        onChanged: (v) => setState(() => _ai = v),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  aiOn
                      ? 'The Group Manager joins as an AI participant. It transcribes what is said, flags requests that may be outside the contract and writes a summary afterwards. Everyone sees the AI badge for the whole call, and the transcript is shared with this workspace.'
                      : 'No AI in this call. There will be no transcript and no summary.',
                  style: T.body(13, color: Hms.fog),
                ),
                if (needsConsent)
                  Material(
                    type: MaterialType.transparency,
                    child: CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: _consent,
                      activeColor: Hms.orange,
                      onChanged: (v) => setState(() => _consent = v ?? false),
                      title: Text('I understand this call is transcribed by AI',
                          style: T.body(13.5, color: Hms.paper)),
                    ),
                  ),
              ],
            ),
          ),
          if (hmsApiUrl.isEmpty) ...[
            const SizedBox(height: 14),
            Text(
              'Demo call: no audio or video leaves this device. Connect a call service to use real calls.',
              style: T.body(12.5, color: Hms.mist),
            ),
          ],
          const SizedBox(height: 22),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: Hms.orange,
              foregroundColor: Hms.ink,
              minimumSize: const Size.fromHeight(54),
            ),
            onPressed: canJoin ? _join : null,
            icon: const Icon(Icons.call_rounded),
            label: Text(live != null ? 'Join call' : 'Start call',
                style: T.body(16, weight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }
}

class _Toggle extends StatelessWidget {
  const _Toggle(
      {required this.icon,
      required this.label,
      required this.on,
      required this.onTap});
  final IconData icon;
  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: on ? Hms.ink3 : Hms.ink2,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, color: on ? Hms.paper : Hms.mist),
                const SizedBox(width: 8),
                Text(label,
                    style: T.body(14, color: on ? Hms.paper : Hms.mist)),
              ],
            ),
          ),
        ),
      );
}

// ─── In the call ──────────────────────────────────────────────────────────

class CallScreen extends StatefulWidget {
  const CallScreen({
    super.key,
    required this.workspaceId,
    required this.session,
    required this.video,
    required this.mic,
    required this.cam,
  });
  final String workspaceId;
  final CallSession session;
  final bool video, mic, cam;

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> {
  CallSession get call => widget.session;
  Timer? _clock;
  bool _panel = false;
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    call.addListener(_changed);
    call.join(mic: widget.mic, cam: widget.cam);
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _clock?.cancel();
    call.removeListener(_changed);
    call.dispose();
    super.dispose();
  }

  Future<void> _leave() async {
    if (_leaving) return;
    _leaving = true;
    final s = AppScope.read(context);
    final started = call.connectedAt;
    final attendees = [
      for (final p in call.peers)
        if (!p.isAi) p.name,
    ];
    await call.leave();
    final m = s.endCall(
      widget.workspaceId,
      length:
          started == null ? Duration.zero : DateTime.now().difference(started),
      transcript: List.of(call.transcript),
      attendees: attendees.isEmpty ? ['You'] : attendees,
    );
    if (!mounted) return;
    Navigator.of(context).pushReplacement(MaterialPageRoute(
      builder: (_) => MeetingDetailScreen(
          meetingId: m.id,
          justEnded: true,
          suggestions: List.of(call.suggestions)),
    ));
  }

  String get _timer {
    final c = call.connectedAt;
    if (c == null) return 'Connecting…';
    final d = DateTime.now().difference(c);
    return '${d.inMinutes.toString().padLeft(2, '0')}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final w = s.ws(widget.workspaceId);
    final peers = call.peers;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        backgroundColor: Hms.ink,
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(w.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: T.body(16,
                                  color: Hms.paper, weight: FontWeight.w700)),
                          Text(
                              '${widget.video ? 'Video' : 'Audio'} · $_timer · ${peers.where((p) => !p.isAi).length} in call',
                              style: T.body(12.5, color: Hms.mist)),
                        ],
                      ),
                    ),
                    if (call.aiPresent) const _AiBadge(),
                    if (call.isDemo)
                      PopupMenuButton<String>(
                        tooltip: 'Demo controls',
                        iconColor: Hms.paper,
                        onSelected: (_) =>
                            (call as DemoCallSession).simulateDrop(),
                        itemBuilder: (_) => const [
                          PopupMenuItem(
                              value: 'drop',
                              child: Text('Simulate a network drop')),
                        ],
                      ),
                  ],
                ),
              ),
              if (call.isDemo)
                _Banner(
                  color: Hms.ink3,
                  icon: Icons.science_outlined,
                  text:
                      'Demo call: no audio or video is sent. People, network and speech are simulated.',
                ),
              if (call.phase == CallPhase.reconnecting)
                const _Banner(
                  color: Hms.additionalFg,
                  icon: Icons.wifi_off_rounded,
                  text: 'Connection lost. Reconnecting…',
                  spinner: true,
                ),
              if (call.error != null)
                _Banner(
                  color: Hms.additionalFg,
                  icon: Icons.error_outline_rounded,
                  text: call.error!,
                ),
              Expanded(
                child: call.phase == CallPhase.failed
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('Could not join the call.',
                                style: T.body(16, color: Hms.paper)),
                            const SizedBox(height: 12),
                            FilledButton(
                              onPressed: () =>
                                  call.join(mic: widget.mic, cam: widget.cam),
                              child: const Text('Try again'),
                            ),
                          ],
                        ),
                      )
                    : peers.isEmpty
                        ? Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const CircularProgressIndicator(
                                    color: Hms.orange),
                                const SizedBox(height: 14),
                                Text('Connecting…',
                                    style: T.body(14, color: Hms.fog)),
                              ],
                            ),
                          )
                        : GridView.count(
                            padding: const EdgeInsets.all(12),
                            crossAxisCount: peers.length <= 2 ? 1 : 2,
                            childAspectRatio: peers.length <= 2 ? 1.6 : 0.95,
                            mainAxisSpacing: 10,
                            crossAxisSpacing: 10,
                            children: [
                              for (final p in peers)
                                _PeerTile(peer: p, video: call.videoView(p)),
                            ],
                          ),
              ),
              if (_panel) _LivePanel(call: call, workspaceId: w.id),
              _Controls(
                mic: call.micOn,
                cam: call.camOn,
                panel: _panel,
                transcriptCount: call.transcript.length,
                suggestionCount: call.suggestions.length,
                onMic: () => call.setMic(!call.micOn),
                onCam: () => call.setCam(!call.camOn),
                onPanel: () => setState(() => _panel = !_panel),
                onLeave: _leave,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AiBadge extends StatelessWidget {
  const _AiBadge();

  @override
  Widget build(BuildContext context) => Tooltip(
        message: 'The Group Manager (AI) is in this call and transcribing',
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: Hms.orange,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.fiber_manual_record, size: 10, color: Hms.ink),
              const SizedBox(width: 5),
              Text('AI notes on',
                  style: T.body(12, color: Hms.ink, weight: FontWeight.w800)),
            ],
          ),
        ),
      );
}

class _Banner extends StatelessWidget {
  const _Banner(
      {required this.color,
      required this.icon,
      required this.text,
      this.spinner = false});
  final Color color;
  final IconData icon;
  final String text;
  final bool spinner;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            spinner
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Hms.paper))
                : Icon(icon, size: 16, color: Hms.paper),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: T.body(12.5, color: Hms.paper))),
          ],
        ),
      );
}

class _PeerTile extends StatelessWidget {
  const _PeerTile({required this.peer, this.video});
  final CallPeer peer;
  final Widget? video;

  @override
  Widget build(BuildContext context) {
    final p = peer;
    final border = p.isAi
        ? Hms.orange
        : p.speaking
            ? Hms.coveredBg
            : Colors.transparent;
    return Container(
      decoration: BoxDecoration(
        color: p.isAi ? Hms.ink3 : Hms.ink2,
        borderRadius: BorderRadius.circular(18),
        border:
            Border.all(color: border, width: p.speaking || p.isAi ? 2.5 : 0),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          if (video != null)
            Positioned.fill(child: video!)
          else
            Center(
              child: p.isAi
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.auto_awesome_rounded,
                            color: Hms.orange, size: 36),
                        const SizedBox(height: 6),
                        Text('Transcribing', style: T.body(12, color: Hms.fog)),
                      ],
                    )
                  : CircleAvatar(
                      radius: 32,
                      backgroundColor: Hms.shade2,
                      child: Text(
                          p.name.isEmpty ? '?' : p.name[0].toUpperCase(),
                          style: T.display(26, color: Hms.paper)),
                    ),
            ),
          if (!p.isAi && p.camOn && video == null)
            Positioned(
              top: 8,
              right: 8,
              child: Icon(Icons.videocam_rounded, size: 16, color: Hms.mist),
            ),
          Positioned(
            left: 8,
            right: 8,
            bottom: 8,
            child: Row(
              children: [
                if (!p.isAi)
                  Icon(p.micOn ? Icons.mic_rounded : Icons.mic_off_rounded,
                      size: 16, color: p.micOn ? Hms.paper : Hms.additionalBg),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    p.isAi
                        ? 'Group Manager · AI'
                        : (p.isLocal ? 'You' : p.name),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: T.body(12.5,
                        color: p.isAi ? Hms.orange : Hms.paper,
                        weight: FontWeight.w700),
                  ),
                ),
                if (!p.isAi) QualityBars(p.quality),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Four bars, like a phone's signal meter, plus a spoken label.
class QualityBars extends StatelessWidget {
  const QualityBars(this.q, {super.key});
  final NetQuality q;

  @override
  Widget build(BuildContext context) {
    final (n, color, label) = switch (q) {
      NetQuality.excellent => (4, Hms.coveredBg, 'Excellent connection'),
      NetQuality.good => (3, Hms.coveredBg, 'Good connection'),
      NetQuality.poor => (1, Hms.orange, 'Poor connection'),
      NetQuality.lost => (0, Hms.additionalBg, 'Connection lost'),
      NetQuality.unknown => (2, Hms.mist, 'Connection unknown'),
    };
    return Tooltip(
      message: label,
      child: Semantics(
        label: label,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (var i = 0; i < 4; i++)
              Container(
                width: 3,
                height: 4.0 + i * 3,
                margin: const EdgeInsets.only(left: 2),
                decoration: BoxDecoration(
                  color: i < n ? color : Hms.shade1,
                  borderRadius: BorderRadius.circular(1),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _LivePanel extends StatelessWidget {
  const _LivePanel({required this.call, required this.workspaceId});
  final CallSession call;
  final String workspaceId;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 260,
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      decoration: BoxDecoration(
        color: Hms.card,
        borderRadius: BorderRadius.circular(18),
      ),
      child: DefaultTabController(
        length: 2,
        child: Column(
          children: [
            TabBar(
              labelColor: Hms.ink,
              indicatorColor: Hms.orange,
              tabs: [
                Tab(text: 'Transcript · ${call.transcript.length}'),
                Tab(text: 'Suggestions · ${call.suggestions.length}'),
              ],
            ),
            Expanded(
              child: TabBarView(
                children: [
                  !call.aiPresent && call.transcript.isEmpty
                      ? _PanelEmpty(
                          'No transcript. The Group Manager is not in this call.')
                      : call.transcript.isEmpty
                          ? _PanelEmpty(
                              'Listening… lines appear as people speak.')
                          : ListView.builder(
                              reverse: true,
                              padding: const EdgeInsets.all(12),
                              itemCount: call.transcript.length,
                              itemBuilder: (_, i) {
                                final l = call
                                    .transcript[call.transcript.length - 1 - i];
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: Text.rich(TextSpan(children: [
                                    TextSpan(
                                        text: '${l.speaker}  ',
                                        style: T.body(12.5,
                                            weight: FontWeight.w700,
                                            color:
                                                l.isAi ? Hms.ember : Hms.ink)),
                                    TextSpan(text: l.text, style: T.body(13.5)),
                                  ])),
                                );
                              },
                            ),
                  call.suggestions.isEmpty
                      ? _PanelEmpty(
                          'Nothing flagged yet. The Group Manager checks requests against the contract as they are said.')
                      : ListView(
                          padding: const EdgeInsets.all(12),
                          children: [
                            for (final sg in call.suggestions.reversed)
                              Container(
                                margin: const EdgeInsets.only(bottom: 8),
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: Hms.paper,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: Hms.orange),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('Group Manager · AI suggestion',
                                        style: T.body(11.5,
                                            color: Hms.ember,
                                            weight: FontWeight.w700)),
                                    const SizedBox(height: 4),
                                    Text(sg.text, style: T.body(13.5)),
                                    if (sg.evidence != null) ...[
                                      const SizedBox(height: 4),
                                      Text('Evidence: ${sg.evidence}',
                                          style: T.body(12, color: Hms.slate)),
                                    ],
                                  ],
                                ),
                              ),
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

class _PanelEmpty extends StatelessWidget {
  const _PanelEmpty(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Text(text,
              textAlign: TextAlign.center, style: T.body(13, color: Hms.muted)),
        ),
      );
}

class _Controls extends StatelessWidget {
  const _Controls({
    required this.mic,
    required this.cam,
    required this.panel,
    required this.transcriptCount,
    required this.suggestionCount,
    required this.onMic,
    required this.onCam,
    required this.onPanel,
    required this.onLeave,
  });
  final bool mic, cam, panel;
  final int transcriptCount, suggestionCount;
  final VoidCallback onMic, onCam, onPanel, onLeave;

  @override
  Widget build(BuildContext context) {
    Widget btn(IconData icon, String tip, VoidCallback on,
            {bool active = false, Color? bg, int badge = 0}) =>
        Badge(
          isLabelVisible: badge > 0,
          label: Text('$badge'),
          backgroundColor: Hms.orange,
          textColor: Hms.ink,
          child: IconButton.filled(
            tooltip: tip,
            iconSize: 26,
            style: IconButton.styleFrom(
              backgroundColor: bg ?? (active ? Hms.paper : Hms.ink3),
              foregroundColor: bg != null
                  ? Hms.paper
                  : active
                      ? Hms.ink
                      : Hms.paper,
              minimumSize: const Size(58, 58),
            ),
            icon: Icon(icon),
            onPressed: on,
          ),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          btn(mic ? Icons.mic_rounded : Icons.mic_off_rounded,
              mic ? 'Mute' : 'Unmute', onMic,
              active: !mic),
          btn(cam ? Icons.videocam_rounded : Icons.videocam_off_rounded,
              cam ? 'Turn camera off' : 'Turn camera on', onCam,
              active: !cam),
          btn(Icons.subtitles_outlined, 'Transcript and suggestions', onPanel,
              active: panel, badge: panel ? 0 : suggestionCount),
          btn(Icons.call_end_rounded, 'Leave', onLeave, bg: Hms.additionalFg),
        ],
      ),
    );
  }
}
