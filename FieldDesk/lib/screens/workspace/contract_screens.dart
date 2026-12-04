import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../core/documents/pdf_text.dart';
import '../../data/app_state.dart';
import '../../data/contract_text.dart';
import '../../models/models.dart';
import '../../theme/colors.dart';
import '../../theme/theme.dart';
import '../../utils/format.dart';
import '../../widgets/common.dart';
import '../contract_detail_screen.dart';
import 'work_screens.dart';
import 'workspace_screen.dart';
import 'workspace_widgets.dart';

const _pad = EdgeInsets.fromLTRB(16, 4, 16, 110);

class _Section extends StatelessWidget {
  const _Section(this.title, {this.trailing});
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 22, 4, 10),
        child: Row(
          children: [
            Expanded(child: Eyebrow(title, color: Hms.slate)),
            if (trailing != null) trailing!,
          ],
        ),
      );
}

/// Green-edged quote: the words of the signed document, untouched.
class SignedQuote extends StatelessWidget {
  const SignedQuote(this.text, {super.key, this.label});
  final String text;
  final String? label;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: Hms.coveredBg.withValues(alpha: 0.5),
          border:
              const Border(left: BorderSide(color: Hms.coveredFg, width: 3)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (label != null) ...[
              Row(
                children: [
                  const Icon(Icons.verified_rounded,
                      size: 14, color: Hms.coveredFg),
                  const SizedBox(width: 5),
                  Text(label!,
                      style: T.body(12,
                          color: Hms.coveredFg, weight: FontWeight.w700)),
                ],
              ),
              const SizedBox(height: 4),
            ],
            Text(text, style: T.body(14.5, height: 1.45)),
          ],
        ),
      );
}

/// Dashed-feel violet box: anything the AI or the app inferred.
class InterpretationBox extends StatelessWidget {
  const InterpretationBox(
      {super.key, required this.title, required this.child, this.note});
  final String title;
  final String? note;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Hms.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Hms.clarifyFg.withValues(alpha: 0.5)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.auto_awesome_rounded,
                    size: 14, color: Hms.clarifyFg),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(title,
                      style: T.body(12.5,
                          color: Hms.clarifyFg, weight: FontWeight.w700)),
                ),
              ],
            ),
            Text(note ?? 'AI interpretation, not the signed text',
                style: T.body(11.5, color: Hms.muted)),
            const SizedBox(height: 8),
            child,
          ],
        ),
      );
}

// ─── Contracts tab ────────────────────────────────────────────────────────

/// Every agreement in the workspace. A workspace can hold several.
class ContractsTab extends StatelessWidget {
  const ContractsTab({super.key, required this.workspaceId});
  final String workspaceId;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final contracts = s.contractsIn(workspaceId);
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'contract',
        backgroundColor: Hms.orange,
        foregroundColor: Hms.ink,
        onPressed: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => UploadContractScreen(workspaceId: workspaceId),
        )),
        icon: const Icon(Icons.upload_file_rounded),
        label: const Text('Add contract'),
      ),
      body: ListView(
        padding: _pad,
        children: [
          _Section('Contracts · ${contracts.length}'),
          for (final c in contracts)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: HmsCard(
                padding: const EdgeInsets.all(14),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) =>
                      ContractView(workspaceId: workspaceId, contractId: c.id),
                )),
                child: Row(
                  children: [
                    InitialTile(c.initial, color: c.accent, size: 44),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(c.title,
                              style: T.body(15.5, weight: FontWeight.w700)),
                          Text(c.kindLabel,
                              style: T.body(13, color: Hms.slate)),
                          const SizedBox(height: 4),
                          Text(
                            '${s.versionsOf(c.id).first.label} · ${s.currentClauses(c.id).length} clauses · ${fmtDate(c.start)} ${c.start.year} – ${fmtDate(c.end)} ${c.end.year}'
                            '${s.openHoldsFor(c.id).isEmpty ? '' : ' · ${s.openHoldsFor(c.id).length} waiting'}',
                            style: T.body(12.5, color: Hms.muted),
                          ),
                          if (s.textOf(c.id)?.extracted ?? false)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                  'Clauses read automatically from the PDF',
                                  style: T.body(12, color: Hms.clarifyFg)),
                            ),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right_rounded, color: Hms.muted),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 4),
          Text(
            'The signed PDF is the record. Clause text, summaries and extracted responsibilities are there to help you find things and are marked when they are an interpretation.',
            style: T.body(12.5, color: Hms.muted),
          ),
        ],
      ),
    );
  }
}

