import 'package:flutter/material.dart';

import '../data/app_state.dart';
import '../models/models.dart';
import '../theme/colors.dart';
import '../theme/theme.dart';
import '../utils/format.dart';
import 'workspace/evidence.dart';
import 'workspace/workspace_screen.dart';

/// Your private AI. Answers from every workspace you can see and never
/// posts in a group chat. Styled in violet so it is never confused with a
/// workspace's Group Manager (orange).
class PersonalAssistantScreen extends StatefulWidget {
  const PersonalAssistantScreen({super.key, this.initialQuestion});
  final String? initialQuestion;

  @override
  State<PersonalAssistantScreen> createState() =>
      _PersonalAssistantScreenState();
}

class _PersonalAssistantScreenState extends State<PersonalAssistantScreen> {
  final _input = TextEditingController();

  static const _starters = [
    'What do I need to do this week?',
    'What is waiting for approval?',
    'Analyse my invoices',
    'Summarise the last meeting',
    'What did we decide about the launch?',
    'Where do I have unread messages?',
    'What meetings are coming up?',
  ];

  @override
  void initState() {
    super.initState();
    final q = widget.initialQuestion;
    if (q != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) AppScope.read(context).askPersonal(q);
      });
    }
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _ask([String? text]) {
    final q = text ?? _input.text;
    if (q.trim().isEmpty) return;
    AppScope.read(context).askPersonal(q);
    _input.clear();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final thread = s.assistantThread;

    return Scaffold(
      backgroundColor: Hms.paper,
      appBar: AppBar(
        backgroundColor: Hms.clarifyFg,
        foregroundColor: Colors.white,
        title: Row(
          children: [
            const Icon(Icons.auto_awesome_rounded),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Personal Assistant',
                    style: T.body(16,
                        color: Colors.white, weight: FontWeight.w700)),
                Text('Private to you',
                    style: T.body(12, color: Colors.white70)),
              ],
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            color: Hms.clarifyBg,
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: Row(
              children: [
                const Icon(Icons.lock_outline_rounded,
                    size: 16, color: Hms.clarifyFg),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Only you see this conversation. It reads the ${s.myWorkspaces.length} workspaces you belong to in ${s.org.name}, and never posts in them. Group Managers never see it.',
                    style: T.body(12.5, color: Hms.clarifyFg),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: thread.isEmpty
                ? ListView(
                    padding: const EdgeInsets.all(20),
                    children: [
                      Text('Ask about anything across your workspaces',
                          style: T.display(20)),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final q in _starters)
                            ActionChip(
                              label: Text(q),
                              onPressed: () => _ask(q),
                            ),
                        ],
                      ),
                    ],
                  )
                : ListView.builder(
                    reverse: true,
                    padding: const EdgeInsets.all(12),
                    itemCount: thread.length,
                    itemBuilder: (_, i) => _Turn(thread[thread.length - 1 - i]),
                  ),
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
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _ask(),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: Hms.paper,
                      hintText: 'Ask your assistant',
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 12),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: const BorderSide(color: Hms.clarifyFg),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: const BorderSide(color: Hms.clarifyBg),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  tooltip: 'Ask',
                  style: IconButton.styleFrom(
                      backgroundColor: Hms.clarifyFg,
                      foregroundColor: Colors.white),
                  icon: const Icon(Icons.arrow_upward_rounded),
                  onPressed: _ask,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Turn extends StatelessWidget {
  const _Turn(this.t);
  final AssistantTurn t;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final width = (MediaQuery.sizeOf(context).width * 0.84).clamp(0.0, 560.0);
    if (t.fromMe) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          constraints: BoxConstraints(maxWidth: width),
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          decoration: BoxDecoration(
            color: Hms.ink,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Text(t.text, style: T.body(15, color: Hms.paper)),
        ),
      );
    }
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(maxWidth: width),
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        decoration: BoxDecoration(
          color: Hms.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Hms.clarifyFg, width: 1.4),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const AssistantLabel(AssistantKind.personal),
            const SizedBox(height: 6),
            Text(t.text, style: T.body(15)),
            if (t.answer != null && t.answer!.refs.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('Sources', style: T.body(11.5, color: Hms.muted)),
              const SizedBox(height: 4),
              EvidenceChips(t.answer!.refs),
            ] else if (t.sources.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final name in t.sources)
                    ActionChip(
                      avatar: const Icon(Icons.workspaces_outline, size: 16),
                      label: Text(name),
                      visualDensity: VisualDensity.compact,
                      onPressed: () {
                        final w = s.myWorkspaces
                            .where((w) => w.name == name)
                            .firstOrNull;
                        if (w == null) return;
                        Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => WorkspaceScreen(workspaceId: w.id),
                        ));
                      },
                    ),
                ],
              ),
            ],
            if (t.answer != null) AnswerFeedback(t.answer!),
            const SizedBox(height: 4),
            Text(hm(t.at), style: T.body(11, color: Hms.muted)),
          ],
        ),
      ),
    );
  }
}
