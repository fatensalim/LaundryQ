import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// One tab in a [RoleShell]: an icon/label for the NavigationBar, and a
/// builder for that tab's ROOT screen. Each tab gets its own [Navigator],
/// so pushing a detail screen (machine detail, flag, discrepancy, settings,
/// ...) from within a tab stays inside that tab's own stack — the outer
/// Scaffold's bottomNavigationBar never disappears, and the device back
/// button naturally pops the innermost screen first, matching normal app
/// behaviour ("back button" + "nav bar on every screen").
class ShellTab {
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final WidgetBuilder builder;
  final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

  ShellTab({
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.builder,
  });
}

/// Lets a screen inside one tab jump to another tab (e.g. Menu -> Home after
/// picking a laundromat) without the user having to tap the nav bar.
class RoleShellController {
  _RoleShellState? _state;

  void goToTab(int index) => _state?._goTo(index);
}

class RoleShell extends StatefulWidget {
  final List<ShellTab> tabs;
  final RoleShellController? controller;
  const RoleShell({super.key, required this.tabs, this.controller});

  @override
  State<RoleShell> createState() => _RoleShellState();
}

class _RoleShellState extends State<RoleShell> {
  int _index = 0;

  @override
  void initState() {
    super.initState();
    widget.controller?._state = this;
  }

  @override
  void dispose() {
    if (widget.controller?._state == this) widget.controller?._state = null;
    super.dispose();
  }

  void _goTo(int index) {
    // Land on the tab's root screen so a newly selected laundromat shows.
    widget.tabs[index].navigatorKey.currentState?.popUntil((r) => r.isFirst);
    setState(() => _index = index);
  }

  Future<bool> _onWillPop() async {
    final nav = widget.tabs[_index].navigatorKey.currentState;
    if (nav != null && nav.canPop()) {
      nav.pop();
      return false;
    }
    if (_index != 0) {
      setState(() => _index = 0);
      return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final shouldPop = await _onWillPop();
        if (shouldPop && context.mounted) {
          Navigator.of(context).maybePop();
        }
      },
      child: Scaffold(
        body: IndexedStack(
          index: _index,
          children: [
            for (final tab in widget.tabs)
              Navigator(
                key: tab.navigatorKey,
                onGenerateRoute: (settings) =>
                    MaterialPageRoute(builder: tab.builder),
              ),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _index,
          backgroundColor: Colors.white,
          indicatorColor: AppColors.background,
          onDestinationSelected: (i) {
            if (i == _index) {
              // Tapping the already-active tab pops it back to its root,
              // matching common app behaviour.
              widget.tabs[i].navigatorKey.currentState
                  ?.popUntil((r) => r.isFirst);
            } else {
              setState(() => _index = i);
            }
          },
          destinations: [
            for (final tab in widget.tabs)
              NavigationDestination(
                icon: Icon(tab.icon),
                selectedIcon: Icon(tab.selectedIcon),
                label: tab.label,
              ),
          ],
        ),
      ),
    );
  }
}