// ─── One contract ─────────────────────────────────────────────────────────

class ContractView extends StatelessWidget {
  const ContractView(
      {super.key, required this.workspaceId, required this.contractId});
  final String workspaceId;
  final String contractId;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final c = s.contract(contractId);
    final text = s.textOf(c.id);
    final amendments = s.amendmentsFor(c.id);
    final versions = s.versionsOf(c.id);
    final clauses = s.currentClauses(c.id);
    final original = {for (final x in s.originalClauses(c.id)) x.ref: x.text};
    final obligations = s.obligationsOf(c.id);
    final signed = s.documents
        .where((f) => f.signedOriginal && f.contractId == c.id)
        .firstOrNull;
    final draftFile = s.documents
        .where(
            (f) => !f.signedOriginal && f.contractId == c.id && f.bytes != null)
        .firstOrNull;

    return Scaffold(
      backgroundColor: Hms.paper,
      appBar: AppBar(title: Text(c.title)),
      body: ListView(
        padding: _pad,
        children: [
          const SizedBox(height: 12),
          HmsCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Eyebrow(c.kindLabel),
                const SizedBox(height: 6),
                Text(c.name, style: T.display(22)),
                const SizedBox(height: 14),
                _Fact('Your side', '${s.org.name} · ${c.owner}'),
                _Fact('Other party', '${c.client} · ${c.clientContact}'),
                _Fact('Term',
                    '${fmtDate(c.start)} ${c.start.year} – ${fmtDate(c.end)} ${c.end.year}'),
                _Fact('Extra work', '${inr(c.ratePerHour)} / h'),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    icon: const Icon(Icons.timeline_rounded),
                    label: const Text('Timeline, money and holds'),
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => ContractDetailScreen(contractId: c.id),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          _Section('Original signed document'),
          if (signed != null || draftFile != null)
            _SignedDocCard(file: (signed ?? draftFile)!)
          else
            Text('No file attached to this contract.',
                style: T.body(13.5, color: Hms.muted)),
          _Section('Clauses in force · ${clauses.length}'),
          if (text?.extracted ?? false)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                  'Read automatically from the uploaded PDF. Check each clause against the document before relying on it.',
                  style: T.body(12.5, color: Hms.clarifyFg)),
            )
          else
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                  'The signed text plus signed amendments. Drafts count only once both sides sign.',
                  style: T.body(12.5, color: Hms.muted)),
            ),
          if (clauses.isEmpty)
            Text('No clause text recorded.',
                style: T.body(13.5, color: Hms.muted))
          else
            HmsCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (final (i, cl) in clauses.indexed) ...[
                    if (i > 0) const Divider(height: 1),
                    _ClauseTile(
                      contractId: c.id,
                      clause: cl,
                      changed: original[cl.ref] != null &&
                          original[cl.ref] != cl.text,
                      added: original[cl.ref] == null,
                    ),
                  ],
                ],
              ),
            ),
          _Section('Responsibilities & deadlines'),
          InterpretationBox(
            title: 'Extracted from the clauses · AI',
            note:
                'An interpretation of who must do what. The clause is the record.',
            child: obligations.isEmpty
                ? Text('No responsibilities found.',
                    style: T.body(13.5, color: Hms.muted))
                : Column(
                    children: [
                      for (final o in obligations)
                        _ObligationRow(contractId: c.id, o: o),
                    ],
                  ),
          ),
          _Section('Versions · ${versions.length}',
              trailing: versions.length > 1
                  ? TextButton.icon(
                      icon: const Icon(Icons.compare_arrows_rounded, size: 18),
                      label: const Text('Compare'),
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => CompareScreen(contractId: c.id),
                        ),
                      ),
                    )
                  : null),
          for (final v in versions)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(
                radius: 18,
                backgroundColor: v == versions.first ? Hms.ink : Hms.doneBg,
                child: Text(v.label,
                    style: T.body(12,
                        weight: FontWeight.w700,
                        color: v == versions.first ? Hms.paper : Hms.ink)),
              ),
              title:
                  Text(v.title, style: T.body(14.5, weight: FontWeight.w600)),
              subtitle: Text(
                  '${fmtDate(v.at)} ${v.at.year}${v == versions.first ? ' · latest' : ''}',
                  style: T.body(12.5, color: Hms.muted)),
              trailing: v.signed
                  ? const Pill('Signed', bg: Hms.coveredBg, fg: Hms.coveredFg)
                  : const Pill('Draft',
                      bg: Hms.additionalBg, fg: Hms.additionalFg),
              onTap: v.label == 'v1'
                  ? null
                  : () {
                      final n = int.parse(v.label.substring(1));
                      Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) =>
                            CompareScreen(contractId: c.id, from: n - 1, to: n),
                      ));
                    },
            ),
          _Section('Amendments & change orders · ${amendments.length}'),
          if (amendments.isEmpty)
            Text('No amendments yet. Approved holds become change orders.',
                style: T.body(13.5, color: Hms.muted))
          else
            for (final a in amendments)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: HmsCard(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(a.title,
                                style: T.body(15, weight: FontWeight.w700)),
                          ),
                          a.status == AmendmentStatus.signed
                              ? const Pill('Signed',
                                  bg: Hms.coveredBg, fg: Hms.coveredFg)
                              : const Pill('Awaiting signature',
                                  bg: Hms.additionalBg, fg: Hms.additionalFg),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(a.change, style: T.body(13.5, color: Hms.slate)),
                      const SizedBox(height: 6),
                      Text(
                        [
                          a.id,
                          fmtDay(a.at, withTime: false),
                          if (a.amount > 0) inr(a.amount),
                          if (a.changes.isNotEmpty)
                            'changes ${a.changes.map((x) => x.ref).join(', ')}',
                        ].join(' · '),
                        style: T.body(12.5, color: Hms.muted),
                      ),
                    ],
                  ),
                ),
              ),
          _Section('Summary'),
          InterpretationBox(
            title: 'Group Manager · AI summary',
            child: Text(
              '${c.scopeSummary} Extra work is billed at ${inr(c.ratePerHour)} an hour. '
              '${amendments.isEmpty ? 'Nothing has been amended.' : '${amendments.where((a) => a.status == AmendmentStatus.signed).length} signed change${amendments.length == 1 ? '' : 's'}, ${amendments.where((a) => a.status != AmendmentStatus.signed).length} waiting for signature.'} '
              '${obligations.where((o) => o.due != null).isEmpty ? '' : 'Next dated duty: ${_nextDue(obligations)}.'}',
              style: T.body(14.5),
            ),
          ),
        ],
      ),
    );
  }

  String _nextDue(List<Obligation> list) {
    final dated = list.where((o) => o.due != null).toList()
      ..sort((a, b) => a.due!.compareTo(b.due!));
    final o = dated.first;
    return '${o.party}, ${fmtDate(o.due!)} ${o.due!.year} (${o.clauseRef})';
  }
}

