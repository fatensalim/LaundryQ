import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/models.dart';
import '../../services/data_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common_widgets.dart';
import 'machine_list_screen.dart';

/// Figure 23: Find laundromat page.
///
/// When [onSelected] is given, tapping a result calls it instead of pushing
/// a new route — used by each role's Home tab so the chosen laundromat
/// "sticks" until the person explicitly taps Switch Laundromat, rather than
/// having to search again every time they open Home.
class FindLaundromatScreen extends StatefulWidget {
  final ValueChanged<String>? onSelected;
  final bool showAppBar;

  /// When set (a manager switching laundromat), only that manager's own
  /// approved laundromats are listed instead of every approved one.
  final String? managerId;
  const FindLaundromatScreen({
    super.key,
    this.onSelected,
    this.showAppBar = true,
    this.managerId,
  });

  @override
  State<FindLaundromatScreen> createState() => _FindLaundromatScreenState();
}

class _FindLaundromatScreenState extends State<FindLaundromatScreen> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final data = context.watch<DataService>();
    final q = _search.text.trim().toLowerCase();
    final results = widget.managerId == null
        ? data.searchLaundromats(_search.text)
        : data
            .approvedLaundromatsForManager(widget.managerId!)
            .where((l) =>
                q.isEmpty ||
                l.name.toLowerCase().contains(q) ||
                l.address.toLowerCase().contains(q))
            .toList();

    final body = Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              hintText: 'Search by name or location',
              prefixIcon: Icon(Icons.search),
            ),
          ),
          const SizedBox(height: 18),
          Expanded(
            child: results.isEmpty
                ? const EmptyState(
                    icon: Icons.location_off_outlined,
                    message: 'No laundromat found')
                : ListView.separated(
                    itemCount: results.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 12),
                    itemBuilder: (context, i) {
                      final l = results[i];
                      return _LaundromatTile(
                          laundromat: l, onSelected: widget.onSelected);
                    },
                  ),
          ),
        ],
      ),
    );

    if (!widget.showAppBar) return body;
    return Scaffold(
      appBar: AppBar(
          title: Text(widget.managerId == null
              ? 'Find a Laundromat'
              : 'Your Laundromats')),
      body: body,
    );
  }
}

class _LaundromatTile extends StatelessWidget {
  final Laundromat laundromat;
  final ValueChanged<String>? onSelected;
  const _LaundromatTile({required this.laundromat, this.onSelected});

  @override
  Widget build(BuildContext context) {
    final data = context.read<DataService>();
    final machines = data.machinesFor(laundromat.id);
    final available =
        machines.where((m) => m.status == MachineStatus.available).length;

    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () {
        if (onSelected != null) {
          onSelected!(laundromat.id);
        } else {
          Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => MachineListScreen(laundromatId: laundromat.id),
          ));
        }
      },
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(Icons.local_laundry_service,
                  color: AppColors.primary),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(laundromat.name,
                      style: const TextStyle(
                          fontWeight: FontWeight.w700, fontSize: 16)),
                  const SizedBox(height: 3),
                  Text(laundromat.address,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          const TextStyle(color: AppColors.textSecondary)),
                  const SizedBox(height: 4),
                  Text('$available of ${machines.length} machines free',
                      style: const TextStyle(
                          color: AppColors.statusAvailable,
                          fontWeight: FontWeight.w600,
                          fontSize: 12)),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, color: AppColors.textSecondary),
          ],
        ),
      ),
    );
  }
}