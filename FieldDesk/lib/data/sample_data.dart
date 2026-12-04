import 'package:flutter/material.dart' show Color, Icons;

import '../models/models.dart';
import '../theme/colors.dart';
import 'app_state.dart';
import 'contract_text.dart';

/// Sample data for the Pixel & Co workspace. Dates are relative to "now"
/// so the app always looks alive.
AppState buildSampleState() {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  DateTime at(int dayOffset, int h, int m) =>
      today.add(Duration(days: dayOffset, hours: h, minutes: m));

  // Organizations you belong to. Clients are separate organizations that
  // appear in shared workspaces.
  final companies = [
    const Company(
        'Pixel & Co', 'Digital agency', 'SOW + retainers', 'P', Hms.orange),
    const Company('Harbor Facilities', 'Facility services', 'Maintenance AMC',
        'H', Hms.paper),
  ];

  final contracts = [
    Contract(
      id: 'acme',
      client: 'Acme Corp',
      title: 'Website & app',
      kindLabel: 'Statement of work · fixed scope',
      meta: 'SOW · fixed scope',
      filter: 'SOW',
      initial: 'A',
      accent: Hms.orange,
      start: DateTime(2026, 9, 1),
      end: DateTime(2027, 2, 28),
      owner: 'Riya Shah',
      clientContact: 'Arjun Mehta',
      ratePerHour: 3000,
      scopeClause:
          'SOW §4.2: “Design and build of six (6) screens as listed in Annex A.”',
      scopeSummary: 'Your SOW, section 4.2, covers six screens.',
      revisionClause: 'SOW §4.3: “Two (2) rounds of revisions per screen.”',
      todos: [
        TodoItem('Hand over staging build', at(2, 18, 0),
            assignee: 'Riya Shah',
            status: TaskStatus.inProgress,
            createdBy: 'Arjun Mehta',
            clauseRef: '§4.1',
            description:
                'Staging link with all six screens, ready for the client walkthrough.'),
        TodoItem('Client content for 3 pages', at(6, 18, 0),
            assignee: 'Arjun Mehta',
            status: TaskStatus.blocked,
            createdBy: 'Riya Shah',
            clauseRef: '§5.1',
            description:
                'About, Pricing and FAQ copy. Launch depends on it (see Amendment 1).'),
        TodoItem('Accessibility check', at(8, 18, 0),
            assignee: 'You',
            createdBy: 'Arjun Mehta',
            description: 'WCAG AA pass on all six screens before launch.'),
      ],
      reminders: [
        Reminder('Milestone 3 invoice', DateTime(2027, 1, 5)),
        Reminder('Support retainer renewal talk', DateTime(2027, 1, 15)),
        Reminder('Warranty period ends', DateTime(2027, 4, 20)),
      ],
      events: [
        TimelineEvent(
          at: at(-1, 16, 12),
          kind: EventKind.decided,
          title: 'Launch moved to Jan 20; content delay is on the client side',
          detail:
              'Agreed on call; confirmed in app 16:12. Remembered for this contract.',
        ),
        TimelineEvent(
          at: at(-6, 15, 0),
          kind: EventKind.done,
          title: 'Milestone 2: design system and 6 screens delivered',
          detail: 'Covered by §4.1–4.2. Client sign-off attached.',
        ),
      ],
    ),
    Contract(
      id: 'bluepeak',
      client: 'Bluepeak Freight',
      title: 'Brand retainer',
      kindLabel: 'Monthly retainer · hour cap',
      meta: 'Monthly retainer · 40 h cap',
      filter: 'Retainer',
      initial: 'B',
      accent: Hms.paper,
      start: DateTime(2026, 4, 1),
      end: DateTime(2027, 3, 31),
      owner: 'Kabir Rao',
      clientContact: 'Neha Iyer',
      ratePerHour: 2500,
      scopeClause:
          'Retainer §2.1: “Up to forty (40) hours of brand design per month.”',
      scopeSummary: 'Your retainer covers 40 hours a month, and 38 are used.',
      revisionClause: 'Retainer §2.3: “Revisions count against monthly hours.”',
      todos: [TodoItem('December social kit', at(4, 18, 0))],
      reminders: [Reminder('Monthly hours report', DateTime(2027, 1, 1))],
      events: [
        TimelineEvent(
          at: at(-3, 11, 0),
          kind: EventKind.done,
          title: 'November social kit delivered',
          detail: '22 h logged against the 40 h cap.',
        ),
      ],
    ),
    Contract(
      id: 'brightline',
      client: 'Brightline Cloud',
      title: 'App support',
      kindLabel: 'Support SLA · 4 h response',
      meta: 'SLA · 4 h response',
      filter: 'SLA',
      initial: 'B',
      accent: Hms.paper,
      start: DateTime(2026, 1, 1),
      end: DateTime(2026, 12, 31),
      owner: 'Riya Shah',
      clientContact: 'Dev Patel',
      ratePerHour: 3500,
      scopeClause:
          'MSA §3.1: “Support covers bugs in delivered features only.”',
      scopeSummary:
          'Your support SLA covers bugs in features already delivered.',
      revisionClause:
          'MSA §3.2: “Bug fixes in delivered features are included.”',
      todos: [TodoItem('Renewal proposal', at(5, 18, 0))],
      reminders: [Reminder('Contract renewal', DateTime(2026, 12, 31))],
    ),
    Contract(
      id: 'summit',
      client: 'Summit Events',
      title: 'Launch microsite',
      kindLabel: 'Milestones · 3 payments',
      meta: 'Milestones · 3 payments',
      filter: 'Milestones',
      initial: 'S',
      accent: Hms.paper,
      start: DateTime(2026, 10, 15),
      end: DateTime(2027, 1, 31),
      owner: 'Kabir Rao',
      clientContact: 'Ananya Das',
      ratePerHour: 2800,
      scopeClause: 'Agreement §2: “A four (4) page event microsite.”',
      scopeSummary: 'Your agreement covers a four-page microsite.',
      revisionClause:
          'Agreement §2.4: “Two rounds of copy changes are included.”',
      todos: [TodoItem('Speaker page copy', at(3, 18, 0))],
      reminders: [Reminder('Milestone 2 invoice', DateTime(2026, 12, 20))],
    ),
    Contract(
      id: 'freelance',
      client: 'Freelancer pool',
      title: 'Illustration',
      kindLabel: 'Vendor contract · per piece',
      meta: 'Vendor contract · per piece',
      filter: 'Vendor',
      initial: 'F',
      accent: Hms.paper,
      start: DateTime(2026, 6, 1),
      end: DateTime(2027, 5, 31),
      owner: 'Riya Shah',
      clientContact: 'Vendor desk',
      ratePerHour: 2000,
      scopeClause:
          'Vendor terms §1: “Priced per illustration, one revision each.”',
      scopeSummary: 'Each illustration is priced with one revision.',
      revisionClause: 'Vendor terms §1.2: “One revision per illustration.”',
    ),
  ];

  final holds = [
    Hold(
      id: 'H-001',
      contractId: 'acme',
      request: 'Client asked for a 7th screen (referrals)',
      found: 'You asked for a new referrals screen before launch.',
      clause:
          'SOW §4.2: “Design and build of six (6) screens as listed in Annex A.” Referrals is not in Annex A.',
      reason:
          'Your SOW, section 4.2, covers six screens. This would be the seventh.',
      hours: 16,
      amount: 48000,
      verdict: Verdict.additional,
      createdAt: at(0, 11, 20),
      confidence: 94,
      evidence: const ['Client email', 'Screen sketch', 'Voice note 0:09'],
    ),
    Hold(
      id: 'H-002',
      contractId: 'acme',
      request: 'Swap the brand colours on every screen',
      found: 'You asked to change the brand colours across the app.',
      clause: 'No clause in this contract covers it.',
      reason:
          'The SOW doesn\'t say whether a re-brand counts as a revision. We need your answer.',
      hours: 0,
      amount: 0,
      verdict: Verdict.clarify,
      createdAt: at(-2, 14, 5),
      confidence: 61,
      evidence: const ['WhatsApp message'],
    ),
    Hold(
      id: 'H-003',
      contractId: 'acme',
      request: 'Hero animation on the home screen',
      found: 'You asked for an animated hero on the home screen.',
      clause: 'SOW §4.2: “Static designs only.”',
      reason: 'Your SOW covers static screens. Animation is extra.',
      hours: 8,
      amount: 24000,
      verdict: Verdict.additional,
      createdAt: at(-9, 10, 30),
      confidence: 90,
      status: HoldStatus.approved,
      decidedAt: at(-9, 12, 20),
      evidence: const ['Client email'],
    ),
    Hold(
      id: 'H-004',
      contractId: 'bluepeak',
      request: 'Packaging mockups for 3 SKUs',
      found: 'You asked for packaging mockups for three new SKUs.',
      clause:
          'Retainer §2.1: “Up to forty (40) hours of brand design per month.”',
      reason:
          'Your retainer covers 40 hours a month, and 38 are used. This needs 12 more.',
      hours: 12,
      amount: 30000,
      verdict: Verdict.additional,
      createdAt: at(-1, 17, 40),
      confidence: 88,
      evidence: const ['Client email', 'Brief PDF'],
    ),
    Hold(
      id: 'H-005',
      contractId: 'summit',
      request: 'Fix typos on the speakers page',
      found: 'You asked for copy fixes on the speakers page.',
      clause: 'Agreement §2.4: “Two rounds of copy changes are included.”',
      reason: 'Covered: round one of two.',
      hours: 0,
      amount: 0,
      verdict: Verdict.covered,
      createdAt: at(-4, 9, 15),
      confidence: 96,
      status: HoldStatus.approved,
      decidedAt: at(-4, 9, 15),
    ),
  ];

  final invoices = [
    Invoice(
      id: 'INV-0398',
      contractId: 'acme',
      label: 'Milestone 1',
      amount: 300000,
      due: at(-20, 0, 0),
      status: InvoiceStatus.paid,
      paidAt: at(-14, 12, 0),
    ),
    Invoice(
      id: 'INV-0401',
      contractId: 'acme',
      label: 'Milestone 2',
      amount: 660000,
      due: at(-5, 0, 0),
      status: InvoiceStatus.paid,
      paidAt: at(-5, 15, 30),
    ),
    Invoice(
      id: 'INV-0412',
      contractId: 'acme',
      label: 'Change requests, Oct',
      amount: 88000,
      due: at(-9, 0, 0),
      status: InvoiceStatus.overdue,
      remindersSent: 2,
    ),
    Invoice(
      id: 'INV-0415',
      contractId: 'acme',
      label: 'Design QA',
      amount: 152000,
      due: at(11, 0, 0),
      status: InvoiceStatus.due,
    ),
    Invoice(
      id: 'INV-0410',
      contractId: 'bluepeak',
      label: 'November retainer',
      amount: 100000,
      due: at(-3, 0, 0),
      status: InvoiceStatus.paid,
      paidAt: at(-2, 10, 0),
    ),
    Invoice(
      id: 'INV-0417',
      contractId: 'bluepeak',
      label: 'December retainer',
      amount: 100000,
      due: at(27, 0, 0),
      status: InvoiceStatus.due,
    ),
    Invoice(
      id: 'INV-0414',
      contractId: 'brightline',
      label: 'Q4 support',
      amount: 75000,
      due: at(-4, 0, 0),
      status: InvoiceStatus.overdue,
      remindersSent: 1,
    ),
    Invoice(
      id: 'INV-0409',
      contractId: 'summit',
      label: 'Milestone 1',
      amount: 120000,
      due: at(-12, 0, 0),
      status: InvoiceStatus.paid,
      paidAt: at(-11, 9, 0),
    ),
  ];

  final complaints = [
    Complaint(
      id: 'C-118',
      contractId: 'acme',
      title: 'Checkout fails on mobile',
      clause: '§7.1',
      assignee: 'Riya Shah',
      raisedAt: now.subtract(const Duration(hours: 2, minutes: 18)),
      slaHours: 6,
    ),
    Complaint(
      id: 'C-121',
      contractId: 'brightline',
      title: 'SSO login times out',
      clause: 'MSA §5.2',
      assignee: 'Kabir Rao',
      raisedAt: now.subtract(const Duration(minutes: 70)),
      slaHours: 4,
    ),
    Complaint(
      id: 'C-109',
      contractId: 'summit',
      title: 'RSVP form not sending emails',
      clause: '§5',
      assignee: 'Kabir Rao',
      raisedAt: at(-3, 10, 0),
      slaHours: 8,
      resolved: true,
    ),
  ];

  // Acme's workspace holds two agreements: the build SOW and support.
  contracts.add(Contract(
    id: 'acme-care',
    client: 'Acme Corp',
    title: 'Support & maintenance',
    kindLabel: 'Support agreement · 6 h critical fixes',
    meta: 'SLA · 6 h critical fixes',
    filter: 'SLA',
    initial: 'A',
    accent: Hms.orange,
    start: DateTime(2026, 11, 15),
    end: DateTime(2027, 11, 14),
    owner: 'Riya Shah',
    clientContact: 'Arjun Mehta',
    ratePerHour: 3000,
    scopeClause:
        'Support §2: “Bug fixes and security patches for delivered features. Critical issues fixed within 6 hours.”',
    scopeSummary:
        'The support agreement covers bug fixes in delivered features.',
    revisionClause: 'Support §2.3: “Enhancements are quoted separately.”',
    reminders: [Reminder('Support agreement starts', at(12, 9, 0))],
  ));

  final state = AppState(
    companies: companies,
    contracts: contracts,
    holds: holds,
    invoices: invoices,
    complaints: complaints,
    profile: UserProfile(
      name: 'Aarav Kapoor',
      email: demoEmail,
      title: 'Account lead',
      phone: '+91 98200 11223',
    ),
    texts: sampleContractTexts(contracts),
  );
  _addSampleWorkspaces(state, at, now);
  _addOlderHistory(state, at);
  _addSampleChats(state, at, now);
  _addSampleContractRecords(state, at);
  _addSampleCollaboration(state, at, now);
  state.backfillReceipts();
  registerJoinableWorkspaces(state);
  return state;
}

