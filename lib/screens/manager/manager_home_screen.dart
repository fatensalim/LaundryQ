import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../services/data_service.dart';
import '../../services/selected_laundromat.dart';
import '../../widgets/common_widgets.dart';
import '../../widgets/role_shell.dart';
import '../user/find_laundromat_screen.dart';
import '../user/machine_list_screen.dart';
import 'manager_alerts_screen.dart';
import 'manager_menu_screen.dart';

/// Shell for the Laundry Manager role: Home / Alerts / Menu.
/// Home lists the manager's APPROVED laundromats with the same search screen
/// customers use (no status labels), or goes straight to the laundromat when
/// there is only one. A laundromat still waiting for approval is not shown
/// here; its status is an alert under Alerts.
class ManagerHomeScreen extends StatefulWidget {
  const ManagerHomeScreen({super.key});

  @override
  State<ManagerHomeScreen> createState() => _ManagerHomeScreenState();
}

class _ManagerHomeScreenState extends State<ManagerHomeScreen> {
  final _selected = SelectedLaundromat();

  // Built ONCE — see the matching comment in user_home_screen.dart for why
  // this must never be recreated on every build (it would reset navigation).
  late final List<ShellTab> _tabs = [
    ShellTab(
      label: 'Home',
      icon: Icons.local_laundry_service_outlined,
      selectedIcon: Icons.local_laundry_service,
      builder: (_) => const _ManagerHomeTab(),
    ),
    ShellTab(
      label: 'Alerts',
      icon: Icons.notifications_outlined,
      selectedIcon: Icons.notifications,
      builder: (_) => const ManagerAlertsScreen(),
    ),
    ShellTab(
      label: 'Menu',
      icon: Icons.menu_outlined,
      selectedIcon: Icons.menu,
      builder: (_) => const ManagerMenuScreen(),
    ),
  ];

  @override
  void dispose() {
    _selected.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider.value(
      value: _selected,
      child: RoleShell(tabs: _tabs),
    );
  }
}

class _ManagerHomeTab extends StatelessWidget {
  const _ManagerHomeTab();

  @override
  Widget build(BuildContext context) {
    final data = context.watch<DataService>();
    final selected = context.watch<SelectedLaundromat>();
    final managerId = data.managerIdForUser(data.currentUser!.id);
    final approved = data.approvedLaundromatsForManager(managerId);

    if (approved.isEmpty) {
      final waiting = data.registrationAlertsFor(managerId).isNotEmpty;
      return Scaffold(
        appBar: AppBar(title: const Text('Home')),
        body: EmptyState(
          icon: Icons.store_mall_directory_outlined,
          message: waiting
              ? 'No approved laundromat yet. Check Alerts for your '
                  'registration status.'
              : 'No laundromats yet. Use Menu > Register New Laundromat.',
        ),
      );
    }

    // Only one approved laundromat? Show it directly, no need to pick.
    final chosen = selected.laundromatId != null &&
            approved.any((l) => l.id == selected.laundromatId)
        ? selected.laundromatId
        : (approved.length == 1 ? approved.first.id : null);

    if (chosen == null) {
      return FindLaundromatScreen(
        managerId: managerId,
        onSelected: (id) => context.read<SelectedLaundromat>().select(id),
      );
    }
    return MachineListScreen(laundromatId: chosen, managerMode: true);
  }
}