class _SignedDocCard extends StatelessWidget {
  const _SignedDocCard({required this.file});
  final Attachment file;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final signed = file.signedOriginal;
    return HmsCard(
      padding: const EdgeInsets.all(14),
      onTap: () => openAttachment(context, file),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 56,
            decoration: BoxDecoration(
              color: signed ? Hms.coveredBg : Hms.doneBg,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(Icons.picture_as_pdf_rounded,
                color: signed ? Hms.coveredFg : Hms.slate),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                signed
                    ? const Pill('Original signed document',
                        bg: Hms.coveredBg,
                        fg: Hms.coveredFg,
                        icon: Icons.verified_rounded)
                    : const Pill('Draft · not signed',
                        bg: Hms.additionalBg, fg: Hms.additionalFg),
                const SizedBox(height: 6),
                Text(file.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: T.body(14.5, weight: FontWeight.w600)),
                Text(
                    s.isGeneratedSample(file)
                        ? 'Demo copy generated from the recorded text'
                        : '${fileSize(file.sizeBytes)} · ${file.by} · ${fmtDay(file.at, withTime: false)}',
                    style: T.body(12, color: Hms.muted)),
              ],
            ),
          ),
          const Icon(Icons.open_in_new_rounded, color: Hms.slate),
        ],
      ),
    );
  }
}

