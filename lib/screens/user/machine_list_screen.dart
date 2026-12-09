import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/models.dart';
import '../../services/data_service.dart';
import '../../services/selected_laundromat.dart';
import '../../widgets/common_widgets.dart';
import 'find_laundromat_screen.dart';
import 'machine_detail_screen.dart';
import 'discrepancy_screen.dart';

/// Figure 24: List of machines.
///
/// When [managerMode] is true (the Laundry Manager's Home tab), tapping a
/// machine opens the same detail screen — same live queue, same live
/// countdown — but with an Enable/Disable control instead of Join
/// Queue/Use Machine, since the manager isn't a queue participant.
class MachineListScreen extends StatelessWidget {
  final String laundromatId;
  final bool managerMode;
  const MachineListScreen({
    super.key,
    required this.laundromatId,
    this.managerMode = false,
  });

  @override
  Widget build(BuildContext context) {
    final data = context.watch<DataService>();
    final laundromat = data.laundromatFor(laundromatId);
    final machines = data.machinesFor(laundromatId);
    final washers =
        machines.where((m) => m.machineType == MachineType.washer).toList();
    final dryers =
        machines.where((m) => m.machineType == MachineType.dryer).toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(laundromat.name),
        actions: [
          TextButton.icon(
            icon: const Icon(Icons.swap_horiz),
            label: const Text('Switch'),
            onPressed: () {
              // Same picker for everyone; a manager only sees their own.
              final data = context.read<DataService>();
              final selected = context.read<SelectedLaundromat>();
              Navigator.of(context).push(MaterialPageRoute(
                builder: (pickerContext) => FindLaundromatScreen(
                  managerId: managerMode
                      ? data.managerIdForUser(data.currentUser!.id)
                      : null,
                  onSelected: (id) {
                    selected.select(id);
                    Navigator.of(pickerContext).pop();
                  },
                ),
              ));
            },
          ),
          // Reporting a discrepancy is for customers; managers fix the counts
          // in Laundromat Settings instead.
          if (!managerMode)
            IconButton(
              icon: const Icon(Icons.report_gmailerrorred_outlined),
              tooltip: 'Report a discrepancy',
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => DiscrepancyScreen(laundromatId: laundromatId),
              )),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            managerMode
                ? 'Tap a machine to view its queue, enable/disable it, or resolve flags'
                : 'Tap a machine to view details',
            style: const TextStyle(color: Colors.black54),
          ),
          const SizedBox(height: 16),
          if (washers.isNotEmpty) ...[
            const _SectionLabel(icon: Icons.water_drop, label: 'Washers'),
            const SizedBox(height: 10),
            _MachineGrid(machines: washers, managerMode: managerMode),
            const SizedBox(height: 22),
          ],
          if (dryers.isNotEmpty) ...[
            const _SectionLabel(
                icon: Icons.local_fire_department, label: 'Dryers'),
            const SizedBox(height: 10),
            _MachineGrid(machines: dryers, managerMode: managerMode),
          ],
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final IconData icon;
  final String label;
  const _SectionLabel({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 18),
        const SizedBox(width: 6),
        Text(label,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
      ],
    );
  }
}

class _MachineGrid extends StatelessWidget {
  final List<Machine> machines;
  final bool managerMode;
  const _MachineGrid({required this.machines, this.managerMode = false});

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: machines.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: 1.15,
      ),
      itemBuilder: (context, i) {
        final m = machines[i];
        return MachineCard(
          machine: m,
          onTap: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) =>
                MachineDetailScreen(machineId: m.id, managerMode: managerMode),
          )),
        );
      },
    );
  }
}