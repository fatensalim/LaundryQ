import 'package:file_saver/file_saver.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../services/data_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common_widgets.dart';
import 'admin_registration_detail_screen.dart';

/// Figure 19/20: Admin account review.
/// Figure 25: Laundromat registration review.
/// This is the content of the Admin role's "Alerts" tab — pending manager
/// accounts and pending laundromats both need the Administrator's action.
class AdminAlertsScreen extends StatefulWidget {
  const AdminAlertsScreen({super.key});

  @override
  State<AdminAlertsScreen> createState() => _AdminAlertsScreenState();
}

class _AdminAlertsScreenState extends State<AdminAlertsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tab = TabController(length: 2, vsync: this);

  @override
  Widget build(BuildContext context) {
    final data = context.watch<DataService>();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Alerts'),
        bottom: TabBar(
          controller: _tab,
          labelColor: AppColors.primary,
          unselectedLabelColor: AppColors.textSecondary,
          indicatorColor: AppColors.primary,
          tabs: [
            Tab(text: 'Accounts (${data.pendingManagers.length})'),
            Tab(text: 'Laundromats (${data.pendingLaundromats.length})'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tab,
        children: [
          _PendingAccountsTab(data: data),
          _PendingLaundromatsTab(data: data),
        ],
      ),
    );
  }
}

class _PendingAccountsTab extends StatelessWidget {
  final DataService data;
  const _PendingAccountsTab({required this.data});

  @override
  Widget build(BuildContext context) {
    final pending = data.pendingManagers;
    if (pending.isEmpty) {
      return const EmptyState(
          icon: Icons.inbox_outlined, message: 'No pending accounts');
    }
    return ListView.separated(
      padding: const EdgeInsets.all(20),
      itemCount: pending.length,
      separatorBuilder: (_, __) => const SizedBox(height: 14),
      itemBuilder: (context, i) {
        final m = pending[i];
        final user = data.userFor(m.userId);
        return Card(
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) =>
                  AdminRegistrationDetailScreen(managerId: m.managerId),
            )),
            child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(user.name,
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 16)),
                const SizedBox(height: 4),
                Text(user.email,
                    style: const TextStyle(color: AppColors.textSecondary)),
                const SizedBox(height: 4),
                Text('Contact: ${m.contactNumber}',
                    style: const TextStyle(color: AppColors.textSecondary)),
                const Text('Tap for full details',
                    style: TextStyle(fontSize: 11, color: AppColors.primary)),
                const SizedBox(height: 4),
                Row(
                  children: [
                    const Icon(Icons.attach_file,
                        size: 16, color: AppColors.textSecondary),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(m.supportingDocument,
                          overflow: TextOverflow.ellipsis,
                          style:
                              const TextStyle(color: AppColors.textSecondary)),
                    ),
                    TextButton(
                      onPressed: () => showSupportingDocument(context, data, m.managerId),
                      child: const Text('View'),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () =>
                            data.decideManager(m.managerId, false),
                        style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.danger,
                            side:
                                const BorderSide(color: AppColors.danger)),
                        child: const Text('Reject'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: () =>
                            data.decideManager(m.managerId, true),
                        child: const Text('Approve'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          ),
        );
      },
    );
  }
}

class _PendingLaundromatsTab extends StatelessWidget {
  final DataService data;
  const _PendingLaundromatsTab({required this.data});

  @override
  Widget build(BuildContext context) {
    final pending = data.pendingLaundromats;
    if (pending.isEmpty) {
      return const EmptyState(
          icon: Icons.storefront_outlined, message: 'No pending laundromats');
    }
    return ListView.separated(
      padding: const EdgeInsets.all(20),
      itemCount: pending.length,
      separatorBuilder: (_, __) => const SizedBox(height: 14),
      itemBuilder: (context, i) {
        final l = pending[i];
        final machineCount = data.machinesFor(l.id).length;
        return Card(
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) =>
                  AdminRegistrationDetailScreen(managerId: l.managerId),
            )),
            child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l.name,
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 16)),
                const SizedBox(height: 4),
                Text(l.address,
                    style: const TextStyle(color: AppColors.textSecondary)),
                const SizedBox(height: 4),
                Text('$machineCount machines registered',
                    style: const TextStyle(color: AppColors.textSecondary)),
                const Text('Tap for full details',
                    style: TextStyle(fontSize: 11, color: AppColors.primary)),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => data.decideLaundromat(l.id, false),
                        style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.danger,
                            side:
                                const BorderSide(color: AppColors.danger)),
                        child: const Text('Reject'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: () => data.decideLaundromat(l.id, true),
                        child: const Text('Approve'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          ),
        );
      },
    );
  }
}

/// Pop-up with a manager's uploaded supporting document (PDF) and a Download
/// button. Shared by the alert cards and the registration detail page.
Future<void> showSupportingDocument(
    BuildContext context, DataService data, String managerId) async {
  final doc = await data.fetchSupportingDocument(managerId);
  if (!context.mounted) return;
  showDialog(
    context: context,
    builder: (_) => AlertDialog(
      title: Text(doc?.fileName ?? 'Supporting document'),
      content: doc == null
          ? const Text('No file was uploaded for this account.')
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.picture_as_pdf,
                    size: 56, color: AppColors.danger),
                const SizedBox(height: 8),
                Text('PDF · ${(doc.bytes.length / 1024).round()} KB'),
              ],
            ),
      actions: [
        if (doc != null)
          TextButton(
            onPressed: () => FileSaver.instance.saveFile(
              name: doc.fileName.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), ''),
              bytes: doc.bytes,
              fileExtension: 'pdf',
              mimeType: MimeType.pdf,
            ),
            child: const Text('Download'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}