import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../models/models.dart';
import '../../services/data_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common_widgets.dart';
import 'laundromat_settings_screen.dart';

/// Manager's Alerts tab: discrepancy reports and flagged machines across
/// every laundromat this manager owns, each with a "Clear" action.
class ManagerAlertsScreen extends StatelessWidget {
  const ManagerAlertsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final data = context.watch<DataService>();
    final managerId = data.managerIdForUser(data.currentUser!.id);
    final laundromats = data.laundromatsForManager(managerId);

    final reports = <DiscrepancyReport>[];
    final flaggedMachines = <Machine>[];
    for (final l in laundromats) {
      reports.addAll(data
          .reportsForLaundromat(l.id)
          .where((r) => r.status == ReportStatus.pending));
      flaggedMachines.addAll(
          data.machinesFor(l.id).where((m) => m.flagCount > 0));
    }

    final registrations = data.registrationAlertsFor(managerId);

    if (reports.isEmpty && flaggedMachines.isEmpty && registrations.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Alerts')),
        body: const EmptyState(
            icon: Icons.notifications_none,
            message: 'Nothing needs your attention right now'),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Alerts')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (registrations.isNotEmpty) ...[
            const Text('Registration',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            const SizedBox(height: 10),
            ...registrations.map((l) => _RegistrationCard(laundromat: l)),
            const SizedBox(height: 20),
          ],
          if (flaggedMachines.isNotEmpty) ...[
            const Text('Flagged Machines',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            const SizedBox(height: 10),
            ...flaggedMachines.map((m) => _FlaggedMachineCard(machine: m)),
            const SizedBox(height: 20),
          ],
          if (reports.isNotEmpty) ...[
            const Text('Discrepancy Reports',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            const SizedBox(height: 10),
            ...reports.map((r) => _ReportCard(report: r)),
          ],
        ],
      ),
    );
  }
}

class _FlaggedMachineCard extends StatelessWidget {
  final Machine machine;
  const _FlaggedMachineCard({required this.machine});

  @override
  Widget build(BuildContext context) {
    final data = context.watch<DataService>();
    final flags = data.flagsFor(machine.id);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.flag, size: 16, color: AppColors.danger),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(data.laundromatFor(machine.laundromatId).name,
                        style: const TextStyle(
                            fontWeight: FontWeight.w800, fontSize: 16)),
                    Text(machine.label,
                        style: const TextStyle(
                            fontSize: 12, color: AppColors.textSecondary)),
                  ],
                ),
              ),
              Text('${machine.flagCount} report(s)',
                  style: const TextStyle(
                      fontSize: 12, color: AppColors.textSecondary)),
            ],
          ),
          const SizedBox(height: 8),
          ...flags.take(3).map((f) => Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.comment_outlined,
                        size: 13, color: AppColors.textSecondary),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '${f.userName} (${DateFormat('d MMM').format(f.createdAt)})'
                        '${f.comment.isNotEmpty ? ': ${f.comment}' : ''}',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ),
              )),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              icon: const Icon(Icons.refresh, size: 16),
              label: const Text('Clear'),
              onPressed: () => data.resetFlags(machine.id),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReportCard extends StatelessWidget {
  final DiscrepancyReport report;
  const _ReportCard({required this.report});

  @override
  Widget build(BuildContext context) {
    final data = context.read<DataService>();
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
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
                    Text(data.laundromatFor(report.laundromatId).name,
                        style: const TextStyle(
                            fontWeight: FontWeight.w800, fontSize: 16)),
                  ],
                ),
              ),
              Text(DateFormat('d MMM, h:mm a').format(report.createdAt),
                  style: const TextStyle(
                      fontSize: 11, color: AppColors.textSecondary)),
            ],
          ),
          const SizedBox(height: 6),
          Text(report.description),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              icon: const Icon(Icons.store_outlined, size: 18),
              label: const Text('Laundromat Settings'),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => LaundromatSettingsScreen(
                  managerId: data.managerIdForUser(data.currentUser!.id),
                  laundromatId: report.laundromatId,
                ),
              )),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => data.decideDiscrepancy(report.id, false),
                  style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.danger,
                      side: const BorderSide(color: AppColors.danger)),
                  child: const Text('Reject'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton(
                  onPressed: () => data.decideDiscrepancy(report.id, true),
                  child: const Text('Clear'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// "Your registration was submitted / approved / rejected" alert.
class _RegistrationCard extends StatelessWidget {
  final Laundromat laundromat;
  const _RegistrationCard({required this.laundromat});

  @override
  Widget build(BuildContext context) {
    final data = context.read<DataService>();
    final l = laundromat;
    late final IconData icon;
    late final Color color;
    late final String text;
    switch (l.registrationStatus) {
      case AccountStatus.pending:
        icon = Icons.hourglass_top;
        color = AppColors.statusReserved;
        text = 'Your registration has been submitted and is awaiting approval.';
        break;
      case AccountStatus.approved:
        icon = Icons.check_circle;
        color = AppColors.statusAvailable;
        text = 'Approved. Your laundromat is now live for customers.';
        break;
      case AccountStatus.rejected:
        icon = Icons.cancel;
        color = AppColors.danger;
        text = 'Your registration was rejected.';
        break;
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: color),
              const SizedBox(width: 10),
              Expanded(
                child: Text(l.name,
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 16)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(text),
          if (l.registrationStatus != AccountStatus.pending)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => data.acknowledgeLaundromatStatus(l.id),
                child: const Text('Clear'),
              ),
            ),
        ],
      ),
    );
  }
}