import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/models.dart';
import '../../services/data_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common_widgets.dart';

/// User's Alerts tab: the machine reports they sent and the status of their
/// discrepancy reports. Finished ones can be cleared so they don't pile up.
class UserAlertsScreen extends StatelessWidget {
  const UserAlertsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final data = context.watch<DataService>();
    final uid = data.currentUser!.id;
    final flags = data.myFlags(uid);
    final reports = data.reportsByUser(uid);

    return Scaffold(
      appBar: AppBar(title: const Text('Alerts')),
      body: (flags.isEmpty && reports.isEmpty)
          ? const EmptyState(
              icon: Icons.notifications_none, message: 'No reports yet')
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                if (flags.isNotEmpty) ...[
                  const Text('Machine reports',
                      style:
                          TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                  const SizedBox(height: 10),
                  ...flags.map((f) {
                    final m = data.machine(f.machineId);
                    return _ReportTile(
                      title: data.laundromatFor(m.laundromatId).name,
                      subtitle: m.label,
                      body: f.comment.isEmpty ? 'Machine reported' : f.comment,
                      status: 'Reported',
                      onClear: () => data.withdrawFlag(f.id),
                    );
                  }),
                  const SizedBox(height: 16),
                ],
                if (reports.isNotEmpty) ...[
                  const Text('Discrepancy reports',
                      style:
                          TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                  const SizedBox(height: 10),
                  ...reports.map((r) => _ReportTile(
                        title: data.laundromatFor(r.laundromatId).name,
                        body: r.description,
                        status: r.status.name[0].toUpperCase() +
                            r.status.name.substring(1),
                        // A pending report stays until the manager decides.
                        onClear: r.status == ReportStatus.pending
                            ? null
                            : () => data.clearMyReport(r.id),
                      )),
                ],
              ],
            ),
    );
  }
}

class _ReportTile extends StatelessWidget {
  final String title;
  final String? subtitle;
  final String body;
  final String status;
  final VoidCallback? onClear;
  const _ReportTile({
    required this.title,
    this.subtitle,
    required this.body,
    required this.status,
    this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    Color color;
    switch (status) {
      case 'Resolved':
        color = AppColors.statusAvailable;
        break;
      case 'Rejected':
        color = AppColors.danger;
        break;
      default:
        color = AppColors.statusReserved;
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: const TextStyle(
                            fontWeight: FontWeight.w800, fontSize: 15)),
                    if (subtitle != null)
                      Text(subtitle!,
                          style: const TextStyle(
                              fontSize: 12, color: AppColors.textSecondary)),
                  ],
                ),
              ),
              StatusPill(label: status, color: color),
            ],
          ),
          const SizedBox(height: 6),
          Text(body),
          if (onClear != null)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(onPressed: onClear, child: const Text('Clear')),
            ),
        ],
      ),
    );
  }
}