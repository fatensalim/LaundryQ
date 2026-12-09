import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/models.dart';
import '../../services/data_service.dart';
import '../../services/selected_laundromat.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common_widgets.dart';
import '../../widgets/cycle_times_editor.dart';

/// Manager: one place for a laundromat's details — how many washers/dryers it
/// has and which cycle times customers can choose.
class LaundromatSettingsScreen extends StatefulWidget {
  final String managerId;

  /// Open directly on this laundromat (e.g. from a discrepancy report).
  final String? laundromatId;
  const LaundromatSettingsScreen(
      {super.key, required this.managerId, this.laundromatId});

  @override
  State<LaundromatSettingsScreen> createState() =>
      _LaundromatSettingsScreenState();
}

class _LaundromatSettingsScreenState extends State<LaundromatSettingsScreen> {
  String? _id;
  void _select(Laundromat l) {
    _id = l.id;
  }

  void _snack(String msg) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

  @override
  Widget build(BuildContext context) {
    final data = context.watch<DataService>();
    final laundromats = data.approvedLaundromatsForManager(widget.managerId);

    if (laundromats.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Laundromat Settings')),
        body: const EmptyState(
            icon: Icons.store_mall_directory_outlined,
            message: 'No approved laundromats yet'),
      );
    }
    if (_id == null || !laundromats.any((l) => l.id == _id)) {
      final preferred =
          widget.laundromatId ?? context.read<SelectedLaundromat>().laundromatId;
      _select(laundromats.firstWhere((l) => l.id == preferred,
          orElse: () => laundromats.first));
    }
    final laundromat = laundromats.firstWhere((l) => l.id == _id);

    return Scaffold(
      appBar: AppBar(title: const Text('Laundromat Settings')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          _Card(
            child: Row(
              children: [
                const CircleAvatar(
                  radius: 24,
                  backgroundColor: AppColors.background,
                  child: Icon(Icons.store, color: AppColors.primary),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(laundromat.name,
                          style: const TextStyle(
                              fontWeight: FontWeight.w700, fontSize: 16)),
                      if (laundromat.address.isNotEmpty)
                        Text(laundromat.address,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: AppColors.textSecondary, fontSize: 13)),
                    ],
                  ),
                ),
                if (laundromats.length > 1)
                  PopupMenuButton<String>(
                    icon: const Icon(Icons.swap_horiz),
                    tooltip: 'Switch laundromat',
                    onSelected: (v) => setState(
                        () => _select(laundromats.firstWhere((l) => l.id == v))),
                    itemBuilder: (_) => laundromats
                        .map((l) =>
                            PopupMenuItem(value: l.id, child: Text(l.name)))
                        .toList(),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _Card(
            title: 'Machines',
            child: Column(
              children: [
                _CountRow(
                  icon: Icons.water_drop,
                  color: const Color(0xFF4FA3E3),
                  label: 'Washers',
                  count: data.machineCount(_id!, MachineType.washer),
                  onAdd: () => data.addMachine(_id!, MachineType.washer),
                  onRemove: () {
                    final err = data.removeLastMachine(_id!, MachineType.washer);
                    if (err != null) _snack(err);
                  },
                ),
                const Divider(height: 24),
                _CountRow(
                  icon: Icons.local_fire_department,
                  color: const Color(0xFFE97A3B),
                  label: 'Dryers',
                  count: data.machineCount(_id!, MachineType.dryer),
                  onAdd: () => data.addMachine(_id!, MachineType.dryer),
                  onRemove: () {
                    final err = data.removeLastMachine(_id!, MachineType.dryer);
                    if (err != null) _snack(err);
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _Card(
            title: 'Cycle times',
            child: Builder(builder: (context) {
              final machines = data.machinesFor(_id!);
              if (machines.isEmpty) {
                return const Text('No machines yet',
                    style: TextStyle(color: AppColors.textSecondary));
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                      'Set the first washer and the first dryer. The other '
                      'machines follow them until you change them.',
                      style: TextStyle(
                          fontSize: 12, color: AppColors.textSecondary)),
                  const SizedBox(height: 8),
                  for (final m in machines)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        m.machineType == MachineType.washer
                            ? Icons.water_drop
                            : Icons.local_fire_department,
                        color: m.machineType == MachineType.washer
                            ? const Color(0xFF4FA3E3)
                            : const Color(0xFFE97A3B),
                      ),
                      title: Text(m.label),
                      subtitle: Text(data.machineTimesLabel(m.id)),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => showModalBottomSheet(
                        context: context,
                        isScrollControlled: true,
                        builder: (_) => _MachineTimesSheet(machineId: m.id),
                      ),
                    ),
                ],
              );
            }),
          ),
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  final String? title;
  final Widget child;
  const _Card({this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [
          BoxShadow(
              color: Color(0x12000000), blurRadius: 8, offset: Offset(0, 2)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null) ...[
            Text(title!,
                style:
                    const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            const SizedBox(height: 14),
          ],
          child,
        ],
      ),
    );
  }
}

class _CountRow extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final int count;
  final VoidCallback onAdd;
  final VoidCallback onRemove;
  const _CountRow({
    required this.icon,
    required this.color,
    required this.label,
    required this.count,
    required this.onAdd,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        CircleAvatar(
          radius: 18,
          backgroundColor: color.withValues(alpha: 0.15),
          child: Icon(icon, color: color, size: 20),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(label,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
        ),
        Container(
          decoration: BoxDecoration(
            color: AppColors.background,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Row(
            children: [
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: count == 0 ? null : onRemove,
                icon: const Icon(Icons.remove),
              ),
              SizedBox(
                width: 28,
                child: Text('$count',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 16)),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: onAdd,
                icon: const Icon(Icons.add),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Bottom sheet for one machine's cycle times. The first washer / first dryer
/// is always edited directly; every other machine can follow it or have its own.
class _MachineTimesSheet extends StatefulWidget {
  final String machineId;
  const _MachineTimesSheet({required this.machineId});

  @override
  State<_MachineTimesSheet> createState() => _MachineTimesSheetState();
}

class _MachineTimesSheetState extends State<_MachineTimesSheet> {
  late final bool _isFirst;
  late bool _follow;
  late final CycleTimesController _c;

  @override
  void initState() {
    super.initState();
    final data = context.read<DataService>();
    _isFirst = data.isFirstOfType(widget.machineId);
    _follow = !_isFirst && !data.machineHasOwnTimes(widget.machineId);
    _c = CycleTimesController(
      custom: data.effectiveCustomFor(widget.machineId),
      defaultSeconds: data.defaultCycleSecondsFor(widget.machineId),
    );
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final data = context.read<DataService>();
    final label = data.machine(widget.machineId).label;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
            if (!_isFirst)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('Same as ${data.firstOfTypeLabel(widget.machineId)}'),
                value: _follow,
                onChanged: (v) => setState(() => _follow = v),
              ),
            if (_isFirst || !_follow) ...[
              const SizedBox(height: 8),
              CycleTimesEditor(controller: _c),
            ],
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () {
                  data.updateMachineCycleOptions(
                    widget.machineId,
                    _follow ? null : _c.custom,
                    _follow ? null : _c.defaultSeconds,
                  );
                  Navigator.of(context).pop();
                },
                child: const Text('Save'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}