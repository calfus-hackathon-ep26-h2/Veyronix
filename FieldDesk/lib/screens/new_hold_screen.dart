import 'package:flutter/material.dart';

import '../data/app_state.dart';
import '../models/models.dart';
import '../theme/colors.dart';
import '../theme/theme.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import 'client_approval_screen.dart';

/// Team app "Hold it": evidence → Scope Judge → send for approval.
/// Three taps from anywhere.
class NewHoldScreen extends StatefulWidget {
  const NewHoldScreen({super.key, this.contractId});
  final String? contractId;

  @override
  State<NewHoldScreen> createState() => _NewHoldScreenState();
}

class _NewHoldScreenState extends State<NewHoldScreen> {
  late String _contractId = widget.contractId ?? 'acme';
  final _text = TextEditingController();
  String _lastText = '';
  final Set<String> _evidence = {'Client email', 'Screen sketch'};
  bool _voiceRecorded = false;
  bool _recording = false;
  bool _judging = false;
  JudgeResult? _result;

  static const _tiles = [
    ('Client email', Icons.mail_outline_rounded, Hms.shade1),
    ('Screen sketch', Icons.draw_outlined, Hms.shade2),
    ('Photo', Icons.photo_camera_outlined, Hms.shade3),
  ];

  @override
  void initState() {
    super.initState();
    _text.addListener(() {
      // Only react to text edits, not cursor moves.
      if (!mounted || _text.text == _lastText) return;
      _lastText = _text.text;
      setState(() => _result = null);
    });
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _recordVoice() async {
    setState(() => _recording = true);
    await Future<void>.delayed(const Duration(milliseconds: 1400));
    if (!mounted) return;
    if (_text.text.trim().isEmpty) {
      _text.text = 'Client wants a referrals screen before launch';
    }
    setState(() {
      _recording = false;
      _voiceRecorded = true;
    });
  }

  Future<void> _judge() async {
    FocusScope.of(context).unfocus();
    setState(() => _judging = true);
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    if (!mounted) return;
    final r = AppScope.read(context).judge(_contractId, _text.text);
    setState(() {
      _judging = false;
      _result = r;
    });
  }

  void _holdIt() {
    final s = AppScope.read(context);
    final r = _result!;
    final h = s.addHold(
      contractId: _contractId,
      request: _text.text,
      result: r,
      evidence: [..._evidence, if (_voiceRecorded) 'Voice note 0:09'],
    );
    if (r.verdict == Verdict.covered) {
      showHmsSnack(context, 'Logged as covered. Go ahead with the work.');
      Navigator.pop(context);
      return;
    }
    showHmsSnack(context, 'Held. Approval link sent to the client.',
        icon: Icons.back_hand_rounded);
    Navigator.of(context).pushReplacement(MaterialPageRoute(
      builder: (_) => ClientApprovalScreen(holdId: h.id, preview: true),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final c = s.contract(_contractId);
    final canJudge = _text.text.trim().length > 3 && !_judging;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Hms.ink,
        foregroundColor: Hms.paper,
        toolbarHeight: 76,
        leadingWidth: 64,
        leading: Padding(
          padding: const EdgeInsets.only(left: 12),
          child: IconButton.filled(
            style: IconButton.styleFrom(backgroundColor: Hms.ink2),
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.chevron_left_rounded, color: Hms.paper),
          ),
        ),
        title: InkWell(
          onTap:
              widget.contractId == null ? () => _pickContract(context) : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('${s.org.name} · ${c.client}',
                      style: T.body(13, color: Hms.fog)),
                  if (widget.contractId == null)
                    const Icon(Icons.expand_more_rounded,
                        size: 18, color: Hms.fog),
                ],
              ),
              Text(c.title, style: T.display(20, color: Hms.paper)),
            ],
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
        children: [
          const Eyebrow('1 · Evidence'),
          const SizedBox(height: 12),
          Row(
            children: [
              for (var i = 0; i < _tiles.length; i++) ...[
                if (i > 0) const SizedBox(width: 10),
                Expanded(
                  child: EvidenceTile(
                    label: _tiles[i].$1,
                    icon: _tiles[i].$2,
                    shade: _tiles[i].$3,
                    selected: _evidence.contains(_tiles[i].$1),
                    onTap: () => setState(() {
                      final k = _tiles[i].$1;
                      _evidence.contains(k)
                          ? _evidence.remove(k)
                          : _evidence.add(k);
                    }),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          _VoiceNote(
            recorded: _voiceRecorded,
            recording: _recording,
            onTap: _recording ? null : _recordVoice,
          ),
          const SizedBox(height: 24),
          const Eyebrow('2 · What did they ask for?'),
          const SizedBox(height: 12),
          TextField(
            controller: _text,
            minLines: 2,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            style: T.body(16),
            decoration: const InputDecoration(
              hintText: 'e.g. “Can you just add a small blog section?”',
            ),
          ),
          const SizedBox(height: 14),
          if (_result == null)
            HmsButton(
              _judging ? 'Checking the contract…' : 'Ask Scope Judge',
              kind: BtnKind.ink,
              icon: _judging ? null : Icons.balance_rounded,
              onPressed: canJudge ? _judge : null,
            ),
          if (_judging) ...[
            const SizedBox(height: 14),
            const LinearProgressIndicator(
              minHeight: 4,
              backgroundColor: Hms.line,
              borderRadius: BorderRadius.all(Radius.circular(4)),
            ),
          ],
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            transitionBuilder: (child, anim) => FadeTransition(
              opacity: anim,
              child: SlideTransition(
                position: Tween(begin: const Offset(0, 0.06), end: Offset.zero)
                    .animate(anim),
                child: child,
              ),
            ),
            child: _result == null
                ? const SizedBox.shrink()
                : Padding(
                    key: ValueKey(_result),
                    padding: const EdgeInsets.only(top: 4),
                    child: _JudgeCard(result: _result!),
                  ),
          ),
        ],
      ),
      bottomNavigationBar: _result == null
          ? null
          : SafeArea(
              minimum: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  switch (_result!.verdict) {
                    Verdict.covered => HmsButton('Log it as covered',
                        kind: BtnKind.ink, onPressed: _holdIt),
                    Verdict.additional => HmsButton(
                        'Hold it · send for approval',
                        onPressed: _holdIt),
                    Verdict.clarify =>
                      HmsButton('Hold it · ask the client', onPressed: _holdIt),
                  },
                  const SizedBox(height: 10),
                  Text(
                    _result!.verdict == Verdict.covered
                        ? 'Covered by the contract. Go ahead.'
                        : 'Don’t start the extra work until it’s approved.',
                    style: T.body(14, color: Hms.slate),
                  ),
                ],
              ),
            ),
    );
  }