class _ClauseTile extends StatelessWidget {
  const _ClauseTile({
    required this.contractId,
    required this.clause,
    required this.changed,
    required this.added,
  });
  final String contractId;
  final Clause clause;
  final bool changed, added;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final rel = s.relatedTo(contractId, clause.ref);
    final n = rel.messages.length +
        rel.holds.length +
        rel.tasks.length +
        rel.approvals.length;
    final pending = s
        .amendmentsTouching(contractId, clause.ref)
        .where((a) => a.status != AmendmentStatus.signed);
    return ListTile(
      onTap: () => Navigator.of(context).push(MaterialPageRoute(
        builder: (_) =>
            ClauseScreen(contractId: contractId, clauseRef: clause.ref),
      )),
      leading: SizedBox(
        width: 46,
        child: Text(clause.ref,
            style: T.body(13.5, weight: FontWeight.w700, color: Hms.ember)),
      ),
      title: Text(clause.heading.isEmpty ? clause.ref : clause.heading,
          style: T.body(14.5, weight: FontWeight.w600)),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(clause.text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: T.body(13, color: Hms.slate)),
          if (changed || added || pending.isNotEmpty || n > 0)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  if (added)
                    const Pill('Added by amendment',
                        bg: Hms.coveredBg, fg: Hms.coveredFg),
                  if (changed)
                    const Pill('Amended', bg: Hms.coveredBg, fg: Hms.coveredFg),
                  if (pending.isNotEmpty)
                    const Pill('Change proposed',
                        bg: Hms.additionalBg, fg: Hms.additionalFg),
                  if (n > 0)
                    Pill('$n related',
                        bg: Hms.doneBg,
                        fg: Hms.ink,
                        icon: Icons.forum_outlined),
                ],
              ),
            ),
        ],
      ),
      trailing: const Icon(Icons.chevron_right_rounded, color: Hms.muted),
    );
  }
}

class _ObligationRow extends StatelessWidget {
  const _ObligationRow({required this.contractId, required this.o});
  final String contractId;
  final Obligation o;

  @override
  Widget build(BuildContext context) {
    final late = o.due != null && o.due!.isBefore(DateTime.now());
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(o.party,
                    style: T.body(12.5,
                        weight: FontWeight.w700, color: Hms.clarifyFg)),
                Text(o.text, style: T.body(13.5)),
                Text(
                  [
                    if (o.due != null)
                      '${late ? 'Was due' : 'Due'} ${fmtDate(o.due!)} ${o.due!.year}',
                    if (o.dueText != null) o.dueText!,
                  ].join(' · '),
                  style: T.body(12,
                      color: late ? Hms.additionalFg : Hms.muted,
                      weight: late ? FontWeight.w700 : FontWeight.w400),
                ),
              ],
            ),
          ),
          if (o.clauseRef != null)
            TextButton(
              style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8)),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => ClauseScreen(
                    contractId: contractId, clauseRef: o.clauseRef!),
              )),
              child: Text(o.clauseRef!),
            ),
        ],
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact(this.label, this.value);
  final String label, value;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 92,
              child: Text(label, style: T.body(13, color: Hms.muted)),
            ),
            Expanded(
                child:
                    Text(value, style: T.body(13.5, weight: FontWeight.w600))),
          ],
        ),
      );
}

// ─── One clause ───────────────────────────────────────────────────────────

/// A clause: its signed words, how it changed, and every discussion that
/// refers to it.
class ClauseScreen extends StatelessWidget {
  const ClauseScreen(
      {super.key, required this.contractId, required this.clauseRef});
  final String contractId;
  final String clauseRef;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final c = s.contract(contractId);
    final wid = s.workspaceOfContract(contractId)?.id;
    final text = s.textOf(contractId);
    final original = s.originalClause(contractId, clauseRef);
    final now = s.clauseAt(contractId, clauseRef);
    final touching = s.amendmentsTouching(contractId, clauseRef);
    final rel = s.relatedTo(contractId, clauseRef);
    final heading = (now ?? original)?.heading ?? '';
    final doc = text?.docLabel ?? 'Contract';

