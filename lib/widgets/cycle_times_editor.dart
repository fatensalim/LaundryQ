import 'package:flutter/material.dart';
import '../models/models.dart';
import '../theme/app_theme.dart';

/// Holds the cycle times a manager is editing: their own list (the built-in
/// 30 s / 1 min / 5 min are always on top of it) and which one is the default.
class CycleTimesController extends ChangeNotifier {
  List<int> custom;
  int defaultSeconds;

  CycleTimesController({List<int>? custom, int? defaultSeconds})
      : custom = List<int>.from(custom ?? kDefaultCycleOptionsSeconds),
        defaultSeconds = defaultSeconds ?? kDefaultCycleSeconds;

  /// Everything users will be able to pick, sorted.
  List<int> get all => effectiveCycleOptions(custom);

  /// Replace the values without notifying (safe to call while building).
  void setSilently(List<int> c, int d) {
    custom = List<int>.from(c);
    defaultSeconds = d;
    _fixDefault();
  }

  void reset() {
    setSilently(kDefaultCycleOptionsSeconds, kDefaultCycleSeconds);
    notifyListeners();
  }

  void setDefault(int seconds) {
    defaultSeconds = seconds;
    notifyListeners();
  }

  void remove(int seconds) {
    custom.remove(seconds);
    _fixDefault();
    notifyListeners();
  }

  /// Returns an error message, or null when the time was added.
  String? add(int seconds) {
    if (seconds <= 0) return 'Enter a number above 0.';
    if (seconds > 180 * 60) return 'The maximum is 180 minutes.';
    if (all.contains(seconds)) return '${formatCycle(seconds)} is already listed.';
    custom
      ..add(seconds)
      ..sort();
    notifyListeners();
    return null;
  }

  void _fixDefault() {
    if (!all.contains(defaultSeconds)) defaultSeconds = all.first;
  }
}

/// Chips for every cycle time (tap = make it the default, x = remove your own),
/// plus a small row to add another time. Used on the registration forms and on
/// the Laundromat Settings page.
class CycleTimesEditor extends StatefulWidget {
  final CycleTimesController controller;
  const CycleTimesEditor({super.key, required this.controller});

  @override
  State<CycleTimesEditor> createState() => _CycleTimesEditorState();
}

class _CycleTimesEditorState extends State<CycleTimesEditor> {
  final _valueCtrl = TextEditingController();
  bool _minutes = true;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onChanged);
  }

  @override
  void didUpdateWidget(CycleTimesEditor old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_onChanged);
      widget.controller.addListener(_onChanged);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onChanged);
    _valueCtrl.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  void _add() {
    final v = int.tryParse(_valueCtrl.text.trim());
    final err = (v == null)
        ? 'Enter a whole number.'
        : widget.controller.add(_minutes ? v * 60 : v);
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
    } else {
      _valueCtrl.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: c.all
              .map((s) => InputChip(
                    label: Text(formatCycle(s)),
                    selected: s == c.defaultSeconds,
                    showCheckmark: false,
                    onSelected: (_) => c.setDefault(s),
                    onDeleted:
                        kBuiltInCycleSeconds.contains(s) ? null : () => c.remove(s),
                  ))
              .toList(),
        ),
        const SizedBox(height: 6),
        Text('Default: ${formatCycle(c.defaultSeconds)}  ·  tap a time to change it',
            style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _valueCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Add a time',
                  isDense: true,
                  filled: true,
                  fillColor: Colors.white,
                ),
              ),
            ),
            const SizedBox(width: 8),
            DropdownButton<bool>(
              value: _minutes,
              underline: const SizedBox.shrink(),
              items: const [
                DropdownMenuItem(value: true, child: Text('min')),
                DropdownMenuItem(value: false, child: Text('sec')),
              ],
              onChanged: (v) => setState(() => _minutes = v ?? true),
            ),
            IconButton.filled(onPressed: _add, icon: const Icon(Icons.add)),
          ],
        ),
      ],
    );
  }
}