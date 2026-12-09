import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../models/models.dart';
import '../../services/data_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common_widgets.dart';
import 'qr_scan_screen.dart';
import 'flag_machine_screen.dart';

/// Combines Figures 30–38: machine detail / join queue / starting machine /
/// turn notification / active cycle / cancel queue.
///
/// When [managerMode] is true (opened from the Laundry Manager's Home tab),
/// the same live queue and countdown are shown, but the primary action
/// becomes Enable/Disable instead of Join Queue/Use Machine — the manager
/// isn't a queue participant themselves.
class MachineDetailScreen extends StatefulWidget {
  final String machineId;
  final bool managerMode;
  const MachineDetailScreen({
    super.key,
    required this.machineId,
    this.managerMode = false,
  });

  @override
  State<MachineDetailScreen> createState() => _MachineDetailScreenState();
}

class _MachineDetailScreenState extends State<MachineDetailScreen> {
  Timer? _refresh;

  @override
  void initState() {
    super.initState();
    // Local UI refresh so the remaining-time countdown visibly ticks even
    // between DataService notifications.
    _refresh = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _refresh?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final data = context.watch<DataService>();
    final machine = data.machine(widget.machineId);
    final user = data.currentUser!;
    final myEntry = data.myEntryFor(widget.machineId, user.id);
    final queue = data.queueFor(widget.machineId);

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Icon(
              machine.machineType == MachineType.washer
                  ? Icons.water_drop
                  : Icons.local_fire_department,
              size: 20,
            ),
            const SizedBox(width: 8),
            Text(machine.label),
          ],
        ),
        actions: [
          if (widget.managerMode) ...[
            if (machine.flagCount > 0)
              IconButton(
                icon: Badge(
                  label: Text('${machine.flagCount}'),
                  child: const Icon(Icons.flag),
                ),
                tooltip: 'View & reset flags',
                onPressed: () => _showManagerFlags(context, data, machine),
              ),
          ] else ...[
            if (machine.flagCount > 0)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Center(
                  child: Row(
                    children: [
                      const Icon(Icons.flag, color: AppColors.danger, size: 16),
                      const SizedBox(width: 2),
                      Text('${machine.flagCount}'),
                    ],
                  ),
                ),
              ),
            IconButton(
              icon: const Icon(Icons.flag_outlined),
              tooltip: 'Flag as faulty',
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => FlagMachineScreen(machineId: widget.machineId),
              )),
            ),
          ],
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(machine.label,
                    style: const TextStyle(
                        fontSize: 20, fontWeight: FontWeight.bold)),
                const SizedBox(width: 10),
                StatusPill.machine(machine.status,
                    suffix: machine.status == MachineStatus.inUse
                        ? machine.remainingLabel
                        : null),
              ],
            ),
            const SizedBox(height: 20),
            widget.managerMode
                ? _buildManagerBody(context, data, machine, queue)
                : _buildBody(context, data, machine, myEntry, queue, user.id),
            if (queue.isNotEmpty) ...[
              const SizedBox(height: 26),
              const Text('Current Queue',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
              const SizedBox(height: 10),
              ...queue.map((q) => _QueueRow(
                    entry: q,
                    isMe: q.userId == user.id,
                    data: data,
                    machine: machine,
                  )),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    DataService data,
    Machine machine,
    QueueEntry? myEntry,
    List<QueueEntry> queue,
    String userId,
  ) {
    if (machine.status == MachineStatus.disabled) {
      return const _InfoCard(
        icon: Icons.block,
        iconColor: AppColors.statusDisabled,
        title: 'Machine Disabled',
        message:
            'This machine has been taken offline by the Laundry Manager for '
            'maintenance or a reported fault. Please choose another machine.',
      );
    }

    if (myEntry == null) {
      // Free machine, nobody queued: pick a time and press Start Machine
      // (that joins and reserves it in one step).
      if (queue.isEmpty && machine.status == MachineStatus.available) {
        return _FreeStartCard(machine: machine);
      }
      return _JoinQueueCard(machine: machine, queueLength: queue.length);
    }

    // Active cycle (Figure 32).
    if (myEntry.scannedAt != null && machine.status == MachineStatus.inUse) {
      return _ActiveCycleCard(machine: machine, entry: myEntry);
    }

    // Scanned and unlocked, waiting for the user to flip the machine's START
    // switch (hardware mode: the ESP32 detects the current and flips the
    // machine to In Use). Stage 4: 2 minutes.
    if (myEntry.scannedAt != null) {
      return _InfoCard(
        icon: Icons.lock_open_outlined,
        iconColor: AppColors.statusAvailable,
        title: 'Machine unlocked',
        message: 'Flip the START switch on the machine. The cycle begins as soon '
            'as it starts running. No machine connected? Use the demo button.',
        footer: DataService.simulateHardware
            ? null
            : _Countdown(
                deadline: myEntry.scannedAt!.add(DataService.startWindow),
                label: 'Press START within'),
        action: Column(
          children: [
            // Demo helper, like "simulate successful scan": stands in for the
            // real START switch + current sensor when no machine is attached.
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => data.demoStartMachine(myEntry.id),
                icon: const Icon(Icons.play_circle_outline),
                label: const Text('Simulate START (demo)'),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: () => data.cancelQueue(myEntry.id),
                style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.danger,
                    side: const BorderSide(color: AppColors.danger)),
                child: const Text('Cancel'),
              ),
            ),
          ],
        ),
      );
    }

    // Pressed Start Machine, now needs to scan the QR code. Stage 3: 3 min.
    if (myEntry.startPressedAt != null) {
      return _ScanQrCard(machine: machine, entry: myEntry);
    }

    // Promoted from the queue (machine Reserved for them).
    if (myEntry.notifiedAt != null && !myEntry.instantAccess) {
      // Stage 1: "Are you coming?" — 2 min 30 s to answer.
      if (myEntry.turnResponse != TurnResponse.yes) {
        return _AreYouComingCard(machine: machine, entry: myEntry);
      }
      // Stage 2: said Yes, now Start Machine — 5 min from the notification.
      return _StartingMachineCard(machine: machine, entry: myEntry);
    }

    // Still waiting further back in the queue.
    final waitSec = data.estimatedWaitSeconds(myEntry);
    final wait = (waitSec / 60).ceil();
    final eta = DateTime.now().add(Duration(seconds: waitSec));
    return _InfoCard(
      icon: Icons.hourglass_top_outlined,
      iconColor: AppColors.statusReserved,
      title: 'Position #${myEntry.position} in queue',
      message: 'Estimated wait: ~$wait min · ready around '
          '${TimeOfDay.fromDateTime(eta).format(context)}',
      // Smaller second line: when your own laundry would be finished.
      footer: Text(
        'Done around ${TimeOfDay.fromDateTime(eta.add(Duration(seconds: myEntry.selectedCycleSeconds))).format(context)}',
        style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
      ),
      action: OutlinedButton(
        onPressed: () => data.cancelQueue(myEntry.id),
        style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.danger,
            side: const BorderSide(color: AppColors.danger)),
        child: const Text('Cancel Queue'),
      ),
    );
  }

  /// Manager's version of the action card: Enable/Disable instead of
  /// Join Queue/Use Machine. The live queue list below (built in `build`)
  /// is shown exactly the same as it is to a user — the manager just isn't
  /// a participant in it.
  Widget _buildManagerBody(
    BuildContext context,
    DataService data,
    Machine machine,
    List<QueueEntry> queue,
  ) {
    if (machine.status == MachineStatus.disabled) {
      return _InfoCard(
        icon: Icons.block,
        iconColor: AppColors.statusDisabled,
        title: 'Machine Disabled',
        message: 'Users cannot join a queue for this machine right now.',
        action: ElevatedButton.icon(
          icon: const Icon(Icons.power_settings_new),
          label: const Text('Enable Machine'),
          onPressed: () => data.setMachineDisabled(machine.id, false),
        ),
      );
    }

    final statusText = switch (machine.status) {
      MachineStatus.available => 'This machine is currently free.',
      MachineStatus.reserved =>
        'Reserved for the next user — they have 5 minutes to scan in.',
      MachineStatus.inUse =>
        'In use · ${machine.remainingLabel} remaining.',
      MachineStatus.disabled => '',
    };

    return _InfoCard(
      icon: Icons.settings_outlined,
      iconColor: AppColors.primary,
      title: queue.isEmpty
          ? 'No one in queue'
          : '${queue.length} ${queue.length == 1 ? 'person' : 'people'} in queue',
      message: statusText,
      action: OutlinedButton.icon(
        icon: const Icon(Icons.block),
        label: const Text('Disable Machine'),
        style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.danger,
            side: const BorderSide(color: AppColors.danger)),
        onPressed: () => _confirmManagerDisable(context, data, machine, queue),
      ),
    );
  }
}