/// The sample account. Its data is loaded instead of an empty organization.
const demoEmail = 'demo@pixelco.in';

/// Phone number of the sample account (E.164). The phone screen offers it.
const demoPhone = '+919820011223';

/// A new organization with no workspaces yet (after sign-up).
AppState buildEmptyState(UserProfile profile, Company org) {
  final s = AppState(
    companies: [org],
    contracts: [],
    holds: [],
    invoices: [],
    complaints: [],
    profile: profile,
  );
  registerJoinableWorkspaces(s);
  return s;
}

/// Invite codes the "server" knows about.
const knownInviteCodes = {'NW-2417'};

void registerJoinableWorkspaces(AppState s) {
  s.joinable['NW-2417'] = _addNorthwind;
}

void _addSampleWorkspaces(
  AppState s,
  DateTime Function(int, int, int) at,
  DateTime now,
) {
  const mine = 'Pixel & Co';
  Participant me() => Participant(
        name: s.profile.name,
        email: s.profile.email,
        org: mine,
        title: s.profile.title,
        role: OrgRole.admin,
        isMe: true,
      );
  Participant riya() => Participant(
      name: 'Riya Shah',
      email: 'riya@pixelco.in',
      org: mine,
      title: 'Project lead',
      role: OrgRole.owner);
  Participant kabir() => Participant(
      name: 'Kabir Rao',
      email: 'kabir@pixelco.in',
      org: mine,
      title: 'Design lead');

  Workspace w(String id, String name, String purpose, String clientOrg,
          List<Participant> people, List<String> contractIds, String code,
          {Color? accent}) =>
      Workspace(
        id: id,
        name: name,
        purpose: purpose,
        organizations: [mine, clientOrg],
        participants: people,
        contractIds: contractIds,
        createdAt: s.contract(contractIds.first).start,
        inviteCode: code,
        initial: name[0],
        accent: accent,
      );

  s.workspaces.addAll([
    w(
      'acme',
      'Acme Corp · Website & app',
      'Design and build the Acme website and app, then support it after launch.',
      'Acme Corp',
      [
        me(),
        riya(),
        Participant(
            name: 'Arjun Mehta',
            email: 'arjun@acme.com',
            org: 'Acme Corp',
            title: 'Product manager'),
        Participant(
            name: 'Meera Joshi',
            email: 'meera@acme.com',
            org: 'Acme Corp',
            title: 'Finance',
            role: OrgRole.guest),
      ],
      ['acme', 'acme-care'],
      'ACME-4821',
      accent: Hms.orange,
    ),
    w(
      'bluepeak',
      'Bluepeak Freight · Brand retainer',
      'Monthly brand design, up to 40 hours.',
      'Bluepeak Freight',
      [
        me(),
        kabir(),
        Participant(
            name: 'Neha Iyer',
            email: 'neha@bluepeak.co',
            org: 'Bluepeak Freight',
            title: 'Brand manager'),
      ],
      ['bluepeak'],
      'BLUE-3390',
    ),
    w(
      'brightline',
      'Brightline Cloud · App support',
      'Support for the Brightline app under a 4 h response SLA.',
      'Brightline Cloud',
      [
        me(),
        kabir(),
        Participant(
            name: 'Dev Patel',
            email: 'dev@brightline.io',
            org: 'Brightline Cloud',
            title: 'Engineering manager'),
      ],
      ['brightline'],
      'BRIG-1174',
    ),
    w(
      'summit',
      'Summit Events · Launch microsite',
      'A four-page microsite for the Summit launch event.',
      'Summit Events',
      [
        me(),
        kabir(),
        Participant(
            name: 'Ananya Das',
            email: 'ananya@summitevents.in',
            org: 'Summit Events',
            title: 'Marketing head'),
      ],
      ['summit'],
      'SUMM-5502',
    ),
    w(
      'freelance',
      'Freelancer pool · Illustration',
      'Per-piece illustration from the freelancer pool.',
      'Freelancer pool',
      [
        me(),
        riya(),
        Participant(
            name: 'Vendor desk',
            email: 'desk@freelancerpool.in',
            org: 'Freelancer pool',
            title: 'Vendor coordinator'),
      ],
      ['freelance'],
      'FREE-8813',
    ),
  ]);

  s.meetings.addAll([
    Meeting(
      id: 'M-1',
      workspaceId: 'acme',
      title: 'Launch date review',
      at: at(-1, 15, 0),
      length: const Duration(minutes: 42),
      attendees: ['You', 'Riya Shah', 'Arjun Mehta'],
      summary:
          'Content for three pages is late on Acme\'s side, so launch moves to Jan 20. Fees stay the same. An amendment goes out for signature.',
      decisions: ['Launch moves to Jan 20', 'No change to fees'],
      actionItems: [
        'Riya: send Amendment 1 for signature',
        'Arjun: share page content by Jan 5',
      ],
    ),
    Meeting(
      id: 'M-2',
      workspaceId: 'acme',
      title: 'Staging walkthrough',
      at: at(2, 11, 0),
      length: const Duration(minutes: 30),
      attendees: ['You', 'Riya Shah', 'Arjun Mehta'],
    ),
    Meeting(
      id: 'M-3',
      workspaceId: 'bluepeak',
      title: 'November kit review',
      at: at(-3, 10, 0),
      length: const Duration(minutes: 20),
      attendees: ['You', 'Kabir Rao', 'Neha Iyer'],
      summary:
          'Neha approved the November social kit. 22 of 40 hours used; packaging for new SKUs may exceed the cap.',
      decisions: ['November kit approved'],
      actionItems: ['Kabir: estimate packaging mockups'],
    ),
    Meeting(
      id: 'M-4',
      workspaceId: 'brightline',
      title: 'SSO incident review',
      at: now.add(const Duration(hours: 3)),
      length: const Duration(minutes: 30),
      attendees: ['You', 'Kabir Rao', 'Dev Patel'],
      video: false,
    ),
  ]);

  s.invites.addAll([
    OrgInvite(
      id: 'I-1',
      orgName: 'Lumen Legal',
      email: s.profile.email,
      role: OrgRole.member,
      from: 'Priya Nair',
      at: at(-1, 9, 30),
      incoming: true,
    ),
    OrgInvite(
      id: 'I-2',
      orgName: mine,
      email: 'kiran@pixelco.in',
      role: OrgRole.member,
      from: s.profile.name,
      at: at(-2, 12, 0),
      incoming: false,
    ),
  ]);
}