    return Scaffold(
      backgroundColor: Hms.paper,
      appBar: AppBar(
        title: Text('$doc $clauseRef${heading.isEmpty ? '' : ' · $heading'}',
            maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: ListView(
        padding: _pad,
        children: [
          const SizedBox(height: 12),
          Text(c.name, style: T.body(13, color: Hms.muted)),
          const SizedBox(height: 10),
          if (original != null)
            SignedQuote(original.text,
                label: text?.extracted ?? false
                    ? 'As read from the uploaded PDF'
                    : 'Original signed text')
          else
            Text('Not in the original contract. Added by an amendment.',
                style: T.body(13.5, color: Hms.muted)),
          for (final a in touching) ...[
            const SizedBox(height: 12),
            _AmendedText(
              amendment: a,
              before: original?.text,
              after: a.changes.firstWhere((x) => x.ref == clauseRef).text,
            ),
          ],
          if (now == null && original != null) ...[
            const SizedBox(height: 10),
            Text('Removed by a signed amendment.',
                style: T.body(13.5, color: Hms.additionalFg)),
          ],
          _Section(
              'Related discussions · ${rel.messages.length + rel.holds.length + rel.tasks.length + rel.approvals.length}'),
          if (rel.messages.isEmpty &&
              rel.holds.isEmpty &&
              rel.tasks.isEmpty &&
              rel.approvals.isEmpty)
            Text('Nothing in this workspace refers to $clauseRef yet.',
                style: T.body(13.5, color: Hms.muted)),
          for (final h in rel.holds)
            _RelatedTile(
              icon: Icons.back_hand_rounded,
              title: '${h.id} · ${h.request}',
              subtitle:
                  '${h.status.name} · ${h.amount > 0 ? inr(h.amount) : 'no charge'}',
              onTap: wid == null
                  ? null
                  : () => Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) =>
                            ApprovalDetailScreen(workspaceId: wid, id: h.id),
                      )),
            ),
          for (final r in rel.approvals)
            _RelatedTile(
              icon: Icons.how_to_vote_outlined,
              title: '${r.id} · ${r.title}',
              subtitle: '${r.status.name} · from ${r.requestedBy}',
              onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) =>
                    ApprovalDetailScreen(workspaceId: r.workspaceId, id: r.id),
              )),
            ),
          for (final t in rel.tasks)
            _RelatedTile(
              icon: Icons.task_alt_rounded,
              title: t.title,
              subtitle: '${t.status.label} · ${t.assignee ?? c.owner}',
              onTap: wid == null
                  ? null
                  : () => Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) =>
                            TaskDetailScreen(workspaceId: wid, taskId: t.id),
                      )),
            ),
          for (final m in rel.messages.take(8))
            _RelatedTile(
              icon: m.sender == Sender.ai
                  ? Icons.auto_awesome_rounded
                  : Icons.chat_bubble_outline_rounded,
              title: '${m.name} · ${fmtDay(m.at)}',
              subtitle: m.text,
              onTap: wid == null
                  ? null
                  : () => Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => WorkspaceScreen(
                            workspaceId: wid,
                            initialTab: WorkspaceTabs.chat,
                            focusMessageId: m.id),
                      )),
            ),
          if (wid != null) ...[
            const SizedBox(height: 18),
            OutlinedButton.icon(
              icon: const Icon(Icons.auto_awesome_rounded, color: Hms.ember),
              label: const Text('Ask the Group Manager about this clause'),
              onPressed: () {
                s.askManager(
                    wid, 'What does $clauseRef ${heading.toLowerCase()} say?');
                showHmsSnack(context,
                    'Answer posted in the group chat, where everyone can see it');
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _AmendedText extends StatelessWidget {
  const _AmendedText(
      {required this.amendment, required this.before, required this.after});
  final Amendment amendment;
  final String? before;
  final String? after;

  @override
  Widget build(BuildContext context) {
    final signed = amendment.status == AmendmentStatus.signed;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Hms.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: signed ? Hms.coveredFg : Hms.orange),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(amendment.title,
                    style: T.body(13.5, weight: FontWeight.w700)),
              ),
              signed
                  ? const Pill('Signed · in force',
                      bg: Hms.coveredBg, fg: Hms.coveredFg)
                  : const Pill('Proposed · not signed',
                      bg: Hms.additionalBg, fg: Hms.additionalFg),
            ],
          ),
          const SizedBox(height: 8),
          if (after == null)
            Text('Removes this clause.', style: T.body(14))
          else
            DiffText(before ?? '', after!),
        ],
      ),
    );
  }
}

/// Word-level change: removed words struck through, added words underlined.
class DiffText extends StatelessWidget {
  const DiffText(this.before, this.after, {super.key});
  final String before, after;

  @override
  Widget build(BuildContext context) {
    final base = T.body(14.5, height: 1.45);
    return Text.rich(TextSpan(style: base, children: [
      for (final p in diffWords(before, after)) ...[
        TextSpan(
          text: p.text,
          style: switch (p.op) {
            DiffOp.same => null,
            DiffOp.removed => base.copyWith(
                color: Hms.additionalFg,
                decoration: TextDecoration.lineThrough,
                backgroundColor: Hms.additionalBg),
            DiffOp.added => base.copyWith(
                color: Hms.coveredFg,
                fontWeight: FontWeight.w700,
                decoration: TextDecoration.underline,
                backgroundColor: Hms.coveredBg),
          },
          semanticsLabel: switch (p.op) {
            DiffOp.same => null,
            DiffOp.removed => 'removed: ${p.text}',
            DiffOp.added => 'added: ${p.text}',
          },
        ),
        const TextSpan(text: ' '),
      ],
    ]));
  }
}