void _confirmManagerDisable(
    BuildContext context, DataService data, Machine m, List<QueueEntry> queue) {
  showDialog(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text('Disable ${m.label}?'),
      content: Text(queue.isNotEmpty
          ? 'This machine currently has ${queue.length} user(s) in queue. '
              'Disabling will dissolve the queue and notify them.'
          : 'Users will not be able to join a queue for this machine.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
          onPressed: () {
            data.setMachineDisabled(m.id, true);
            Navigator.of(dialogContext).pop();
          },
          child: const Text('Disable'),
        ),
      ],
    ),
  );
}

void _showManagerFlags(BuildContext context, DataService data, Machine m) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) {
      return DraggableScrollableSheet(
        initialChildSize: 0.6,
        maxChildSize: 0.9,
        expand: false,
        builder: (_, scrollController) {
          return Consumer<DataService>(
            builder: (_, liveData, __) {
              final flags = liveData.flagsFor(m.id);
              return Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text('${m.label} — reported issues',
                              style: const TextStyle(
                                  fontWeight: FontWeight.w700, fontSize: 16)),
                        ),
                        if (flags.isNotEmpty)
                          TextButton.icon(
                            icon: const Icon(Icons.refresh, size: 18),
                            label: const Text('Reset Flags'),
                            onPressed: () {
                              liveData.resetFlags(m.id);
                              Navigator.of(sheetContext).pop();
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: flags.isEmpty
                          ? const Center(child: Text('No issues reported'))
                          : ListView.separated(
                              controller: scrollController,
                              itemCount: flags.length,
                              separatorBuilder: (_, __) => const SizedBox(height: 10),
                              itemBuilder: (_, i) {
                                final f = flags[i];
                                return Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: AppColors.background,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          const Icon(Icons.flag,
                                              size: 14, color: AppColors.danger),
                                          const SizedBox(width: 6),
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
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            const Icon(Icons.comment_outlined,
                                                size: 13,
                                                color: AppColors.textSecondary),
                                            const SizedBox(width: 6),
                                            Expanded(child: Text(f.comment)),
                                          ],
                                        ),
                                      ],
                                    ],
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      );
    },
  );
}