/// The workspace behind invite code NW-2417: three organizations, one
/// contract, already in progress.
void _addNorthwind(AppState s) {
  final now = DateTime.now();
  s.contracts.add(Contract(
    id: 'northwind',
    client: 'Northwind Retail',
    title: 'POS rollout',
    kindLabel: 'Milestones · 4 stores',
    meta: 'Milestones · 4 stores',
    filter: 'Milestones',
    initial: 'N',
    accent: Hms.paper,
    start: now.subtract(const Duration(days: 20)),
    end: now.add(const Duration(days: 70)),
    owner: 'Sam Wilson',
    clientContact: 'Lena Fischer',
    ratePerHour: 2600,
    scopeClause: 'Rollout §3: “Install and configure POS at four (4) stores.”',
    scopeSummary: 'The rollout covers POS installation at four stores.',
    revisionClause:
        'Rollout §3.4: “One configuration change per store is included.”',
    todos: [
      TodoItem('Store 2 install', now.add(const Duration(days: 5)),
          assignee: 'Sam Wilson')
    ],
  ));
  s.texts.addAll(sampleContractTexts([s.contract('northwind')]));
  s.workspaces.add(Workspace(
    id: 'northwind',
    name: 'Northwind Retail · POS rollout',
    purpose: 'Roll out the new point-of-sale system across four stores.',
    organizations: ['Northwind Retail', 'Coastline Integrators', s.org.name],
    participants: [
      Participant(
          name: 'Lena Fischer',
          email: 'lena@northwind.com',
          org: 'Northwind Retail',
          title: 'Operations director',
          role: OrgRole.owner),
      Participant(
          name: 'Sam Wilson',
          email: 'sam@coastline.io',
          org: 'Coastline Integrators',
          title: 'Project manager'),
      Participant(
          name: s.profile.name,
          email: s.profile.email,
          org: s.org.name,
          title: s.profile.title,
          isMe: true),
    ],
    contractIds: ['northwind'],
    createdAt: now.subtract(const Duration(days: 20)),
    inviteCode: 'NW-2417',
    initial: 'N',
  ));
  s.messages.addAll([
    ChatMessage(
      workspaceId: 'northwind',
      sender: Sender.client,
      name: 'Lena Fischer',
      text: 'Welcome aboard! Store 2 install moves to next Tuesday.',
      at: now.subtract(const Duration(days: 1)),
    ),
    ChatMessage(
      workspaceId: 'northwind',
      sender: Sender.client,
      name: 'Sam Wilson',
      text: 'Could your team also record the staff training videos?',
      at: now.subtract(const Duration(hours: 5)),
      check: s.judge('northwind',
          'Could your team also record the staff training videos?'),
      checkedContractId: 'northwind',
    ),
  ]);
  s.setUnread('northwind', 2);
}