class _RelatedTile extends StatelessWidget {
  const _RelatedTile(
      {required this.icon,
      required this.title,
      required this.subtitle,
      this.onTap});
  final IconData icon;
  final String title, subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Card(
        elevation: 0,
        color: Hms.card,
        margin: const EdgeInsets.only(bottom: 8),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: Hms.line),
        ),
        child: ListTile(
          onTap: onTap,
          leading: Icon(icon, color: Hms.ember),
          title: Text(title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: T.body(14, weight: FontWeight.w600)),
          subtitle: Text(subtitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: T.body(12.5, color: Hms.slate)),
        ),
      );
}

// ─── Compare versions ─────────────────────────────────────────────────────

class CompareScreen extends StatefulWidget {
  const CompareScreen(
      {super.key, required this.contractId, this.from, this.to});
  final String contractId;
  final int? from;
  final int? to;

  @override
  State<CompareScreen> createState() => _CompareScreenState();
}

class _CompareScreenState extends State<CompareScreen> {
  late int _from;
  late int _to;
  bool _showSame = false;

  @override
  void initState() {
    super.initState();
    final n = AppScope.read(context).versionsOf(widget.contractId).length;
    _to = widget.to ?? n;
    _from = widget.from ?? 1;
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final versions =
        s.versionsOf(widget.contractId).reversed.toList(); // v1 first
    final diffs = compareClauses(
      s.clausesAtVersion(widget.contractId, _from),
      s.clausesAtVersion(widget.contractId, _to),
    );
    final changed =
        diffs.where((d) => d.kind != ClauseDiffKind.unchanged).toList();
    final same = diffs.length - changed.length;
    final toSigned = versions[_to - 1].signed;

    DropdownButtonFormField<int> pick(
            String label, int value, ValueChanged<int> on) =>
        DropdownButtonFormField<int>(
          initialValue: value,
          isExpanded: true,
          decoration: InputDecoration(labelText: label, isDense: true),
          items: [
            for (var i = 0; i < versions.length; i++)
              DropdownMenuItem(
                value: i + 1,
                child: Text('${versions[i].label} · ${versions[i].title}',
                    overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (v) => setState(() => on(v ?? value)),
        );

    return Scaffold(
      backgroundColor: Hms.paper,
      appBar: AppBar(title: const Text('Compare versions')),
      body: ListView(
        padding: _pad,
        children: [
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: pick('From', _from, (v) => _from = v)),
              const SizedBox(width: 10),
              Expanded(child: pick('To', _to, (v) => _to = v)),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Compares the recorded clause text. The signed PDFs remain the legal record.',
            style: T.body(12.5, color: Hms.muted),
          ),
          if (!toSigned)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Pill(
                  '${versions[_to - 1].label} is a draft, not signed yet',
                  bg: Hms.additionalBg,
                  fg: Hms.additionalFg,
                  icon: Icons.draw_outlined),
            ),
          _Section('${changed.length} change${changed.length == 1 ? '' : 's'}'),
          if (_from == _to)
            Text('Pick two different versions.',
                style: T.body(13.5, color: Hms.muted))
          else if (changed.isEmpty)
            Text('No clause text changed between these versions.',
                style: T.body(13.5, color: Hms.muted)),
          for (final d in changed) _DiffCard(d),
          if (same > 0 && _from != _to) ...[
            const SizedBox(height: 6),
            TextButton(
              onPressed: () => setState(() => _showSame = !_showSame),
              child: Text(_showSame
                  ? 'Hide unchanged clauses'
                  : 'Show $same unchanged clause${same == 1 ? '' : 's'}'),
            ),
            if (_showSame)
              for (final d
                  in diffs.where((d) => d.kind == ClauseDiffKind.unchanged))
                _DiffCard(d),
          ],
        ],
      ),
    );
  }
}

class _DiffCard extends StatelessWidget {
  const _DiffCard(this.d);
  final ClauseDiff d;

