import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../models/models.dart';
import '../../services/data_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common_widgets.dart';
import 'admin_alerts_screen.dart';

/// Full registration details for one manager: their account, supporting
/// document, and every laundromat they registered (address, location, number
/// of machines, starting cycle times), with Approve / Reject where pending.
class AdminRegistrationDetailScreen extends StatelessWidget {
  final String managerId;
  const AdminRegistrationDetailScreen({super.key, required this.managerId});

  @override
  Widget build(BuildContext context) {
    final data = context.watch<DataService>();
    final profile = data.managerProfile(managerId);
    final user = data.userFor(profile.userId);
    final laundromats = data.laundromatsForManager(managerId);
    final fmt = DateFormat('d MMM y, h:mm a');

    return Scaffold(
      appBar: AppBar(title: const Text('Registration Details')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          _Section(
            title: 'Account',
            trailing: _statusPill(profile.accountStatus),
            children: [
              _Row('Name', user.name),
              _Row('Email', user.email),
              _Row('Contact', profile.contactNumber),
              _Row('Registered', fmt.format(user.createdAt)),
              Row(
                children: [
                  const SizedBox(
                    width: 96,
                    child: Text('Document',
                        style: TextStyle(color: AppColors.textSecondary)),
                  ),
                  Expanded(
                    child: Text(profile.supportingDocument,
                        overflow: TextOverflow.ellipsis),
                  ),
                  TextButton(
                    onPressed: () =>
                        showSupportingDocument(context, data, managerId),
                    child: const Text('View'),
                  ),
                ],
              ),
              if (profile.accountStatus == AccountStatus.pending)
                _DecisionRow(
                  onReject: () => data.decideManager(managerId, false),
                  onApprove: () => data.decideManager(managerId, true),
                ),
            ],
          ),
          const SizedBox(height: 16),
          ...laundromats.map((l) {
            final washers = data.machineCount(l.id, MachineType.washer);
            final dryers = data.machineCount(l.id, MachineType.dryer);
            final times = effectiveCycleOptions(l.cycleOptionsSeconds)
                .map(formatCycle)
                .join(', ');
            return Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: _Section(
                title: l.name,
                trailing: _statusPill(l.registrationStatus),
                children: [
                  _Row('Address', l.address),
                  _Row('Location',
                      '${l.latitude.toStringAsFixed(5)}, ${l.longitude.toStringAsFixed(5)}'),
                  _Row('Washers', '$washers'),
                  _Row('Dryers', '$dryers'),
                  _Row('Cycle times', times),
                  _Row('Default', formatCycle(l.defaultCycleSeconds)),
                  _Row('Submitted', fmt.format(l.createdAt)),
                  if (l.registrationStatus == AccountStatus.pending)
                    _DecisionRow(
                      onReject: () => data.decideLaundromat(l.id, false),
                      onApprove: () => data.decideLaundromat(l.id, true),
                    ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  static Widget _statusPill(AccountStatus s) {
    final color = s == AccountStatus.approved
        ? AppColors.statusAvailable
        : (s == AccountStatus.rejected
            ? AppColors.danger
            : AppColors.statusReserved);
    return StatusPill(
        label: s.name[0].toUpperCase() + s.name.substring(1), color: color);
  }
}

class _Section extends StatelessWidget {
  final String title;
  final Widget? trailing;
  final List<Widget> children;
  const _Section({required this.title, this.trailing, required this.children});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(title,
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 16)),
              ),
              if (trailing != null) trailing!,
            ],
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  final String label;
  final String value;
  const _Row(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 96,
            child: Text(label,
                style: const TextStyle(color: AppColors.textSecondary)),
          ),
          Expanded(child: Text(value.isEmpty ? '-' : value)),
        ],
      ),
    );
  }
}

class _DecisionRow extends StatelessWidget {
  final VoidCallback onReject;
  final VoidCallback onApprove;
  const _DecisionRow({required this.onReject, required this.onApprove});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: onReject,
              style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.danger,
                  side: const BorderSide(color: AppColors.danger)),
              child: const Text('Reject'),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: ElevatedButton(
              onPressed: onApprove,
              child: const Text('Approve'),
            ),
          ),
        ],
      ),
    );
  }
}