/// Group chats: you, your project lead and the client, one group per contract.
void _addSampleChats(
  AppState s,
  DateTime Function(int, int, int) at,
  DateTime now,
) {
  DateTime ago(int minutes) => now.subtract(Duration(minutes: minutes));

  ChatMessage msg(String cid, Sender who, String text, DateTime when,
      {String? holdId,
      bool check = false,
      String? evidence,
      String? replyToId,
      String? threadId,
      String? name}) {
    // Sample workspaces share their primary contract's id.
    final c = s.contract(cid);
    final author = name ??
        switch (who) {
          Sender.me => 'You',
          Sender.team => c.owner,
          Sender.client => c.clientContact,
          Sender.system => 'HoldMyScope',
          Sender.ai => 'Group Manager',
        };
    final m = ChatMessage(
      workspaceId: cid,
      sender: who,
      name: author,
      text: text,
      at: when,
      holdId: holdId,
      check: check ? s.judge(cid, text) : null,
      checkedContractId: check ? cid : null,
      evidence: evidence,
      replyToId: replyToId,
      threadId: threadId,
    );
    s.messages.add(m);
    return m;
  }

  // Acme Corp · Website & app
  msg(
      'acme',
      Sender.client,
      'Can we add a subtle animation on the home screen hero? Would look premium.',
      at(-9, 10, 28),
      holdId: 'H-003');
  msg('acme', Sender.system,
      'Hold H-003 sent to Arjun Mehta for approval · ₹ 24,000', at(-9, 10, 31));
  msg('acme', Sender.system, 'Arjun Mehta approved H-003 · ₹ 24,000',
      at(-9, 12, 20));
  msg(
      'acme',
      Sender.client,
      'Thinking we swap the brand colours on every screen to the new palette. Can you do that?',
      at(-2, 14, 2),
      holdId: 'H-002');
  msg(
      'acme',
      Sender.system,
      'Hold H-002 sent to Arjun Mehta to clarify before work starts',
      at(-2, 14, 5));
  msg(
      'acme',
      Sender.team,
      'As discussed on the call: launch moves to Jan 20 because content is still pending from your side.',
      at(-1, 16, 10));
  msg('acme', Sender.client, 'Yes, agreed. Jan 20 works for us.',
      at(-1, 16, 12));
  msg(
      'acme',
      Sender.me,
      '@Group Manager how many revision rounds do we get per screen?',
      at(-1, 17, 2));
  msg(
      'acme',
      Sender.ai,
      'The contract says: “Two (2) rounds of revisions per screen.” The home screen has used both, so a third round there would be extra.',
      at(-1, 17, 2),
      evidence: 'SOW §4.3');
  final staging = msg('acme', Sender.me,
      'Morning! Staging build goes out on Friday.', ago(190));
  // A side discussion kept in a thread.
  msg(
      'acme',
      Sender.team,
      'I will share the staging link and test accounts in this thread.',
      ago(185),
      threadId: staging.id);
  msg(
      'acme',
      Sender.client,
      'Please add Meera to the test accounts, she signs off on content.',
      ago(181),
      threadId: staging.id);
  msg('acme', Sender.me, 'Done, Meera has access now.', ago(176),
      threadId: staging.id);
  msg(
      'acme',
      Sender.client,
      'Great. We also need a referrals screen before launch so users can invite friends.',
      ago(160),
      holdId: 'H-001');
  msg('acme', Sender.system,
      'Hold H-001 sent to Arjun Mehta for approval · ₹ 48,000', ago(155));
  msg('acme', Sender.client,
      'Small thing: the login button has a typo, can you fix it?', ago(60),
      check: true);
  final typo = s.messages.last;
  msg('acme', Sender.me, 'On it, that one is covered in the revision rounds 👍',
      ago(55),
      replyToId: typo.id);
  msg(
      'acme',
      Sender.client,
      'Can you add a blog section as well? Marketing wants it live at launch.',
      ago(8),
      check: true);
  s.setUnread('acme', 1);

  // Bluepeak Freight · Brand retainer
  msg(
      'bluepeak',
      Sender.team,
      'November social kit is delivered. 22 h logged against the cap.',
      at(-3, 11, 0));
  msg('bluepeak', Sender.client, 'Love it, thanks team!', at(-3, 11, 30));
  msg(
      'bluepeak',
      Sender.client,
      'We are launching 3 new SKUs. Could you also do packaging mockups for all three?',
      at(-1, 17, 35),
      holdId: 'H-004');
  msg('bluepeak', Sender.system,
      'Hold H-004 sent to Neha Iyer for approval · ₹ 30,000', at(-1, 17, 41));
  msg('bluepeak', Sender.client, 'Oh, I thought that was part of the retainer?',
      at(-1, 18, 2));
  msg(
      'bluepeak',
      Sender.team,
      'The retainer covers 40 h a month and 38 are used. The mockups need about 12 h more; the details are in the approval link.',
      at(-1, 18, 10));
  msg('bluepeak', Sender.client,
      'Makes sense. Checking with finance and will approve.', ago(95));
  s.setUnread('bluepeak', 1);

  // Brightline Cloud · App support
  msg('brightline', Sender.client,
      'SSO login is timing out for all users! Please check urgently.', ago(72));
  msg('brightline', Sender.system,
      'Complaint C-121 logged · 4 h SLA · assigned to Kabir Rao', ago(70));
  msg('brightline', Sender.team, 'Looking into it now, update within the hour.',
      ago(41));
  msg('brightline', Sender.client,
      'Also while you are at it, can we add a dark mode to the app?', ago(15),
      check: true);
  s.setUnread('brightline', 2);

  // Summit Events · Launch microsite
  msg('summit', Sender.client,
      'A few typos on the speakers page, can you fix them?', at(-4, 9, 10),
      holdId: 'H-005');
  msg('summit', Sender.me, 'Fixed and live ✅', at(-4, 9, 40));
  msg('summit', Sender.client, 'Could we get one more page for sponsors?',
      at(-2, 15, 0),
      check: true);
  msg(
      'summit',
      Sender.me,
      'Sure. That is outside the 4-page agreement, so I will send an estimate here.',
      at(-2, 15, 20));

  // Freelancer pool · Illustration
  msg(
      'freelance',
      Sender.me,
      'Hi team, we need 4 illustrations for the Acme onboarding flow.',
      at(-5, 10, 0));
  msg('freelance', Sender.client, 'Confirmed. First drafts by Monday.',
      at(-5, 13, 0));
}

