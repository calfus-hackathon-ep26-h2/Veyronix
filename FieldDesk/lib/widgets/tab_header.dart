/// Header shared by the five tabs (Home, Chats, Holds, Meetings, Settings).
///
/// Layer: presentation / shared widgets. Mirrors the prototype's tab app bar
/// (`appbar--home` in messaging-app-ui/js/navigation.js): ink bar with the
/// brand mark, a "HoldMyScope" overline above the tab title, then the tab's
/// own actions, the notification bell, the Personal Assistant and the
/// profile avatar. The bell's count comes from [AppState.unreadNotifications].
library;

import 'package:flutter/material.dart';

import '../data/app_state.dart';
import '../screens/notifications_screen.dart';
import '../screens/personal_assistant_screen.dart';
import '../screens/profile_screen.dart';
import '../theme/colors.dart';
import '../theme/theme.dart';
import 'brand.dart';

/// Ink header at the top of a tab, with optional content underneath
/// (search field, greeting) that shares the same dark background.
class TabHeader extends StatelessWidget {
  const TabHeader({
    super.key,
    required this.title,
    this.actions = const [],
    this.bottom,
  });

  /// Tab name, e.g. "Chats".
  final String title;

  /// Tab-specific buttons shown before the bell.
  final List<Widget> actions;

  /// Content below the title row, inside the ink area.
  final Widget? bottom;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Hms.ink,
      padding: EdgeInsets.fromLTRB(16, MediaQuery.paddingOf(context).top + 10,
          8, bottom == null ? 14 : 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const HmsLogo(size: 36, onDark: true),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Wordmark(size: 12.5, onDark: true),
                    const SizedBox(height: 2),
                    Text(title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: T.display(24, color: Hms.paper)),
                  ],
                ),
              ),
              ...actions,
              const NotificationBell(),
              const _AssistantButton(),
              const _ProfileAvatar(),
              const SizedBox(width: 6),
            ],
          ),
          if (bottom != null) ...[
            const SizedBox(height: 16),
            Padding(padding: const EdgeInsets.only(right: 8), child: bottom!),
          ],
        ],
      ),
    );
  }
}

/// Icon button styled for the ink header.
class HeaderIconButton extends StatelessWidget {
  const HeaderIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: Icon(icon, color: Hms.paper),
      );
}

/// Bell with the unread count; opens the notifications list.
class NotificationBell extends StatelessWidget {
  const NotificationBell({super.key});

  @override
  Widget build(BuildContext context) {
    final n = AppScope.of(context).unreadNotifications;
    return IconButton(
      tooltip: n == 0 ? 'Notifications' : 'Notifications, $n unread',
      onPressed: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const NotificationsScreen()),
      ),
      icon: Badge(
        isLabelVisible: n > 0,
        label: Text(n > 9 ? '9+' : '$n'),
        backgroundColor: Hms.orange,
        textColor: Hms.ink,
        child: const Icon(Icons.notifications_none_rounded, color: Hms.paper),
      ),
    );
  }
}

/// Opens the private Personal Assistant (across your workspaces).
class _AssistantButton extends StatelessWidget {
  const _AssistantButton();

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Material(
          color: Hms.ink3,
          shape: const CircleBorder(),
          child: IconButton(
            tooltip: 'Personal Assistant',
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const PersonalAssistantScreen())),
            icon: const Icon(Icons.auto_awesome_outlined,
                color: Hms.orange, size: 20),
          ),
        ),
      );
}

/// Your initials; opens the profile.
class _ProfileAvatar extends StatelessWidget {
  const _ProfileAvatar();

  @override
  Widget build(BuildContext context) {
    final p = AppScope.of(context).profile;
    return Semantics(
      button: true,
      label: 'Your profile',
      excludeSemantics: true,
      child: InkResponse(
        radius: 24,
        onTap: () => Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const ProfileScreen())),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: CircleAvatar(
            radius: 18,
            backgroundColor: Hms.orange,
            child: Text(p.initials, style: T.display(14, color: Hms.ink)),
          ),
        ),
      ),
    );
  }
}
