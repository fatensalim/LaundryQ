import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/models.dart';
import '../../services/data_service.dart';
import '../../theme/app_theme.dart';

/// Figure 43: Alarm preferences settings.
/// RLQ-021/RLQ-022: independent Turn Alarm / Cycle Ending Alarm, minutes
/// in advance, preferred sound, and optional Queue Progress Notification.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late UserSettings _local;

  @override
  void initState() {
    super.initState();
    final data = context.read<DataService>();
    final s = data.settingsFor(data.currentUser!.id);
    _local = UserSettings(
      userId: s.userId,
      alarmEnabled: s.alarmEnabled,
      cycleEndAlarmEnabled: s.cycleEndAlarmEnabled,
      soundType: s.soundType,
      beforeTurnAlarm: s.beforeTurnAlarm,
      cycleEndAlarm: s.cycleEndAlarm,
      queueProgressNotif: s.queueProgressNotif,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Alarm Preferences')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          _SectionCard(
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Turn Alarm'),
                subtitle: const Text('Alert before it\'s your turn'),
                value: _local.alarmEnabled,
                onChanged: (v) => setState(() => _local.alarmEnabled = v),
              ),
              if (_local.alarmEnabled) _MinutesRow(
                label: 'Minutes before turn',
                value: _local.beforeTurnAlarm,
                onChanged: (v) => setState(() => _local.beforeTurnAlarm = v),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _SectionCard(
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Cycle Ending Alarm'),
                subtitle: const Text('Alert before your cycle finishes'),
                value: _local.cycleEndAlarmEnabled,
                onChanged: (v) => setState(() => _local.cycleEndAlarmEnabled = v),
              ),
              if (_local.cycleEndAlarmEnabled) _MinutesRow(
                label: 'Minutes before cycle ends',
                value: _local.cycleEndAlarm,
                onChanged: (v) => setState(() => _local.cycleEndAlarm = v),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _SectionCard(
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Queue Progress Notification'),
                subtitle: const Text(
                    'Notify me when the person ahead of me finishes. '
                    'Separate from the alarms above.'),
                value: _local.queueProgressNotif,
                onChanged: (v) => setState(() => _local.queueProgressNotif = v),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _SectionCard(
            children: [
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text('Alarm Sound',
                    style: TextStyle(fontWeight: FontWeight.w600)),
              ),
              Wrap(
                spacing: 10,
                children: AlarmSound.values.map((s) {
                  final selected = _local.soundType == s;
                  return ChoiceChip(
                    label: Text(s.name),
                    selected: selected,
                    selectedColor: AppColors.primary,
                    labelStyle: TextStyle(
                        color: selected ? Colors.white : AppColors.textPrimary),
                    onSelected: (_) => setState(() => _local.soundType = s),
                  );
                }).toList(),
              ),
            ],
          ),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () {
                context.read<DataService>().updateSettings(_local);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Settings saved')),
                );
              },
              child: const Text('Save Settings'),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  final List<Widget> children;
  const _SectionCard({required this.children});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
    );
  }
}

class _MinutesRow extends StatelessWidget {
  final String label;
  final int value;
  final ValueChanged<int> onChanged;
  const _MinutesRow({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          IconButton(
            onPressed: () => onChanged((value - 1).clamp(1, 30)),
            icon: const Icon(Icons.remove_circle_outline),
          ),
          Text('$value min'),
          IconButton(
            onPressed: () => onChanged((value + 1).clamp(1, 30)),
            icon: const Icon(Icons.add_circle_outline),
          ),
        ],
      ),
    );
  }
}