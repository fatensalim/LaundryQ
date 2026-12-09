import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../services/data_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common_widgets.dart';

/// Figure 28: Flag faulty machine page.
/// Figure 29: Comment for faulty machines.
/// RLQ-018: flag a machine as faulty with a comment, visible to all users.
/// A user may only have one outstanding flag per machine at a time — the
/// "Flag" button disables itself once they've already flagged it, and stays
/// disabled until the Laundry Manager resets that machine's flags.
class FlagMachineScreen extends StatefulWidget {
  final String machineId;
  const FlagMachineScreen({super.key, required this.machineId});

  @override
  State<FlagMachineScreen> createState() => _FlagMachineScreenState();
}

class _FlagMachineScreenState extends State<FlagMachineScreen> {
  final _comment = TextEditingController();

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final data = context.watch<DataService>();
    final machine = data.machine(widget.machineId);
    final flags = data.flagsFor(widget.machineId);
    final alreadyFlagged =
        data.hasFlagged(widget.machineId, data.currentUser!.id);

    return Scaffold(
      appBar: AppBar(title: Text('Flag ${machine.label}')),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.flag, color: AppColors.danger),
                const SizedBox(width: 8),
                Text('Flagged ${machine.flagCount} time(s)',
                    style: const TextStyle(fontWeight: FontWeight.w600)),
              ],
            ),
            const SizedBox(height: 16),
            if (alreadyFlagged)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.statusReserved.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.info_outline, color: AppColors.statusReserved),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        "You've already flagged this machine. You can flag "
                        'it again once the manager resolves the issue and '
                        'resets its flags.',
                      ),
                    ),
                  ],
                ),
              )
            else ...[
              AppTextField(
                label: 'Describe the issue',
                controller: _comment,
                maxLines: 3,
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  icon: const Icon(Icons.flag_outlined),
                  label: const Text('Flag this Machine'),
                  onPressed: () {
                    if (_comment.text.trim().isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                            content: Text('Please describe the issue first.')),
                      );
                      return;
                    }
                    final ok =
                        data.flagMachine(widget.machineId, _comment.text.trim());
                    if (ok) {
                      _comment.clear();
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Machine flagged. Thanks!')),
                      );
                    } else {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(data.flagError ?? 'Could not flag')),
                      );
                    }
                  },
                ),
              ),
            ],
            const SizedBox(height: 24),
            const Text('Reported issues',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            const SizedBox(height: 10),
            Expanded(
              child: flags.isEmpty
                  ? const EmptyState(
                      icon: Icons.check_circle_outline,
                      message: 'No issues reported yet')
                  : ListView.separated(
                      itemCount: flags.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (context, i) {
                        final f = flags[i];
                        return Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Padding(
                                padding: EdgeInsets.only(top: 2),
                                child: Icon(Icons.flag,
                                    size: 16, color: AppColors.danger),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(f.userName,
                                              style: const TextStyle(
                                                  fontWeight: FontWeight.w600)),
                                        ),
                                        Text(
                                          DateFormat('d MMM, h:mm a')
                                              .format(f.createdAt),
                                          style: const TextStyle(
                                              fontSize: 11,
                                              color: AppColors.textSecondary),
                                        ),
                                      ],
                                    ),
                                    if (f.comment.isNotEmpty) ...[
                                      const SizedBox(height: 6),
                                      Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          const Icon(Icons.comment_outlined,
                                              size: 14,
                                              color: AppColors.textSecondary),
                                          const SizedBox(width: 6),
                                          Expanded(child: Text(f.comment)),
                                        ],
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
