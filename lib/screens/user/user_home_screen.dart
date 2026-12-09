import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../services/data_service.dart';
import '../../services/selected_laundromat.dart';
import '../../theme/app_theme.dart';
import '../../widgets/role_shell.dart';
import 'find_laundromat_screen.dart';
import 'machine_list_screen.dart';
import 'menu_screen.dart';
import 'user_alerts_screen.dart';

/// Shell for the User role. Two tabs — Home and Menu — per the report's
/// navigation design. Home shows the machine list directly once a
/// laundromat has been chosen, and keeps showing that same laundromat on
/// every subsequent visit until "Switch Laundromat" is used from the Menu.
class UserHomeScreen extends StatefulWidget {
  const UserHomeScreen({super.key});

  @override
  State<UserHomeScreen> createState() => _UserHomeScreenState();
}

class _UserHomeScreenState extends State<UserHomeScreen> {
  final _selected = SelectedLaundromat();
  final _shell = RoleShellController();
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();
  bool _popupScheduled = false;
  DataService? _data;
  String? _ringing;

  // Built ONCE, not on every rebuild — each ShellTab carries its own
  // GlobalKey<NavigatorState>, and a fresh key every rebuild would make
  // Flutter think it's a brand new Navigator, wiping whatever screen you
  // were on back to the tab's root. See didChangeDependencies below for
  // why this widget no longer needs to rebuild on every DataService tick.
  late final List<ShellTab> _tabs = [
    ShellTab(
      label: 'Home',
      icon: Icons.search_outlined,
      selectedIcon: Icons.search,
      builder: (_) => const _UserHomeTab(),
    ),
    ShellTab(
      label: 'Alerts',
      icon: Icons.notifications_outlined,
      selectedIcon: Icons.notifications,
      builder: (_) => const UserAlertsScreen(),
    ),
    ShellTab(
      label: 'Menu',
      icon: Icons.menu_outlined,
      selectedIcon: Icons.menu,
      builder: (_) => const MenuScreen(),
    ),
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Listen to DataService manually (not via context.watch in build), so
    // a new notification only triggers a SnackBar — it never forces this
    // whole shell, and the nested Navigators inside it, to rebuild.
    final data = context.read<DataService>();
    if (!identical(_data, data)) {
      _data?.removeListener(_onDataChanged);
      _data = data;
      _data!.addListener(_onDataChanged);
    }
  }

  @override
  void dispose() {
    _data?.removeListener(_onDataChanged);
    _selected.dispose();
    super.dispose();
  }

  void _onDataChanged() {
    if (!mounted || _data == null) return;
    _checkPopups(_data!);
    final ringing = _data!.ringingMessage;
    if (ringing != _ringing) {
      setState(() => _ringing = ringing);
    }
  }

  /// Pops up a SnackBar for any new notification targeted at this user —
  /// e.g. "it's your turn", "your laundry is done" — instead of a dedicated
  /// alerts screen, and only for events that actually concern them.
  void _checkPopups(DataService data) {
    if (_popupScheduled) return;
    final uid = data.currentUser?.id;
    if (uid == null) return;
    final msgs = data.notificationsFor(uid);
    if (msgs.isEmpty) return;
    _popupScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _popupScheduled = false;
      data.acknowledgeNotifications(uid);
      for (final m in msgs) {
        _messengerKey.currentState?.showSnackBar(
          SnackBar(content: Text(m), duration: const Duration(seconds: 4)),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: _selected),
        Provider<RoleShellController>.value(value: _shell),
      ],
      child: ScaffoldMessenger(
        key: _messengerKey,
        child: Stack(
          children: [
            RoleShell(tabs: _tabs, controller: _shell),
            // A real alarm keeps ringing until it's dismissed — a SnackBar
            // alone disappears on its own after a few seconds, so this
            // banner sits on top of everything (including the bottom nav)
            // for as long as DataService.ringingMessage is set.
            if (_ringing != null)
              Positioned(
                left: 16,
                right: 16,
                bottom: 90,
                child: _AlarmBanner(
                  message: _ringing!,
                  onDismiss: () => _data?.dismissAlarm(),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _AlarmBanner extends StatelessWidget {
  final String message;
  final VoidCallback onDismiss;
  const _AlarmBanner({required this.message, required this.onDismiss});

  @override
  Widget build(BuildContext context) {
    return Material(
      elevation: 10,
      borderRadius: BorderRadius.circular(16),
      color: AppColors.primary,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
        child: Row(
          children: [
            const Icon(Icons.alarm, color: Colors.white),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(
                    color: Colors.white, fontWeight: FontWeight.w600),
              ),
            ),
            TextButton(
              onPressed: onDismiss,
              style: TextButton.styleFrom(foregroundColor: Colors.white),
              child: const Text('DISMISS'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Home tab root: shows the laundromat picker until one is chosen, then
/// shows that laundromat's machine list directly on every future visit.
class _UserHomeTab extends StatelessWidget {
  const _UserHomeTab();

  @override
  Widget build(BuildContext context) {
    final selected = context.watch<SelectedLaundromat>();
    final id = selected.laundromatId;
    if (id == null) {
      return FindLaundromatScreen(onSelected: selected.select);
    }
    return MachineListScreen(laundromatId: id);
  }
}