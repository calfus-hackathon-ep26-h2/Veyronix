import 'package:flutter/material.dart';

import '../data/app_state.dart';
import 'chats_screen.dart';
import 'holds_screen.dart';
import 'home_screen.dart';
import 'money_screen.dart';
import 'profile_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final openHolds = s.myPendingApprovals.length;
    final unread = s.workspacesWithUnread.length;

    Widget badged(IconData icon, int n) => Badge(
          isLabelVisible: n > 0,
          label: Text('$n'),
          child: Icon(icon),
        );

    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: const [
          HomeScreen(),
          ChatsScreen(),
          HoldsScreen(),
          MoneyScreen(),
          ProfileScreen(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.space_dashboard_outlined),
            selectedIcon: Icon(Icons.space_dashboard_rounded),
            label: 'Home',
          ),
          NavigationDestination(
            icon: badged(Icons.chat_bubble_outline_rounded, unread),
            selectedIcon: badged(Icons.chat_bubble_rounded, unread),
            label: 'Chats',
          ),
          NavigationDestination(
            icon: badged(Icons.back_hand_outlined, openHolds),
            selectedIcon: badged(Icons.back_hand_rounded, openHolds),
            label: 'Holds',
          ),
          const NavigationDestination(
            icon: Icon(Icons.account_balance_wallet_outlined),
            selectedIcon: Icon(Icons.account_balance_wallet_rounded),
            label: 'Money',
          ),
          const NavigationDestination(
            icon: Icon(Icons.person_outline_rounded),
            selectedIcon: Icon(Icons.person_rounded),
            label: 'Profile',
          ),
        ],
      ),
    );
  }
}
