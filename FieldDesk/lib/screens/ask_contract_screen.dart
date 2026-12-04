import 'package:flutter/material.dart';

import '../data/app_state.dart';
import '../models/models.dart';
import '../theme/colors.dart';
import '../theme/theme.dart';
import '../widgets/common.dart';

/// Ask the Contract: questions, answered with sources.
class AskContractScreen extends StatefulWidget {
  const AskContractScreen({super.key, required this.contractId});
  final String contractId;

  @override
  State<AskContractScreen> createState() => _AskContractScreenState();
}

class _Msg {
  const _Msg.user(this.text)
      : fromUser = true,
        answer = null;
  const _Msg.bot(AskAnswer a)
      : fromUser = false,
        text = '',
        answer = a;
  final bool fromUser;
  final String text;
  final AskAnswer? answer;
}

class _AskContractScreenState extends State<AskContractScreen> {
  final _controller = TextEditingController();
  final _scroll = ScrollController();
  final _messages = <_Msg>[];
  bool _thinking = false;

  static const _suggestions = [
    'Are design revisions included?',
    'How many screens are in scope?',
    'When is the next payment due?',
    'What is the bug-fix SLA?',
    'Why did launch move?',
  ];

  @override
  void dispose() {
    _controller.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send(String q) async {
    final text = q.trim();
    if (text.isEmpty || _thinking) return;
    _controller.clear();
    setState(() {
      _messages.add(_Msg.user(text));
      _thinking = true;
    });
    _toBottom();
    await Future<void>.delayed(const Duration(milliseconds: 700));
    if (!mounted) return;
    final a = AppScope.read(context).ask(widget.contractId, text);
    setState(() {
      _messages.add(_Msg.bot(a));
      _thinking = false;
    });
    _toBottom();
  }

  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = AppScope.of(context).contract(widget.contractId);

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
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('ASK THE CONTRACT',
                style: T.eyebrow(color: Hms.orange, size: 11)),
            const SizedBox(height: 2),
            Text(c.name, style: T.display(19, color: Hms.paper)),
          ],
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
              children: [
                if (_messages.isEmpty) ...[
                  Text('Questions, with sources.', style: T.display(28)),
                  const SizedBox(height: 6),
                  Text(
                      'Every answer shows the clause it came from. No “maybe”.',
                      style: T.body(15, color: Hms.slate)),
                  const SizedBox(height: 20),
                  for (final q in _suggestions)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: HmsCard(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 14),
                        onTap: () => _send(q),
                        child: Row(
                          children: [
                            Expanded(
                                child: Text(q,
                                    style:
                                        T.body(15, weight: FontWeight.w500))),
                            const Icon(Icons.arrow_outward_rounded,
                                size: 18, color: Hms.ember),
                          ],
                        ),
                      ),
                    ),
                ],
                for (final m in _messages)
                  m.fromUser ? _UserBubble(m.text) : _AnswerCard(m.answer!),
                if (_thinking)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(
                      children: [
                        const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Hms.ember),
                        ),
                        const SizedBox(width: 10),
                        Text('Reading the contract…',
                            style: T.body(14, color: Hms.slate)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _controller,
                    textInputAction: TextInputAction.send,
                    onSubmitted: _send,
                    style: T.body(15),
                    decoration: const InputDecoration(
                      hintText: 'Ask anything about this contract',
                      prefixIcon: Icon(Icons.search_rounded, color: Hms.muted),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                IconButton.filled(
                  style: IconButton.styleFrom(
                    backgroundColor: Hms.orange,
                    foregroundColor: Hms.ink,
                    minimumSize: const Size(52, 52),
                  ),
                  onPressed: () => _send(_controller.text),
                  icon: const Icon(Icons.arrow_upward_rounded),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _UserBubble extends StatelessWidget {
  const _UserBubble(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.only(bottom: 12, left: 48),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: const BoxDecoration(
            color: Hms.ink,
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(20),
              topRight: Radius.circular(20),
              bottomLeft: Radius.circular(20),
              bottomRight: Radius.circular(6),
            ),
          ),
          child: Text(text, style: T.body(15, color: Hms.paper)),
        ),
      );
}

class _AnswerCard extends StatelessWidget {
  const _AnswerCard(this.answer);
  final AskAnswer answer;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 16, right: 24),
        child: HmsCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(child: Eyebrow('From the contract')),
                  if (answer.verdict != null) VerdictBadge(answer.verdict!),
                ],
              ),
              const SizedBox(height: 10),
              Text(answer.text, style: T.body(16, weight: FontWeight.w500)),
              if (answer.source != null) ...[
                const SizedBox(height: 12),
                Pill(answer.source!,
                    bg: Hms.paper,
                    fg: Hms.ink,
                    icon: Icons.bookmark_outline_rounded),
              ],
            ],
          ),
        ),
      );
}