/// Amendments, change orders and the original signed contracts.
void _addSampleContractRecords(
  AppState s,
  DateTime Function(int, int, int) at,
) {
  s.amendments.addAll([
    Amendment(
      id: 'AM-1',
      contractId: 'acme',
      title: 'Amendment 1: launch date',
      change:
          'Launch moves from Dec 15 to Jan 20 because client content arrived late. Fees unchanged.',
      at: at(-1, 16, 30),
      status: AmendmentStatus.awaitingSignature,
      changes: const [
        ClauseChange('§2.2',
            'The Agency will launch the website and app by 20 January 2027.'),
        ClauseChange('§5.1',
            'The Client shall provide all page content by 5 January 2027.'),
      ],
    ),
    Amendment(
      id: 'CO-1',
      contractId: 'acme',
      title: 'Change order 1: hero animation',
      change:
          'Adds an animated hero on the home screen (8 h), outside SOW §4.2.',
      at: at(-9, 12, 20),
      status: AmendmentStatus.signed,
      amount: 24000,
      changes: const [
        ClauseChange('§4.2a',
            'An animated hero on the home screen, 8 hours, ₹24,000, outside the six screens in §4.2.',
            heading: 'Change order 1'),
      ],
    ),
    Amendment(
      id: 'AM-1',
      contractId: 'bluepeak',
      title: 'Amendment 1: hour cap',
      change: 'Monthly cap raised from 32 h to 40 h from October.',
      at: at(-60, 10, 0),
      status: AmendmentStatus.signed,
      changes: const [
        ClauseChange(
            '§2.1', 'Up to forty (40) hours of brand design per month.'),
        ClauseChange('§2.2', 'The monthly fee is ₹1,00,000.'),
      ],
    ),
  ]);

  for (final c in s.contracts) {
    s.documents.add(Attachment(
      workspaceId: s.workspaceOfContract(c.id)!.id,
      contractId: c.id,
      name: '${c.client} · ${c.filter} (signed).pdf',
      kind: AttachmentKind.document,
      sizeBytes: 420000 + c.id.length * 13000,
      by: c.owner,
      at: c.start,
      signedOriginal: true,
    ));
  }
  s.documents.addAll([
    Attachment(
      workspaceId: 'acme',
      contractId: 'acme',
      name: 'Annex A · screen list.pdf',
      kind: AttachmentKind.document,
      sizeBytes: 180000,
      by: 'Riya Shah',
      at: DateTime(2026, 9, 1),
    ),
    Attachment(
      workspaceId: 'acme',
      contractId: 'acme',
      name: 'Referral screen sketch.jpg',
      kind: AttachmentKind.photo,
      sizeBytes: 960000,
      by: 'Arjun Mehta',
      ownerOrg: 'Acme Corp',
      at: at(0, 9, 0),
    ),
    // Internal to Pixel & Co: the client never sees it.
    Attachment(
      workspaceId: 'acme',
      contractId: 'acme',
      name: 'Effort estimate (internal).pdf',
      kind: AttachmentKind.document,
      sizeBytes: 64000,
      by: 'Riya Shah',
      at: at(-12, 10, 0),
      access: DocAccess.myOrg,
    ),
    // Internal to Acme Corp: you can't see it (the server would not send it).
    Attachment(
      workspaceId: 'acme',
      name: 'Acme marketing budget 2027.pdf',
      kind: AttachmentKind.document,
      sizeBytes: 220000,
      by: 'Meera Joshi',
      ownerOrg: 'Acme Corp',
      at: at(-4, 11, 0),
      access: DocAccess.myOrg,
    ),
    Attachment(
      workspaceId: 'bluepeak',
      contractId: 'bluepeak',
      name: 'SKU packaging brief.pdf',
      kind: AttachmentKind.document,
      sizeBytes: 2300000,
      by: 'Neha Iyer',
      ownerOrg: 'Bluepeak Freight',
      at: at(-1, 17, 30),
    ),
  ]);
}

