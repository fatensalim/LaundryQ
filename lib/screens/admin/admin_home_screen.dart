import 'package:flutter/material.dart';
import '../../widgets/role_shell.dart';
import 'admin_alerts_screen.dart';
import 'admin_menu_screen.dart';

/// Shell for the Administrator role: just Alerts and Menu. Browsing
/// laundromats/machines is a Laundry Manager capability, not an Admin one —
/// the Administrator's only job is reviewing pending manager accounts and
/// laundromat registrations (Alerts) and logging out (Menu).
class AdminHomeScreen extends StatefulWidget {
  const AdminHomeScreen({super.key});

  @override
  State<AdminHomeScreen> createState() => _AdminHomeScreenState();
}

class _AdminHomeScreenState extends State<AdminHomeScreen> {
  // Built ONCE — see the matching comment in user_home_screen.dart for why
  // this must never be recreated on every build (it would reset navigation).
  late final List<ShellTab> _tabs = [
    ShellTab(
      label: 'Alerts',
      icon: Icons.notifications_outlined,
      selectedIcon: Icons.notifications,
      builder: (_) => const AdminAlertsScreen(),
    ),
    ShellTab(
      label: 'Menu',
      icon: Icons.menu_outlined,
      selectedIcon: Icons.menu,
      builder: (_) => const AdminMenuScreen(),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return RoleShell(tabs: _tabs);
  }
}