  @override
  Widget build(BuildContext context) {
    final (label, bg, fg) = switch (d.kind) {
      ClauseDiffKind.changed => ('Changed', Hms.additionalBg, Hms.additionalFg),
      ClauseDiffKind.added => ('Added', Hms.coveredBg, Hms.coveredFg),
      ClauseDiffKind.removed => ('Removed', Hms.doneBg, Hms.slate),
      ClauseDiffKind.unchanged => ('Same', Hms.doneBg, Hms.slate),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: HmsCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(d.ref,
                    style: T.body(13.5,
                        weight: FontWeight.w700, color: Hms.ember)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(d.heading,
                      style: T.body(14, weight: FontWeight.w600)),
                ),
                Pill(label, bg: bg, fg: fg),
              ],
            ),
            const SizedBox(height: 8),
            switch (d.kind) {
              ClauseDiffKind.changed => DiffText(d.before!, d.after!),
              ClauseDiffKind.added => DiffText('', d.after!),
              ClauseDiffKind.removed => DiffText(d.before!, ''),
              ClauseDiffKind.unchanged =>
                Text(d.after!, style: T.body(14, color: Hms.slate)),
            },
          ],
        ),
      ),
    );
  }
}

// ─── Upload a contract ────────────────────────────────────────────────────

class UploadContractScreen extends StatefulWidget {
  const UploadContractScreen({super.key, required this.workspaceId});
  final String workspaceId;

  @override
  State<UploadContractScreen> createState() => _UploadContractScreenState();
}

class _UploadContractScreenState extends State<UploadContractScreen> {
  final _title = TextEditingController();
  final _rate = TextEditingController(text: '2500');
  final _form = GlobalKey<FormState>();
  String? _fileName;
  Uint8List? _bytes;
  ContractText? _text;
  bool _reading = false;
  String? _error;
  String? _counterparty;
  String _kind = 'Statement of work';
  DateTime _start = DateTime.now();
  DateTime _end = DateTime.now().add(const Duration(days: 180));
  bool _signed = true;

  static const _kinds = [
    'Statement of work',
    'Retainer',
    'Support agreement',
    'Milestone agreement',
    'Vendor contract',
    'Master services agreement',
  ];