/// Older Acme conversation, so the chat has history to page through.
void _addOlderHistory(AppState s, DateTime Function(int, int, int) at) {
  const lines = [
    (Sender.team, 'Kick-off notes are in the Files tab.'),
    (Sender.client, 'Thanks Riya. Sharing brand guidelines today.'),
    (Sender.client, 'Brand guidelines and logo files uploaded.'),
    (Sender.team, 'Received. Moodboards by Thursday.'),
    (Sender.me, 'Moodboards are up, three directions to choose from.'),
    (Sender.client, 'We like direction B, warmer colours please.'),
    (Sender.team, 'Direction B with warmer palette, noted.'),
    (Sender.client, 'Team loved the home screen draft!'),
    (Sender.me, 'Great. Moving to the product listing screens next.'),
    (Sender.team, 'Listing and detail screens shared for review.'),
    (Sender.client, 'Feedback round 1 for listing is in the doc.'),
    (Sender.team, 'Round 1 changes done for listing and detail.'),
    (Sender.client, 'Approved listing and detail. Checkout next?'),
    (Sender.me, 'Yes, checkout and profile screens this week.'),
    (Sender.team, 'Checkout flow shared. Profile tomorrow.'),
    (Sender.client, 'Checkout looks clean. Small copy edits in comments.'),
    (Sender.team, 'Copy edits done.'),
    (Sender.client, 'Profile screen approved as well.'),
    (Sender.me, 'Design system is documented and shared in Files.'),
    (Sender.team, 'Build has started. Weekly demos on Fridays.'),
    (Sender.client, 'Perfect, Friday demos work for us.'),
    (Sender.team, 'Demo 1 recording is in Files.'),
    (Sender.client, 'Watched it. Login flow feels fast, nice.'),
    (Sender.me, 'Milestone 1 invoice sent, due in 15 days as per §3.2.'),
    (Sender.client, 'Milestone 1 paid today.'),
    (Sender.team, 'Demo 2: listing and checkout working on staging.'),
    (Sender.client, 'Payments sandbox keys shared over email.'),
    (Sender.team, 'Sandbox connected, test orders go through.'),
    (Sender.client, 'Can the team join our Monday stand-up next week?'),
    (Sender.me, 'Sure, Riya and I will join.'),
    (Sender.team, 'Demo 3 done: profile and order history.'),
    (
      Sender.client,
      'All six screens look good. Milestone 2 sign-off attached.'
    ),
  ];
  final c = s.contract('acme');
  for (var i = 0; i < lines.length; i++) {
    final (who, text) = lines[i];
    s.messages.add(ChatMessage(
      workspaceId: 'acme',
      sender: who,
      name: switch (who) {
        Sender.me => 'You',
        Sender.team => c.owner,
        _ => c.clientContact,
      },
      text: text,
      at: at(-60 + i * 1.6 ~/ 1, 10 + i % 7, (i * 13) % 60),
    ));
  }
}