class _InfoCard extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String message;
  final Widget? footer;
  final Widget? action;
  const _InfoCard({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.message,
    this.footer,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: iconColor, size: 30),
            const SizedBox(height: 10),
            Text(title,
                style:
                    const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            const SizedBox(height: 4),
            Text(message, style: const TextStyle(color: AppColors.textSecondary)),
            if (footer != null) ...[
              const SizedBox(height: 12),
              footer!,
            ],
            if (action != null) ...[
              const SizedBox(height: 16),
              SizedBox(width: double.infinity, child: action),
            ],
          ],
        ),
      ),
    );
  }
}

/// Figure 31: Starting machine page — adjust cycle time, then Start Machine.
/// Reusable "Cancel" button used on every pre-start card.
Widget _cancelButton(DataService data, QueueEntry entry) => SizedBox(
      width: double.infinity,
      child: OutlinedButton(
        onPressed: () => data.cancelQueue(entry.id),
        style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.danger,
            side: const BorderSide(color: AppColors.danger)),
        child: const Text('Cancel'),
      ),
    );

/// − [time] + control that steps through the laundromat's allowed times.
class _CycleStepper extends StatelessWidget {
  final List<int> options; // sorted ascending
  final int selected;
  final ValueChanged<int> onChanged;
  const _CycleStepper({
    required this.options,
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    // Neighbours of the current value (it may not be exactly in the list if
    // the manager changed the options after it was chosen).
    final exact = options.indexOf(selected);
    int? lower, higher;
    if (exact != -1) {
      if (exact > 0) lower = options[exact - 1];
      if (exact < options.length - 1) higher = options[exact + 1];
    } else {
      final below = options.where((o) => o < selected).toList();
      final above = options.where((o) => o > selected).toList();
      if (below.isNotEmpty) lower = below.last;
      if (above.isNotEmpty) higher = above.first;
    }
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton.filledTonal(
          onPressed: lower == null ? null : () => onChanged(lower!),
          icon: const Icon(Icons.remove),
        ),
        SizedBox(
          width: 120,
          child: Text(
            formatCycle(selected),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
          ),
        ),
        IconButton.filledTonal(
          onPressed: higher == null ? null : () => onChanged(higher!),
          icon: const Icon(Icons.add),
        ),
      ],
    );
  }
}

