import 'package:flutter/material.dart';

import '../core/auth/auth_service.dart' show formatPhone;
import '../core/auth/session_controller.dart';
import '../core/validation.dart';
import '../data/app_state.dart';
import '../models/models.dart';
import '../theme/colors.dart';
import '../theme/theme.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import 'workspace/workspace_widgets.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final session = SessionScope.of(context);
    final p = s.profile;
    final incoming = s.incomingInvites;
    final sent = s.sentInvites;

    Future<void> signOut() async {
      final ok = await confirmAction(
        context,
        title: 'Sign out?',
        body:
            'You will verify your phone number again to sign in. Data on this device is cleared.',
        confirm: 'Sign out',
      );
      if (ok) await session.signOut();
    }

    final pushed = Navigator.of(context).canPop();
    return Scaffold(
      appBar: pushed ? AppBar(title: const Text('Profile')) : null,
      body: ListView(
        padding: EdgeInsets.fromLTRB(
            16, pushed ? 8 : MediaQuery.paddingOf(context).top + 16, 16, 40),
        children: [
          if (!pushed) ...[
            Text('Profile', style: T.display(30)),
            const SizedBox(height: 16),
          ],
          HmsCard(
            child: Row(
              children: [
                CircleAvatar(
                  radius: 30,
                  backgroundColor: Hms.ink,
                  child:
                      Text(p.initials, style: T.display(20, color: Hms.paper)),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(p.name, style: T.display(20)),
                      if (p.title.isNotEmpty)
                        Text(p.title, style: T.body(14, color: Hms.slate)),
                      if (p.email.isNotEmpty)
                        Text(p.email, style: T.body(13, color: Hms.muted)),
                      if (p.phone.isNotEmpty)
                        Text(p.phone, style: T.body(13, color: Hms.muted)),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Edit profile',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => const _EditProfileDialog(),
                  ),
                ),
              ],
            ),
          ),
          _Head('Organizations', action: (
            'Create',
            () => showDialog<void>(
                context: context, builder: (_) => const _CreateOrgDialog())
          )),
          for (final c in s.companies)
            Card(
              elevation: 0,
              color: Hms.card,
              margin: const EdgeInsets.only(bottom: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(
                    color: c.name == s.org.name ? Hms.orange : Hms.line),
              ),
              child: ListTile(
                leading: InitialTile(c.initial, color: c.color, size: 38),
                title: Text(c.name, style: T.body(15, weight: FontWeight.w600)),
                subtitle: Text(
                    '${c.industry} · ${s.workspaces.where((w) => w.organizations.contains(c.name)).length} workspaces',
                    style: T.body(12.5, color: Hms.muted)),
                trailing: c.name == s.org.name
                    ? const Pill('Current',
                        bg: Hms.additionalBg, fg: Hms.additionalFg)
                    : TextButton(
                        onPressed: () {
                          s.switchOrg(c);
                          showHmsSnack(context, 'Now working as ${c.name}');
                        },
                        child: const Text('Switch'),
                      ),
              ),
            ),
          _Head('Workspaces', action: (
            'Join with code',
            () => showJoinWorkspaceDialog(context)
          )),
          Text(
            '${s.myWorkspaces.length} in ${s.org.name}. Clients and partners join with their own organization.',
            style: T.body(13.5, color: Hms.slate),
          ),
          if (incoming.isNotEmpty) ...[
            const _Head('Invitations for you'),
            for (final i in incoming)
              HmsCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${i.from} invited you to ${i.orgName}',
                        style: T.body(15, weight: FontWeight.w600)),
                    Text('As ${i.role.label.toLowerCase()} · ${fmtDay(i.at)}',
                        style: T.body(12.5, color: Hms.muted)),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () =>
                                s.respondToInvite(i, accept: false),
                            child: const Text('Decline'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                                backgroundColor: Hms.orange,
                                foregroundColor: Hms.ink),
                            onPressed: () {
                              s.respondToInvite(i, accept: true);
                              showHmsSnack(context,
                                  'You joined ${i.orgName}. Switch to it under Organizations.');
                            },
                            child: const Text('Accept'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
          ],
          _Head('Team invitations · ${s.org.name}', action: (
            'Invite',
            () => showDialog<void>(
                context: context, builder: (_) => const _InviteDialog())
          )),
          if (sent.isEmpty)
            Text('No invitations sent yet.',
                style: T.body(13.5, color: Hms.muted))
          else
            for (final i in sent)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.mail_outline_rounded),
                title: Text(i.email, style: T.body(14.5)),
                subtitle: Text(
                    '${i.role.label} · ${switch (i.status) {
                      InviteStatus.pending => 'pending',
                      InviteStatus.accepted => 'joined',
                      InviteStatus.declined => 'declined',
                      InviteStatus.revoked => 'revoked',
                    }} · sent ${fmtDay(i.at, withTime: false)}',
                    style: T.body(12.5, color: Hms.muted)),
                trailing: i.status == InviteStatus.pending
                    ? TextButton(
                        onPressed: () => s.revokeInvite(i),
                        child: const Text('Revoke'),
                      )
                    : null,
              ),
          const _Head('Session'),
          HmsCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.verified_user_outlined,
                        color: Hms.coveredFg),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                          'Signed in as ${_signedInAs(session.user?.phone, p)}',
                          style: T.body(14.5, weight: FontWeight.w600)),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  session.accessExpiresAt == null
                      ? 'Session is not active.'
                      : 'Stored in the device keychain. Access renews automatically; next renewal around ${hm(session.accessExpiresAt!)}.',
                  style: T.body(13, color: Hms.slate),
                ),
                const SizedBox(height: 4),
                TextButton(
                  style: TextButton.styleFrom(padding: EdgeInsets.zero),
                  onPressed: session.expire,
                  child: const Text('Developer: simulate session expiry'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          HmsButton('Sign out',
              icon: Icons.logout_rounded,
              kind: BtnKind.outline,
              height: 52,
              fontSize: 16,
              onPressed: signOut),
        ],
      ),
    );
  }
}

