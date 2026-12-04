/// Settings tab: your profile, money, contract follow-ups, notifications and
/// the session, in one list.
///
/// Layer: presentation. A hub that links to existing screens rather than
/// duplicating them (Profile, Bills & payments, Reminders, SLA Clock,
/// Notifications). Visual reference: the prototype's Settings tab
/// (`App.tabs.settings` in messaging-app-ui): profile card, then grouped
/// rows with an icon tile, a one-line summary and a chevron.
library;

import 'package:flutter/material.dart';

import '../core/auth/session_controller.dart';
import '../data/app_state.dart';
import '../theme/colors.dart';
import '../theme/theme.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import '../widgets/tab_header.dart';
import 'complaints_screen.dart';
import 'money_screen.dart';
import 'notifications_screen.dart';
import 'profile_screen.dart';
import 'reminders_screen.dart';
import 'workspace/workspace_widgets.dart';

/// Grouped settings rows under the shared tab header.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  /// Pushes [page] on the root navigator.
  static void _open(BuildContext context, Widget page) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));

  /// Confirms, then signs out (revokes tokens and clears this device).
  Future<void> _signOut(BuildContext context) async {
    final session = SessionScope.read(context);
    final ok = await confirmAction(
      context,
      title: 'Sign out?',
      body:
          'You will verify your phone number again to sign in. Data on this device is cleared.',
      confirm: 'Sign out',
    );
    if (ok) await session.signOut();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = s.profile;
    final overdue = s.overdueInvoices.length;
    final complaints = s.openComplaints.length;
    final unread = s.unreadNotifications;

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          const SliverToBoxAdapter(child: TabHeader(title: 'Settings')),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
            sliver: SliverList.list(
              children: [
                HmsCard(
                  padding: const EdgeInsets.all(16),
                  onTap: () => _open(context, const ProfileScreen()),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 28,
                        backgroundColor: Hms.orange,
                        child: Text(p.initials,
                            style: T.display(20, color: Hms.ink)),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(p.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: T.display(19)),
                            Text(
                              [if (p.title.isNotEmpty) p.title, s.org.name]
                                  .join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: T.body(13.5, color: Hms.slate),
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.chevron_right_rounded, color: Hms.muted),
                    ],
                  ),
                ),
                const _Group('Account'),
                _SettingsGroup(children: [
                  _SettingsRow(
                    icon: Icons.apartment_rounded,
                    title: 'Organizations and invitations',
                    subtitle:
                        '${s.companies.length} organization${s.companies.length == 1 ? '' : 's'} · ${s.incomingInvites.length} invitation${s.incomingInvites.length == 1 ? '' : 's'}',
                    badge: s.incomingInvites.length,
                    onTap: () => _open(context, const ProfileScreen()),
                  ),
                  _SettingsRow(
                    icon: Icons.vpn_key_outlined,
                    title: 'Join a room with a code',
                    subtitle: 'From a client or partner, e.g. NW-2417',
                    onTap: () => showJoinWorkspaceDialog(context),
                  ),
                ]),
                const _Group('Money and follow-ups'),
                _SettingsGroup(children: [
                  _SettingsRow(
                    icon: Icons.account_balance_wallet_outlined,
                    title: 'Bills and payments',
                    subtitle: overdue == 0
                        ? '${inr(s.totalLeakage)} at risk across rooms'
                        : '$overdue overdue · ${inr(s.totalLeakage)} at risk',
                    badge: overdue,
                    onTap: () => _open(context, const MoneyScreen()),
                  ),
                  _SettingsRow(
                    icon: Icons.timer_outlined,
                    title: 'SLA Clock',
                    subtitle: complaints == 0
                        ? 'No open complaints'
                        : '$complaints complaint${complaints == 1 ? '' : 's'} running',
                    badge: complaints,
                    onTap: () => _open(context, const ComplaintsScreen()),
                  ),
                  _SettingsRow(
                    icon: Icons.alarm_rounded,
                    title: 'Reminders',
                    subtitle: 'Renewals, milestones and deadlines',
                    onTap: () => _open(context, const RemindersScreen()),
                  ),
                ]),
                const _Group('App'),
                _SettingsGroup(children: [
                  _SettingsRow(
                    icon: Icons.notifications_none_rounded,
                    title: 'Notifications',
                    subtitle: unread == 0 ? 'All read' : '$unread unread',
                    badge: unread,
                    onTap: () => _open(context, const NotificationsScreen()),
                  ),
                  _SettingsRow(
                    icon: Icons.logout_rounded,
                    title: 'Sign out',
                    subtitle: 'Revokes this device’s session',
                    danger: true,
                    onTap: () => _signOut(context),
                  ),
                ]),
                const SizedBox(height: 18),
                Center(
                  child: Text('HoldMyScope by Team Veyronix',
                      style: T.body(12.5, color: Hms.muted)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Small uppercase label above a group of rows.
class _Group extends StatelessWidget {
  const _Group(this.label);
  final String label;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(6, 22, 6, 8),
        child: Text(label.toUpperCase(),
            style: T.eyebrow(color: Hms.slate, size: 11.5)),
      );
}

/// Rounded card holding rows separated by hairlines.
class _SettingsGroup extends StatelessWidget {
  const _SettingsGroup({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => HmsCard(
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) const Divider(height: 1, indent: 62),
              children[i],
            ],
          ],
        ),
      );
}

/// One settings row: icon tile, title, summary, optional count, chevron.
class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.badge = 0,
    this.danger = false,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final int badge;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final fg = danger ? Hms.ember : Hms.ink;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: danger ? Hms.additionalBg : Hms.doneBg,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, size: 20, color: fg),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: T.body(15.5, color: fg, weight: FontWeight.w600)),
                  Text(subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: T.body(13, color: Hms.muted)),
                ],
              ),
            ),
            if (badge > 0)
              Container(
                margin: const EdgeInsets.only(left: 8),
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: Hms.orange,
                  borderRadius: BorderRadius.circular(999),
                ),
                child:
                    Text('$badge', style: T.body(12, weight: FontWeight.w700)),
              ),
            if (!danger)
              const Icon(Icons.chevron_right_rounded, color: Hms.muted),
          ],
        ),
      ),
    );
  }
}