/// Live "Reply within 2:30"-style countdown to a deadline.
class _Countdown extends StatefulWidget {
  final DateTime deadline;
  final String label;
  const _Countdown({required this.deadline, required this.label});

  @override
  State<_Countdown> createState() => _CountdownState();
}

class _CountdownState extends State<_Countdown> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    var left = widget.deadline.difference(DateTime.now());
    if (left.isNegative) left = Duration.zero;
    final mm = left.inMinutes;
    final ss = (left.inSeconds % 60).toString().padLeft(2, '0');
    final urgent = left.inSeconds <= 30;
    final color = urgent ? AppColors.danger : AppColors.statusReserved;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.timer_outlined, size: 18, color: color),
        const SizedBox(width: 6),
        Text('${widget.label} $mm:$ss',
            style: TextStyle(fontWeight: FontWeight.w700, color: color)),
      ],
    );
  }
}

/// Busy machine: choose your cycle time BEFORE joining, so the wait shown to
/// the people behind you is accurate. (You can still change it on your turn.)
class _JoinQueueCard extends StatefulWidget {
  final Machine machine;
  final int queueLength;
  const _JoinQueueCard({required this.machine, required this.queueLength});

  @override
  State<_JoinQueueCard> createState() => _JoinQueueCardState();
}

class _JoinQueueCardState extends State<_JoinQueueCard> {
  int? _seconds;