  void _pickContract(BuildContext context) {
    final s = AppScope.read(context);
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Which contract?', style: T.display(22)),
              const SizedBox(height: 8),
              for (final c in s.contracts)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: InitialTile(c.initial, color: c.accent, size: 38),
                  title:
                      Text(c.name, style: T.body(15, weight: FontWeight.w600)),
                  subtitle: Text(c.meta, style: T.body(13, color: Hms.slate)),
                  trailing: c.id == _contractId
                      ? const Icon(Icons.check_rounded, color: Hms.ember)
                      : null,
                  onTap: () {
                    setState(() {
                      _contractId = c.id;
                      _result = null;
                    });
                    Navigator.pop(ctx);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _VoiceNote extends StatelessWidget {
  const _VoiceNote(
      {required this.recorded, required this.recording, required this.onTap});
  final bool recorded;
  final bool recording;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return HmsCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: recording ? Hms.orange : Hms.paper,
              shape: BoxShape.circle,
            ),
            child: Icon(
                recording ? Icons.graphic_eq_rounded : Icons.mic_none_rounded,
                color: Hms.ink,
                size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: recording
                ? Text('Listening…', style: T.body(15, color: Hms.slate))
                : recorded
                    ? Text.rich(TextSpan(
                        style: T.body(15, weight: FontWeight.w500),
                        children: [
                          const TextSpan(
                              text:
                                  '“Client wants a referrals screen before launch.” '),
                          TextSpan(
                              text: '0:09 · transcribed',
                              style: T.body(15, color: Hms.slate)),
                        ],
                      ))
                    : Text('Tap to add a voice note',
                        style: T.body(15, color: Hms.slate)),
          ),
        ],
      ),
    );
  }
}

class _JudgeCard extends StatelessWidget {
  const _JudgeCard({required this.result});
  final JudgeResult result;

  @override
  Widget build(BuildContext context) {
    final r = result;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: HmsCard(
        accent: true,
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(child: Eyebrow('Scope Judge')),
                VerdictBadge(r.verdict, large: true),
              ],
            ),
            const SizedBox(height: 14),
            Text(r.clause, style: T.body(16, color: Hms.slate, height: 1.5)),
            const SizedBox(height: 6),
            Text(r.reason, style: T.body(15, weight: FontWeight.w600)),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Divider(height: 1, color: Hms.line),
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (r.hours > 0)
                        Text('${fmtHours(r.hours)} at the agreed rate card',
                            style: T.body(14, color: Hms.slate)),
                      Text('Goes to: ${r.goesTo}',
                          style: T.body(14, color: Hms.slate)),
                      const SizedBox(height: 6),
                      Text('Confidence ${r.confidence}% · from rate card 2026',
                          style: T.body(13, color: Hms.muted)),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                if (r.amount > 0)
                  Flexible(child: Money(r.amount, size: 32))
                else
                  Text(r.verdict == Verdict.covered ? '₹ 0' : '—',
                      style: T.display(32)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