class _Head extends StatelessWidget {
  const _Head(this.title, {this.action});
  final String title;
  final (String, VoidCallback)? action;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 24, 0, 8),
        child: Row(
          children: [
            Expanded(
                child: Semantics(
                    header: true, child: Text(title, style: T.display(17)))),
            if (action != null)
              TextButton(onPressed: action!.$2, child: Text(action!.$1)),
          ],
        ),
      );
}

class _EditProfileDialog extends StatefulWidget {
  const _EditProfileDialog();

  @override
  State<_EditProfileDialog> createState() => _EditProfileDialogState();
}

class _EditProfileDialogState extends State<_EditProfileDialog> {
  final _form = GlobalKey<FormState>();
  late final _p = AppScope.read(context).profile;
  late final _name = TextEditingController(text: _p.name);
  late final _title = TextEditingController(text: _p.title);
  late final _phone = TextEditingController(text: _p.phone);

  @override
  void dispose() {
    _name.dispose();
    _title.dispose();
    _phone.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text('Edit profile', style: T.display(20)),
        content: SizedBox(
          width: 380,
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                    controller: _name,
                    validator: Validate.name,
                    decoration: const InputDecoration(labelText: 'Full name')),
                TextFormField(
                    controller: _title,
                    decoration: const InputDecoration(labelText: 'Job title')),
                TextFormField(
                    controller: _phone,
                    keyboardType: TextInputType.phone,
                    validator: Validate.phone,
                    decoration: const InputDecoration(labelText: 'Phone')),
                const SizedBox(height: 10),
                Text('Email is managed by your sign-in provider.',
                    style: T.body(12, color: Hms.muted)),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (!_form.currentState!.validate()) return;
              AppScope.read(context).updateProfile(
                  name: _name.text, title: _title.text, phone: _phone.text);
              Navigator.pop(context);
            },
            child: const Text('Save'),
          ),
        ],
      );
}

class _CreateOrgDialog extends StatefulWidget {
  const _CreateOrgDialog();

  @override
  State<_CreateOrgDialog> createState() => _CreateOrgDialogState();
}

class _CreateOrgDialogState extends State<_CreateOrgDialog> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _industry = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _industry.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text('Create organization', style: T.display(20)),
        content: SizedBox(
          width: 380,
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: _name,
                  autofocus: true,
                  validator: (v) {
                    final err = Validate.required(v, 'a name');
                    if (err != null) return err;
                    final taken = AppScope.read(context).companies.any(
                        (c) => c.name.toLowerCase() == v!.trim().toLowerCase());
                    return taken
                        ? 'You already belong to an organization with this name'
                        : null;
                  },
                  decoration:
                      const InputDecoration(labelText: 'Organization name'),
                ),
                TextFormField(
                  controller: _industry,
                  decoration: const InputDecoration(labelText: 'Industry'),
                ),
                const SizedBox(height: 10),
                Text('You become its owner and can invite your team.',
                    style: T.body(12, color: Hms.muted)),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (!_form.currentState!.validate()) return;
              AppScope.read(context)
                  .createOrganization(_name.text, _industry.text);
              Navigator.pop(context);
            },
            child: const Text('Create'),
          ),
        ],
      );
}

class _InviteDialog extends StatefulWidget {
  const _InviteDialog();

  @override
  State<_InviteDialog> createState() => _InviteDialogState();
}

class _InviteDialogState extends State<_InviteDialog> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  OrgRole _role = OrgRole.member;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.read(context);
    return AlertDialog(
      title: Text('Invite to ${s.org.name}', style: T.display(20)),
      content: SizedBox(
        width: 380,
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _email,
                autofocus: true,
                keyboardType: TextInputType.emailAddress,
                validator: (v) {
                  final err = Validate.email(v);
                  if (err != null) return err;
                  final dup = s.sentInvites.any((i) =>
                      i.email == v!.trim().toLowerCase() &&
                      i.status == InviteStatus.pending);
                  return dup ? 'Already invited' : null;
                },
                decoration: const InputDecoration(labelText: 'Work email'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<OrgRole>(
                initialValue: _role,
                decoration: const InputDecoration(labelText: 'Role'),
                items: [
                  for (final r in [
                    OrgRole.admin,
                    OrgRole.member,
                    OrgRole.guest
                  ])
                    DropdownMenuItem(value: r, child: Text(r.label)),
                ],
                onChanged: (v) => setState(() => _role = v ?? _role),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            if (!_form.currentState!.validate()) return;
            s.inviteToOrg(_email.text, _role);
            Navigator.pop(context);
          },
          child: const Text('Send invite'),
        ),
      ],
    );
  }
}

/// What the session card shows: the phone number used to sign in, falling
/// back to the profile's phone or email for older sessions.
String _signedInAs(String? phone, UserProfile p) {
  if (phone != null && phone.isNotEmpty) return formatPhone(phone);
  return p.phone.isNotEmpty ? p.phone : p.email;
}