/// Approval requests, task comments and notifications.
void _addSampleCollaboration(
    AppState s, DateTime Function(int, int, int) at, DateTime now) {
  final acmeTasks = s.contract('acme').todos;
  acmeTasks[0].comments.add(Comment(
      author: 'Riya Shah',
      text: 'Five of six screens are on staging. Checkout goes up tomorrow.',
      at: at(-1, 18, 0)));
  acmeTasks[1].comments.addAll([
    Comment(
        author: 'Riya Shah',
        text: 'Blocked until the About, Pricing and FAQ copy arrives.',
        at: at(-3, 10, 0)),
    Comment(
        author: 'Arjun Mehta',
        text: 'Copy is with our legal team. Expect it by Jan 5.',
        at: at(-1, 16, 20)),
  ]);
  for (final t in acmeTasks) {
    t.history.add(HistoryEntry(at(-14, 10, 0), t.createdBy ?? 'Riya Shah',
        'Created and assigned to ${t.assignee}'));
  }
  acmeTasks[0]
      .history
      .add(HistoryEntry(at(-2, 9, 0), 'Riya Shah', 'Status: In progress'));
  acmeTasks[1]
      .history
      .add(HistoryEntry(at(-3, 10, 0), 'Riya Shah', 'Status: Blocked'));

  final h1 = s.hold('H-001');
  h1.comments.add(Comment(
      author: 'Arjun Mehta',
      text: 'Need to check with product whether referrals can wait for v2.',
      at: now.subtract(const Duration(minutes: 30))));

  final a1 = ApprovalRequest(
    id: 'AR-1',
    workspaceId: 'acme',
    contractId: 'acme',
    title: 'Accept new content deadline: Jan 5',
    detail:
        'Acme asks to move the content deadline in §5.1 from Dec 1 to Jan 5. Launch moves with it (Amendment 1).',
    requestedBy: 'Arjun Mehta',
    requestedByOrg: 'Acme Corp',
    approverOrg: 'Pixel & Co',
    at: at(-1, 16, 25),
    clauseRef: '§5.1',
    dueBy: at(2, 18, 0),
    evidence: [
      Attachment(
        workspaceId: 'acme',
        name: 'Content plan v2.pdf',
        kind: AttachmentKind.document,
        sizeBytes: 140000,
        by: 'Arjun Mehta',
        ownerOrg: 'Acme Corp',
        at: at(-1, 16, 20),
      ),
    ],
  );
  a1.history.add(
      HistoryEntry(a1.at, 'Arjun Mehta', 'Requested approval from Pixel & Co'));
  a1.comments.add(Comment(
      author: 'Arjun Mehta',
      text: 'Legal review is the blocker; everything else is ready.',
      at: at(-1, 16, 26)));

  final a2 = ApprovalRequest(
    id: 'AR-2',
    workspaceId: 'freelance',
    contractId: 'freelance',
    title: 'Pay invoice FP-221: 4 illustrations',
    detail:
        'Four onboarding illustrations for Acme, one revision each, as per Vendor terms §1.',
    requestedBy: 'Vendor desk',
    requestedByOrg: 'Freelancer pool',
    approverOrg: 'Pixel & Co',
    at: at(-1, 12, 0),
    amount: 16000,
    clauseRef: '§1',
    evidence: [
      Attachment(
        workspaceId: 'freelance',
        name: 'FP-221.pdf',
        kind: AttachmentKind.document,
        sizeBytes: 52000,
        by: 'Vendor desk',
        ownerOrg: 'Freelancer pool',
        at: at(-1, 12, 0),
      ),
      Attachment(
        workspaceId: 'freelance',
        name: 'Final illustrations.png',
        kind: AttachmentKind.photo,
        sizeBytes: 2400000,
        by: 'Vendor desk',
        ownerOrg: 'Freelancer pool',
        at: at(-1, 11, 50),
      ),
    ],
  );
  a2.history.add(
      HistoryEntry(a2.at, 'Vendor desk', 'Requested approval from Pixel & Co'));

  final a3 = ApprovalRequest(
    id: 'AR-3',
    workspaceId: 'bluepeak',
    contractId: 'bluepeak',
    title: 'October hours report',
    detail: '36 of 40 hours used in October.',
    requestedBy: 'Kabir Rao',
    requestedByOrg: 'Pixel & Co',
    approverOrg: 'Bluepeak Freight',
    at: at(-33, 10, 0),
    sensitive: false,
    clauseRef: '§3',
  )
    ..status = ApprovalStatus.approved
    ..decidedBy = 'Neha Iyer'
    ..decidedAt = at(-32, 15, 0)
    ..decisionNote = 'Looks right, thanks.';
  a3.history.addAll([
    HistoryEntry(
        a3.at, 'Kabir Rao', 'Requested approval from Bluepeak Freight'),
    HistoryEntry(
        a3.decidedAt!, 'Neha Iyer', 'Approved: “Looks right, thanks.”'),
  ]);
  s.approvals.addAll([a1, a2, a3]);

  s.notifications.addAll([
    AppNotification(
      icon: Icons.how_to_vote_outlined,
      title: 'Arjun Mehta asked you to approve AR-1',
      body: 'Accept new content deadline: Jan 5',
      at: at(-1, 16, 25),
      workspaceId: 'acme',
      tab: WorkspaceTabs.approvals,
    ),
    AppNotification(
      icon: Icons.assignment_ind_outlined,
      title: 'Arjun Mehta assigned you a task',
      body:
          'Accessibility check · due ${at(8, 18, 0).day}/${at(8, 18, 0).month}',
      at: at(-2, 11, 0),
      workspaceId: 'acme',
      tab: WorkspaceTabs.tasks,
    ),
    AppNotification(
      icon: Icons.mode_comment_outlined,
      title: 'Arjun Mehta commented on H-001',
      body: 'Need to check with product whether referrals can wait for v2.',
      at: now.subtract(const Duration(minutes: 30)),
      workspaceId: 'acme',
      tab: WorkspaceTabs.approvals,
    ),
    AppNotification(
      icon: Icons.receipt_long_outlined,
      title: 'Vendor desk asked you to approve AR-2',
      body: 'Pay invoice FP-221 · ₹16,000',
      at: at(-1, 12, 0),
      workspaceId: 'freelance',
      tab: WorkspaceTabs.approvals,
    ),
    AppNotification(
      icon: Icons.event_outlined,
      title: 'SSO incident review in 3 hours',
      body: 'Brightline Cloud · audio · Group Manager takes notes',
      at: now.subtract(const Duration(minutes: 5)),
      workspaceId: 'brightline',
      tab: WorkspaceTabs.meetings,
    ),
  ]);
  s.notifications.sort((a, b) => b.at.compareTo(a.at));
  for (final n in s.notifications.skip(3)) {
    n.read = true;
  }
}
