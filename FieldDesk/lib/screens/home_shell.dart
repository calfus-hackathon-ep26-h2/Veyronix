/// The signed-in app: five tabs with a bottom navigation bar.
///
/// Layer: presentation. Tabs match the prototype's bottom navigation
/// (Home, Chats, Holds, Meetings, Settings) and the app opens on Chats.
/// Tabs stay alive in an [IndexedStack] so scroll positions and typed
/// searches survive switching.
library;

import 'package:flutter/material.dart';

import '../data/app_state.dart';
import 'chats_screen.dart';
import 'holds_screen.dart';
import 'home_screen.dart';
import 'meetings_screen.dart';
import 'settings_screen.dart';

/// Tab positions, so other code can refer to a tab by name.
abstract final class AppTab {
  static const home = 0;
  static const chats = 1;
  static const holds = 2;
  static const meetings = 3;
  static const settings = 4;
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, this.initialTab = AppTab.chats});

  /// Tab shown first. Chats, like the prototype.
  final int initialTab;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  late int _index = widget.initialTab;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final ids = s.myWorkspaces.map((w) => w.id).toSet();
    final counts = {
      AppTab.home: s.pendingActions.length,
      AppTab.chats: s.workspacesWithUnread.length,
      AppTab.holds: s.myPendingApprovals.length,
      AppTab.meetings:
          s.activeCalls.keys.where((wid) => ids.contains(wid)).length,
      AppTab.settings: 0,
    };

    /// Icon with a count badge when [tab] has something waiting.
    Widget badged(int tab, IconData icon) => Badge(
          isLabelVisible: counts[tab]! > 0,
          label: Text('${counts[tab]}'),
          child: Icon(icon),
        );

    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: const [
          HomeScreen(),
          ChatsScreen(),
          HoldsScreen(),
          MeetingsScreen(),
          SettingsScreen(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: [
          NavigationDestination(
            icon: badged(AppTab.home, Icons.space_dashboard_outlined),
            selectedIcon: badged(AppTab.home, Icons.space_dashboard_rounded),
            label: 'Home',
          ),
          NavigationDestination(
            icon: badged(AppTab.chats, Icons.chat_bubble_outline_rounded),
            selectedIcon: badged(AppTab.chats, Icons.chat_bubble_rounded),
            label: 'Chats',
          ),
          NavigationDestination(
            icon: badged(AppTab.holds, Icons.back_hand_outlined),
            selectedIcon: badged(AppTab.holds, Icons.back_hand_rounded),
            label: 'Holds',
          ),
          NavigationDestination(
            icon: badged(AppTab.meetings, Icons.videocam_outlined),
            selectedIcon: badged(AppTab.meetings, Icons.videocam_rounded),
            label: 'Meetings',
          ),
          const NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings_rounded),
            label: 'Settings',
          ),
        ],
      ),
    );
  }
}
