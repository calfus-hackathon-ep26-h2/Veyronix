import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/models.dart';

// ─── Clause text for the sample contracts ─────────────────────────────────

/// The recorded text of each sample contract (the original signed version).
/// Amendments in sample_data change these clauses.
Map<String, ContractText> sampleContractTexts(List<Contract> contracts) {
  final out = <String, ContractText>{};
  for (final c in contracts) {
    final clauses = switch (c.id) {
      'acme' => const [
          Clause('§1', 'Parties',
              'This Statement of Work is between Acme Corp (the Client) and Pixel & Co (the Agency).'),
          Clause('§2.1', 'Term',
              'Work runs from 1 September 2026 to 28 February 2027.'),
          Clause('§2.2', 'Launch',
              'The Agency will launch the website and app by 15 December 2026.'),
          Clause('§3.1', 'Fees',
              'The fixed fee is ₹14,40,000, paid in three milestones.'),
          Clause('§3.2', 'Payment',
              'The Client shall pay each invoice within 15 days of receipt.'),
          Clause('§3.3', 'Extra work',
              'Work outside this SOW is billed at ₹3,000 per hour, and only after written approval.'),
          Clause('§4.1', 'Deliverables',
              'The Agency will deliver a design system and the screens in §4.2.'),
          Clause('§4.2', 'Screens',
              'Design and build of six (6) screens as listed in Annex A.'),
          Clause(
              '§4.3', 'Revisions', 'Two (2) rounds of revisions per screen.'),
          Clause('§5.1', 'Client content',
              'The Client shall provide all page content by 1 December 2026.'),
          Clause('§5.2', 'Feedback',
              'The Client shall give feedback within 5 working days of each delivery.'),
          Clause('§6', 'Change requests',
              'Any change to scope must be agreed in writing before work starts.'),
          Clause('§7', 'Intellectual property',
              'Intellectual property passes to the Client on full payment.'),
          Clause('§8', 'Termination',
              'Either party may end this SOW with 30 days written notice.'),
        ],
      'bluepeak' => const [
          Clause('§1', 'Parties',
              'This retainer is between Bluepeak Freight (the Client) and Pixel & Co (the Agency).'),
          Clause('§2.1', 'Monthly hours',
              'Up to thirty-two (32) hours of brand design per month.'),
          Clause('§2.2', 'Fee', 'The monthly fee is ₹80,000.'),
          Clause('§2.3', 'Revisions', 'Revisions count against monthly hours.'),
          Clause('§2.4', 'Overage',
              'Hours above the cap are billed at ₹2,500 per hour, and only after written approval.'),
          Clause('§3', 'Reporting',
              'The Agency will send an hours report by the 1st of each month.'),
          Clause('§4', 'Payment',
              'The Client shall pay each invoice within 30 days of receipt.'),
        ],
      _ => _genericClauses(c),
    };
    out[c.id] = ContractText(
      docLabel: _docLabel(c.scopeClause),
      clauses: clauses,
    );
  }
  return out;
}

String _docLabel(String clause) {
  final i = clause.indexOf('§');
  return i <= 0 ? 'Contract' : clause.substring(0, i).trim();
}

/// "SOW §4.2: “Design…”" → (§4.2, Design…)
(String, String)? _splitClause(String full) {
  final m = RegExp(r'(§[\w.]+)\s*:\s*(.+)$').firstMatch(full);
  if (m == null) return null;
  final text = m.group(2)!.replaceAll(RegExp(r'[“”"]'), '').trim();
  return (m.group(1)!, text);
}

List<Clause> _genericClauses(Contract c) {
  final scope = _splitClause(c.scopeClause);
  final rev = _splitClause(c.revisionClause);
  return [
    Clause('§1', 'Parties',
        'This agreement is between ${c.client} (the Client) and Pixel & Co (the Agency).'),
    if (scope != null) Clause(scope.$1, 'Scope', scope.$2),
    if (rev != null && rev.$1 != scope?.$1) Clause(rev.$1, 'Changes', rev.$2),
    Clause('§5', 'Rate',
        'Extra work is billed at ₹${_thousands(c.ratePerHour)} per hour, and only after written approval.'),
    const Clause('§6', 'Payment',
        'The Client shall pay each invoice within 15 days of receipt.'),
    const Clause('§7', 'Termination',
        'Either party may end this agreement with 30 days written notice.'),
  ];
}