  @override
  void dispose() {
    _title.dispose();
    _rate.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    try {
      final f = await FilePicker.pickFile(
          type: FileType.custom, allowedExtensions: const ['pdf']);
      if (f == null) return;
      final bytes = await f.readAsBytes();
      setState(() {
        _fileName = f.name;
        _bytes = bytes;
        _reading = true;
        _error = null;
        _text = null;
        if (_title.text.isEmpty) {
          _title.text =
              f.name.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '');
        }
      });
      final raw = await readPdfText(bytes, name: f.name);
      _apply(raw);
    } catch (_) {
      setState(() {
        _reading = false;
        _error =
            'Could not read that PDF. It may be password-protected or damaged.';
      });
    }
  }

  void _apply(String raw) {
    final s = AppScope.read(context);
    final text = extractContractText(raw, docLabel: _kind.split(' ').first);
    final parties = extractParties(text.clauses);
    final orgs = s
        .ws(widget.workspaceId)
        .organizations
        .where((o) => o != s.org.name)
        .toList();
    String? match;
    for (final p in parties.values) {
      match ??=
          orgs.where((o) => o.toLowerCase() == p.toLowerCase()).firstOrNull;
    }
    final dates = [
      for (final c in text.clauses)
        if (RegExp(r'term|period|duration|commence', caseSensitive: false)
            .hasMatch('${c.heading} ${c.text}'))
          ...RegExp(r'\d{1,2}\s+[A-Za-z]+\s+\d{4}')
              .allMatches(c.text)
              .map((m) => parseDate(m.group(0)!))
              .whereType<DateTime>(),
    ];
    setState(() {
      _reading = false;
      _text = text;
      _counterparty = match ?? _counterparty;
      if (dates.length >= 2) {
        _start = dates[0];
        _end = dates[1];
      }
      if (raw.trim().isEmpty) {
        _error =
            'No text found. It may be a scanned image. You can still add it, but no clauses will be listed.';
      }
    });
  }

  void _save() {
    if (!_form.currentState!.validate() || _bytes == null) return;
    final s = AppScope.read(context);
    final c = s.uploadContract(
      wid: widget.workspaceId,
      title: _title.text,
      counterparty: _counterparty!,
      kind: _kind,
      start: _start,
      end: _end,
      ratePerHour: int.tryParse(_rate.text.replaceAll(',', '')) ?? 0,
      fileName: _fileName!,
      bytes: _bytes!,
      text: _text ?? extractContractText(''),
      signed: _signed,
    );
    Navigator.of(context).pushReplacement(MaterialPageRoute(
      builder: (_) =>
          ContractView(workspaceId: widget.workspaceId, contractId: c.id),
    ));
  }

  Future<void> _date(bool start) async {
    final d = await showDatePicker(
      context: context,
      initialDate: start ? _start : _end,
      firstDate: DateTime(2015),
      lastDate: DateTime(2040),
    );
    if (d != null) setState(() => start ? _start = d : _end = d);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final orgs = s
        .ws(widget.workspaceId)
        .organizations
        .where((o) => o != s.org.name)
        .toList();
    final text = _text;

    return Scaffold(
      backgroundColor: Hms.paper,
      appBar: AppBar(title: const Text('Add a contract')),
      body: Form(
        key: _form,
        child: ListView(
          padding: _pad,
          children: [
            const SizedBox(height: 12),
            HmsCard(
              onTap: _reading ? null : _pick,
              child: Row(
                children: [
                  Icon(
                      _bytes == null
                          ? Icons.upload_file_rounded
                          : Icons.picture_as_pdf_rounded,
                      size: 36,
                      color: Hms.ember),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_fileName ?? 'Choose the contract PDF',
                            style: T.body(15, weight: FontWeight.w700)),
                        Text(
                            _bytes == null
                                ? 'It is read on this device to list its clauses.'
                                : '${fileSize(_bytes!.length)} · tap to choose another',
                            style: T.body(12.5, color: Hms.muted)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (_reading)
              const Padding(
                padding: EdgeInsets.all(20),
                child: Center(child: CircularProgressIndicator()),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child:
                    Text(_error!, style: T.body(13, color: Hms.additionalFg)),
              ),
            if (_bytes != null && !_reading) ...[
              _Section('Details'),
              TextFormField(
                controller: _title,
                decoration: const InputDecoration(labelText: 'Contract name'),
                validator: (v) =>
                    (v ?? '').trim().isEmpty ? 'Give it a name' : null,
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _counterparty,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Other party'),
                items: [
                  for (final o in orgs)
                    DropdownMenuItem(value: o, child: Text(o)),
                ],
                validator: (v) => v == null
                    ? (orgs.isEmpty
                        ? 'Invite the other organization to this workspace first'
                        : 'Choose the other party')
                    : null,
                onChanged: (v) => setState(() => _counterparty = v),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _kind,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Type'),
                items: [
                  for (final k in _kinds)
                    DropdownMenuItem(value: k, child: Text(k)),
                ],
                onChanged: (v) => setState(() => _kind = v ?? _kind),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      title:
                          Text('Starts', style: T.body(12.5, color: Hms.muted)),
                      subtitle: Text('${fmtDate(_start)} ${_start.year}',
                          style: T.body(15, weight: FontWeight.w600)),
                      onTap: () => _date(true),
                    ),
                  ),
                  Expanded(
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      title:
                          Text('Ends', style: T.body(12.5, color: Hms.muted)),
                      subtitle: Text('${fmtDate(_end)} ${_end.year}',
                          style: T.body(15, weight: FontWeight.w600)),
                      onTap: () => _date(false),
                    ),
                  ),
                ],
              ),
              TextFormField(
                controller: _rate,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'Rate for extra work (₹ per hour)'),
                validator: (v) =>
                    int.tryParse((v ?? '').replaceAll(',', '')) == null
                        ? 'Enter a number'
                        : null,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _signed,
                onChanged: (v) => setState(() => _signed = v),
                title: const Text('This is the signed version'),
                subtitle: Text(
                    _signed
                        ? 'Marked as the original signed document. Every party in the workspace can open it.'
                        : 'Added as a draft. Scope checks still use it, but it is labelled unsigned.',
                    style: T.body(12.5, color: Hms.muted)),
              ),
              if (text != null) ...[
                _Section('What we found'),
                InterpretationBox(
                  title: 'Read automatically from the PDF',
                  note:
                      'Check these against the document. The PDF is the record.',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                          '${text.clauses.length} clauses · ${text.obligations.length} responsibilities',
                          style: T.body(14, weight: FontWeight.w700)),
                      const SizedBox(height: 8),
                      for (final c in text.clauses.take(6))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(
                              '${c.ref} ${c.heading.isEmpty ? '' : '${c.heading}: '}${c.text}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: T.body(13)),
                        ),
                      if (text.clauses.length > 6)
                        Text('and ${text.clauses.length - 6} more',
                            style: T.body(12.5, color: Hms.muted)),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 20),
              HmsButton('Add to workspace',
                  icon: Icons.check_rounded, onPressed: _save),
            ],
          ],
        ),
      ),
    );
  }
}