  @override
  Widget build(BuildContext context) {
    final data = context.read<DataService>();
    final options = data.cycleOptionsFor(widget.machine.id);
    final seconds = _seconds ?? data.defaultCycleSecondsFor(widget.machine.id);
    final n = widget.queueLength;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
                n == 0
                    ? 'Machine unavailable'
                    : '$n ${n == 1 ? 'person' : 'people'} in queue',
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            const SizedBox(height: 4),
            const Text('Choose your cycle time, then join the queue.',
                style: TextStyle(color: AppColors.textSecondary)),
            const SizedBox(height: 16),
            _CycleStepper(
              options: options,
              selected: seconds,
              onChanged: (s) => setState(() => _seconds = s),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () {
                  if (!data.joinQueue(widget.machine.id, cycleSeconds: seconds) &&
                      data.queueError != null) {
                    ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(data.queueError!)));
                  }
                },
                child: const Text('Join Queue'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Free machine, no queue: choose a time, press Start Machine. That joins the
/// queue (Reserved for you) and opens the QR scanner; you then have 3 minutes.
class _FreeStartCard extends StatefulWidget {
  final Machine machine;
  const _FreeStartCard({required this.machine});

  @override
  State<_FreeStartCard> createState() => _FreeStartCardState();
}

class _FreeStartCardState extends State<_FreeStartCard> {
  int? _seconds;

  @override
  Widget build(BuildContext context) {
    final data = context.read<DataService>();
    final options = data.cycleOptionsFor(widget.machine.id);
    final seconds = _seconds ?? data.defaultCycleSecondsFor(widget.machine.id);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('This machine is free',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            const SizedBox(height: 4),
            const Text(
                'Choose your cycle time, then press Start Machine. You will '
                'have 3 minutes to scan the QR code.',
                style: TextStyle(color: AppColors.textSecondary)),
            const SizedBox(height: 16),
            _CycleStepper(
              options: options,
              selected: seconds,
              onChanged: (s) => setState(() => _seconds = s),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () async {
                  if (!data.joinQueue(widget.machine.id, cycleSeconds: seconds)) {
                    if (data.queueError != null && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(data.queueError!)));
                    }
                    return;
                  }
                  final entry =
                      data.myEntryFor(widget.machine.id, data.currentUser!.id);
                  if (entry != null && entry.instantAccess && context.mounted) {
                    await Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) =>
                          QrScanScreen(machine: widget.machine, entry: entry),
                    ));
                  }
                },
                child: const Text('Start Machine'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Stage 1: it became this person's turn — "Are you coming?" (2 min 30 s).
class _AreYouComingCard extends StatelessWidget {
  final Machine machine;
  final QueueEntry entry;
  const _AreYouComingCard({required this.machine, required this.entry});

  @override
  Widget build(BuildContext context) {
    final data = context.read<DataService>();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.notifications_active_outlined,
                color: AppColors.statusReserved, size: 30),
            const SizedBox(height: 10),
            const Text("It's your turn! Are you coming?",
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            const SizedBox(height: 4),
            Text('${machine.label} is reserved for you. Reply to keep your spot.',
                style: const TextStyle(color: AppColors.textSecondary)),
            const SizedBox(height: 12),
            _Countdown(
                deadline: entry.notifiedAt!.add(DataService.answerWindow),
                label: 'Reply within'),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () => data.respondYes(entry.id, entry.selectedCycleSeconds),
                child: const Text("Yes, I'm coming"),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: () => data.respondSkip(entry.id),
                child: const Text('Skip'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Stage 2: said Yes — set the cycle time and press Start Machine. The 5
/// minutes counts from the notification, so answering Yes doesn't restart it.
class _StartingMachineCard extends StatelessWidget {
  final Machine machine;
  final QueueEntry entry;
  const _StartingMachineCard({required this.machine, required this.entry});

  @override
  Widget build(BuildContext context) {
    final data = context.read<DataService>();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text("It's your turn!",
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            const SizedBox(height: 4),
            const Text(
                'Choose your cycle time, then press Start Machine. You will '
                'have 3 minutes to scan the QR code.',
                style: TextStyle(color: AppColors.textSecondary)),
            const SizedBox(height: 12),
            _Countdown(
                deadline: entry.notifiedAt!.add(DataService.turnResponseTimeout),
                label: 'Press Start Machine within'),
            const SizedBox(height: 16),
            _CycleStepper(
              options: data.cycleOptionsFor(machine.id),
              selected: entry.selectedCycleSeconds,
              onChanged: (s) => data.setCycleTime(entry.id, s),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () async {
                  data.pressStartMachine(entry.id, entry.selectedCycleSeconds);
                  if (!context.mounted) return;
                  await Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => QrScanScreen(machine: machine, entry: entry),
                  ));
                },
                child: const Text('Start Machine'),
              ),
            ),
            const SizedBox(height: 10),
            _cancelButton(data, entry),
            Center(
              child: TextButton(
                onPressed: () => data.respondSkip(entry.id),
                child: const Text('Skip my turn'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Stage 3: Start Machine pressed — scan the machine's QR code (3 minutes).
class _ScanQrCard extends StatelessWidget {
  final Machine machine;
  final QueueEntry entry;
  const _ScanQrCard({required this.machine, required this.entry});

  @override
  Widget build(BuildContext context) {
    final data = context.read<DataService>();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.qr_code_scanner,
                color: AppColors.primary, size: 30),
            const SizedBox(height: 10),
            const Text('Scan the QR code',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            const SizedBox(height: 4),
            Text('Scan the code on ${machine.label} to unlock it.',
                style: const TextStyle(color: AppColors.textSecondary)),
            const SizedBox(height: 12),
            _Countdown(
                deadline: entry.startPressedAt!.add(DataService.scanWindow),
                label: 'Scan within'),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => QrScanScreen(machine: machine, entry: entry),
                )),
                child: const Text('Scan QR Code'),
              ),
            ),
            const SizedBox(height: 10),
            _cancelButton(data, entry),
          ],
        ),
      ),
    );
  }
}

/// Figure 32: Estimated time remaining for laundry.
class _ActiveCycleCard extends StatelessWidget {
  final Machine machine;
  final QueueEntry entry;
  const _ActiveCycleCard({required this.machine, required this.entry});