String _thousands(int n) {
  final s = n.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

// ─── Versions ─────────────────────────────────────────────────────────────

/// The clauses after applying [changes] in order to [base].
List<Clause> applyChanges(List<Clause> base, Iterable<Amendment> changes) {
  final list = [...base];
  for (final a in changes) {
    for (final ch in a.changes) {
      final i = list.indexWhere((c) => c.ref == ch.ref);
      if (ch.text == null) {
        if (i >= 0) list.removeAt(i);
      } else if (i >= 0) {
        list[i] = Clause(ch.ref, ch.heading ?? list[i].heading, ch.text!);
      } else {
        // New clause: put it after the clause it extends (§4.2a after §4.2).
        final parent = list.lastIndexWhere((c) => ch.ref.startsWith(c.ref));
        list.insert(parent < 0 ? list.length : parent + 1,
            Clause(ch.ref, ch.heading ?? 'Added', ch.text!));
      }
    }
  }
  return list;
}

enum DiffOp { same, added, removed }

class DiffPart {
  const DiffPart(this.op, this.text);
  final DiffOp op;
  final String text;
}

/// Word-level difference between two texts (longest common subsequence).
List<DiffPart> diffWords(String a, String b) {
  final x = a.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  final y = b.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  final n = x.length, m = y.length;
  final lcs = List.generate(n + 1, (_) => List.filled(m + 1, 0));
  for (var i = n - 1; i >= 0; i--) {
    for (var j = m - 1; j >= 0; j--) {
      lcs[i][j] = x[i] == y[j]
          ? lcs[i + 1][j + 1] + 1
          : (lcs[i + 1][j] > lcs[i][j + 1] ? lcs[i + 1][j] : lcs[i][j + 1]);
    }
  }
  final out = <DiffPart>[];
  void push(DiffOp op, String w) {
    if (out.isNotEmpty && out.last.op == op) {
      out[out.length - 1] = DiffPart(op, '${out.last.text} $w');
    } else {
      out.add(DiffPart(op, w));
    }
  }

  var i = 0, j = 0;
  while (i < n && j < m) {
    if (x[i] == y[j]) {
      push(DiffOp.same, x[i]);
      i++;
      j++;
    } else if (lcs[i + 1][j] >= lcs[i][j + 1]) {
      push(DiffOp.removed, x[i++]);
    } else {
      push(DiffOp.added, y[j++]);
    }
  }
  while (i < n) {
    push(DiffOp.removed, x[i++]);
  }
  while (j < m) {
    push(DiffOp.added, y[j++]);
  }
  return out;
}

enum ClauseDiffKind { unchanged, changed, added, removed }

class ClauseDiff {
  const ClauseDiff(this.kind, this.ref, this.heading, this.before, this.after);
  final ClauseDiffKind kind;
  final String ref;
  final String heading;
  final String? before;
  final String? after;
}

/// Clause-by-clause comparison of two versions.
List<ClauseDiff> compareClauses(List<Clause> from, List<Clause> to) {
  final out = <ClauseDiff>[];
  final toByRef = {for (final c in to) c.ref: c};
  final fromRefs = from.map((c) => c.ref).toSet();
  for (final c in from) {
    final t = toByRef[c.ref];
    if (t == null) {
      out.add(
          ClauseDiff(ClauseDiffKind.removed, c.ref, c.heading, c.text, null));
    } else {
      out.add(ClauseDiff(
          t.text == c.text ? ClauseDiffKind.unchanged : ClauseDiffKind.changed,
          c.ref,
          t.heading,
          c.text,
          t.text));
    }
  }
  for (var i = 0; i < to.length; i++) {
    final c = to[i];
    if (fromRefs.contains(c.ref)) continue;
    // Keep added clauses next to their neighbour from the newer version.
    final prev = i == 0 ? null : to[i - 1].ref;
    final at = prev == null ? 0 : out.indexWhere((d) => d.ref == prev) + 1;
    out.insert(at <= 0 ? out.length : at,
        ClauseDiff(ClauseDiffKind.added, c.ref, c.heading, null, c.text));
  }
  return out;
}

// ─── Extraction from plain text (uploaded PDFs) ───────────────────────────

const _months = [
  'january',
  'february',
  'march',
  'april',
  'may',
  'june',
  'july',
  'august',
  'september',
  'october',
  'november',
  'december'
];

/// Splits contract text into numbered clauses. Falls back to paragraphs
/// when the document has no numbering.
List<Clause> extractClauses(String raw) {
  final lines = raw
      .replaceAll('\r', '')
      .split('\n')
      .map((l) => l.trim())
      .where((l) =>
          l.isNotEmpty &&
          !RegExp(r'^page \d+ of \d+$', caseSensitive: false).hasMatch(l))
      .toList();
  final head = RegExp(
      r'^(?:§\s*|section\s+|clause\s+)?(\d{1,2}(?:\.\d{1,2}){0,3}[a-z]?)[.)]?\s+(.+)$',
      caseSensitive: false);
  final out = <Clause>[];
  String? ref;
  String heading = '';
  final body = StringBuffer();

  void flush() {
    if (ref == null) return;
    final text = body.toString().trim();
    if (text.isNotEmpty || heading.isNotEmpty) {
      out.add(Clause('§$ref', heading, text.isEmpty ? heading : text));
    }
    body.clear();
  }

  for (final l in lines) {
    // The signature block ends the clauses.
    if (RegExp(r'^(signed|signatures?|in witness whereof)\b',
                caseSensitive: false)
            .hasMatch(l) &&
        l.length < 40) {
      break;
    }
    final m = head.firstMatch(l);
    // Ignore things like "15 days" or "2026" that start a wrapped line.
    final looksLikeHeading = m != null &&
        !RegExp(r'^\d{3,}').hasMatch(l) &&
        !RegExp(r'^\d+\s+(days?|hours?|weeks?|months?|working)\b',
                caseSensitive: false)
            .hasMatch(l) &&
        !RegExp(r'^\d+\s+(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)',
                caseSensitive: false)
            .hasMatch(l);
    if (looksLikeHeading) {
      flush();
      ref = m.group(1);
      final rest = m.group(2)!.trim();
      // "4.2 Screens: Design and build…" or "4.2 Screens" + body below.
      final colon = rest.indexOf(RegExp(r'[:—–]'));
      if (colon > 0 && colon < 40) {
        heading = rest.substring(0, colon).trim();
        body.write(rest.substring(colon + 1).trim());
      } else if (rest.length <= 40 && !rest.endsWith('.')) {
        heading = rest;
      } else {
        heading = '';
        body.write(rest);
      }
    } else if (ref != null) {
      if (body.isNotEmpty) body.write(' ');
      body.write(l);
    }
  }
  flush();
  if (out.isNotEmpty) return out;

  final paras = raw
      .split(RegExp(r'\n\s*\n'))
      .map((p) => p.replaceAll(RegExp(r'\s+'), ' ').trim())
      .where((p) => p.length > 20)
      .toList();
  return [
    for (var i = 0; i < paras.length; i++) Clause('¶${i + 1}', '', paras[i])
  ];
}

/// "between Acme Corp (the Client) and Pixel & Co (the Agency)" →
/// {Client: Acme Corp, Agency: Pixel & Co}
Map<String, String> extractParties(List<Clause> clauses) {
  final out = <String, String>{};
  final re = RegExp(
      r"([A-Z][\w&.,' -]{1,60}?)\s*\((?:the\s+)?[“\x22]?([A-Z]\w+)[”\x22]?\)");
  for (final c in clauses.take(4)) {
    for (final m in re.allMatches(c.text)) {
      var name = m.group(1)!.trim();
      name = name.replaceFirst(
          RegExp(r'^(?:.*\b(?:between|and|by)\s+)', caseSensitive: false), '');
      out[m.group(2)!] = name.trim();
    }
  }
  return out;
}

/// Who must do what, and by when: sentences with shall / will / must.
List<Obligation> extractObligations(List<Clause> clauses,
    {Map<String, String>? parties, DateTime? now}) {
  final roles = parties ?? extractParties(clauses);
  final out = <Obligation>[];
  final who = RegExp(
      r'^(?:The\s+)?(Client|Agency|Supplier|Vendor|Contractor|Provider|Customer|Consultant|Integrator|Company|Either party|Each party|Both parties)\b.*?\b(shall|will|must|agrees to)\b',
      caseSensitive: false);
  for (final c in clauses) {
    if (c.ref == '§1') continue;
    for (final sentence in c.text.split(RegExp(r'(?<=[.;])\s+'))) {
      final s = sentence.trim();
      final m = who.firstMatch(s);
      if (m == null) continue;
      final role = m.group(1)!;
      final key = role[0].toUpperCase() + role.substring(1).toLowerCase();
      final party = roles[key] ?? key;
      final due = parseDate(s);
      final within = RegExp(r'within\s+(\d+)\s+(working days|days|hours|weeks)',
              caseSensitive: false)
          .firstMatch(s);
      final monthly = RegExp(r'(by the \w+ of each month|each month|monthly)',
              caseSensitive: false)
          .firstMatch(s);
      out.add(Obligation(
        party: party,
        text: s.endsWith('.') ? s.substring(0, s.length - 1) : s,
        due: due,
        dueText: due != null
            ? null
            : within != null
                ? 'within ${within.group(1)} ${within.group(2)}'
                : monthly?.group(1),
        clauseRef: c.ref,
      ));
    }
  }
  return out;
}

/// Finds a date like "15 December 2026", "December 15, 2026" or "15/12/2026".
DateTime? parseDate(String s) {
  final t = s.toLowerCase();
  final m1 =
      RegExp(r'(\d{1,2})(?:st|nd|rd|th)?\s+([a-z]+)\s+(\d{4})').firstMatch(t);
  if (m1 != null) {
    final mi = _monthIndex(m1.group(2)!);
    if (mi != null) {
      return DateTime(int.parse(m1.group(3)!), mi, int.parse(m1.group(1)!));
    }
  }
  final m2 =
      RegExp(r'([a-z]+)\s+(\d{1,2})(?:st|nd|rd|th)?,?\s+(\d{4})').firstMatch(t);
  if (m2 != null) {
    final mi = _monthIndex(m2.group(1)!);
    if (mi != null) {
      return DateTime(int.parse(m2.group(3)!), mi, int.parse(m2.group(2)!));
    }
  }
  final m3 = RegExp(r'\b(\d{1,2})/(\d{1,2})/(\d{4})\b').firstMatch(t);
  if (m3 != null) {
    final d = int.parse(m3.group(1)!), mo = int.parse(m3.group(2)!);
    if (mo >= 1 && mo <= 12 && d >= 1 && d <= 31) {
      return DateTime(int.parse(m3.group(3)!), mo, d);
    }
  }
  return null;
}

int? _monthIndex(String word) {
  for (var i = 0; i < _months.length; i++) {
    if (word.length >= 3 && _months[i].startsWith(word)) return i + 1;
  }
  return null;
}

/// Reads plain text into a [ContractText] marked as extracted.
ContractText extractContractText(String raw, {String docLabel = 'Contract'}) {
  final clauses = extractClauses(raw);
  return ContractText(
    docLabel: docLabel,
    clauses: clauses,
    obligations: extractObligations(clauses),
    extracted: true,
  );
}

/// Clauses whose words overlap the question most. Used by the assistants.
List<(Clause, int)> searchClauses(List<Clause> clauses, String question) {
  final words = keywords(question);
  if (words.isEmpty) return const [];
  final scored = <(Clause, int)>[];
  for (final c in clauses) {
    final hay = keywords('${c.heading} ${c.text}');
    var score = 0;
    for (final w in words) {
      if (hay.contains(w)) score += 2;
      if (c.heading.toLowerCase().startsWith(w)) score += 1;
    }
    if (question.contains(c.ref)) score += 5;
    if (score > 0) scored.add((c, score));
  }
  scored.sort((a, b) => b.$2.compareTo(a.$2));
  return scored;
}

const _stop = {
  'the',
  'a',
  'an',
  'and',
  'or',
  'of',
  'to',
  'in',
  'on',
  'for',
  'is',
  'are',
  'was',
  'were',
  'be',
  'it',
  'this',
  'that',
  'what',
  'which',
  'who',
  'how',
  'when',
  'do',
  'does',
  'did',
  'we',
  'our',
  'us',
  'you',
  'your',
  'i',
  'my',
  'me',
  'can',
  'could',
  'should',
  'would',
  'about',
  'with',
  'there',
  'any',
  'say',
  'says',
  'said',
  'contract',
  'agreement',
  'clause',
  'tell',
  'by',
  'per',
  'at',
  'from',
  'get',
  'have',
  'has',
  'much',
  'many',
  'its',
  'if',
  'all',
  'after',
  'before',
  'only',
  'will',
  'shall',
  'must',
  'not',
};

/// Lower-case content words with a light plural stem.
Set<String> keywords(String text) => {
      for (final w in text.toLowerCase().split(RegExp(r'[^a-z0-9§.]+')))
        if (w.length > 2 && !_stop.contains(w))
          w.endsWith('s') && w.length > 4 ? w.substring(0, w.length - 1) : w,
    };

// ─── PDF ──────────────────────────────────────────────────────────────────

/// The built-in PDF fonts only cover Latin-1.
String _latin(String s) => s
    .replaceAll('₹', 'INR ')
    .replaceAll(RegExp('[“”]'), '"')
    .replaceAll(RegExp('[‘’]'), "'")
    .replaceAll(RegExp('[–—]'), '-')
    .replaceAll('…', '...')
    .replaceAll('·', '-');

/// Renders a contract as a PDF. Used for the sample documents, which have
/// no real file behind them.
Future<Uint8List> buildContractPdf({
  required String title,
  required String subtitle,
  required List<Clause> clauses,
  required List<String> signatories,
  required DateTime signedOn,
}) {
  final doc = pw.Document(title: _latin(title), author: 'HoldMyScope demo');
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(48),
    footer: (ctx) => pw.Align(
      alignment: pw.Alignment.centerRight,
      child: pw.Text('Page ${ctx.pageNumber} of ${ctx.pagesCount}',
          style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600)),
    ),
    build: (ctx) => [
      pw.Text(_latin(title),
          style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold)),
      pw.SizedBox(height: 4),
      pw.Text(_latin(subtitle),
          style: const pw.TextStyle(fontSize: 11, color: PdfColors.grey700)),
      pw.SizedBox(height: 18),
      for (final c in clauses) ...[
        pw.Text(_latin('${c.ref.replaceAll('§', '')} ${c.heading}'.trim()),
            style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 3),
        pw.Text(_latin(c.text), style: const pw.TextStyle(fontSize: 11)),
        pw.SizedBox(height: 10),
      ],
      pw.SizedBox(height: 24),
      pw.Text('Signed', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
      pw.SizedBox(height: 6),
      for (final s in signatories)
        pw.Text(
            _latin(
                '$s - ${signedOn.day} ${_months[signedOn.month - 1][0].toUpperCase()}${_months[signedOn.month - 1].substring(1)} ${signedOn.year}'),
            style: const pw.TextStyle(fontSize: 11)),
    ],
  ));
  return doc.save();
}