  @override
  Widget build(BuildContext context) {
    final total = entry.selectedCycleSeconds.clamp(1, 1000000);
    final remainingSec = machine.remainingSeconds;
    final progress = 1 - (remainingSec / total).clamp(0, 1);
    // Show seconds once under a minute, otherwise minutes.
    final underMinute = remainingSec < 60;
    final remaining = underMinute ? remainingSec : machine.remainingMinutes;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Cycle in progress',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            const SizedBox(height: 16),
            Center(
              child: Stack(
                alignment: Alignment.center,
                children: [
                  SizedBox(
                    width: 130,
                    height: 130,
                    child: CircularProgressIndicator(
                      value: progress.toDouble(),
                      strokeWidth: 9,
                      backgroundColor: AppColors.background,
                      color: AppColors.primary,
                    ),
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('$remaining',
                          style: const TextStyle(
                              fontSize: 28, fontWeight: FontWeight.bold)),
                      Text(underMinute ? 's left' : 'min left',
                          style: const TextStyle(color: AppColors.textSecondary)),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Center(
              child: Text(
                'Machine unlocked · started at '
                '${TimeOfDay.fromDateTime(machine.cycleStartedAt ?? DateTime.now()).format(context)}',
                style: const TextStyle(
                    color: AppColors.textSecondary, fontSize: 12),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One row in the "Current Queue" list.
/// - Active entry: status "Active", live remaining-time shown to EVERYONE
///   (it's literally the shared machine countdown, not personal data).
/// - Waiting entries: only the row's own owner sees the live estimated
///   wait and a wall-clock ETA ("ready around 3:45 PM") — everyone else
///   just sees position, name, and "Waiting", matching the report design.
///   (Now everyone sees every waiting row's turn time and done time.)
class _QueueRow extends StatelessWidget {
  final QueueEntry entry;
  final bool isMe;
  final DataService data;
  final Machine machine;
  const _QueueRow({
    required this.entry,
    required this.isMe,
    required this.data,
    required this.machine,
  });

  @override
  Widget build(BuildContext context) {
    final isActive = entry.scannedAt != null && machine.status == MachineStatus.inUse;

    String statusLabel;
    Color statusColor;
    String? trailingText;
    String? trailingSub;
    String clock(DateTime t) => TimeOfDay.fromDateTime(t).format(context);

    if (isActive) {
      statusLabel = 'Active';
      statusColor = AppColors.statusInUse;
      // Visible to everyone — it's the shared machine's own countdown.
      trailingText = '${machine.remainingLabel} left';
      trailingSub = 'Done ${clock(DateTime.now().add(Duration(seconds: machine.remainingSeconds)))}';
    } else {
      statusLabel = 'Waiting';
      statusColor = AppColors.statusReserved;
      // Shown to everyone: when this person's turn starts and when they're done.
      final turn = DateTime.now()
          .add(Duration(seconds: data.estimatedWaitSeconds(entry)));
      final done = turn.add(Duration(seconds: entry.selectedCycleSeconds));
      trailingText = 'Turn ${clock(turn)}';
      trailingSub = 'Done ${clock(done)}';
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: isMe ? AppColors.primary.withValues(alpha: 0.08) : Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 14,
            backgroundColor: AppColors.background,
            child: Text('${entry.position}',
                style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: AppColors.primary)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isMe ? '${entry.userName} (You)' : entry.userName,
                  style: TextStyle(
                      fontWeight: isMe ? FontWeight.w700 : FontWeight.w500),
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    StatusPill(label: statusLabel, color: statusColor),
                    const SizedBox(width: 8),
                    Text('plans ${formatCycle(entry.selectedCycleSeconds)}',
                        style: const TextStyle(
                            fontSize: 11, color: AppColors.textSecondary)),
                  ],
                ),
              ],
            ),
          ),
          if (trailingText != null)
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    trailingText,
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: isActive ? FontWeight.w700 : FontWeight.w600,
                      color: isActive
                          ? AppColors.statusInUse
                          : AppColors.textPrimary,
                    ),
                  ),
                  if (trailingSub != null)
                    Text(trailingSub,
                        style: const TextStyle(
                            fontSize: 11, color: AppColors.textSecondary)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}