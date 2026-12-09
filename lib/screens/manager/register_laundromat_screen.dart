import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../services/data_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common_widgets.dart';
import '../../widgets/cycle_times_editor.dart';

/// A Laundry Manager registering an additional laundromat after their
/// account has been approved (Figure 21/22).
class RegisterLaundromatScreen extends StatefulWidget {
  final String managerId;
  const RegisterLaundromatScreen({super.key, required this.managerId});

  @override
  State<RegisterLaundromatScreen> createState() =>
      _RegisterLaundromatScreenState();
}

class _RegisterLaundromatScreenState extends State<RegisterLaundromatScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _address = TextEditingController();
  final _latitude = TextEditingController();
  final _longitude = TextEditingController();
  final _washerCount = TextEditingController();
  final _dryerCount = TextEditingController();
  final _cycles = CycleTimesController();

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    _latitude.dispose();
    _longitude.dispose();
    _washerCount.dispose();
    _dryerCount.dispose();
    _cycles.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    context.read<DataService>().registerAdditionalLaundromat(
          managerId: widget.managerId,
          laundromatName: _name.text.trim(),
          address: _address.text.trim(),
          latitude: double.tryParse(_latitude.text.trim()) ?? 0,
          longitude: double.tryParse(_longitude.text.trim()) ?? 0,
          washerCount: int.tryParse(_washerCount.text) ?? 0,
          dryerCount: int.tryParse(_dryerCount.text) ?? 0,
          defaultCycleTime: (_cycles.defaultSeconds / 60).round().clamp(1, 180),
          cycleOptionsSeconds: _cycles.custom,
          defaultCycleSeconds: _cycles.defaultSeconds,
        );
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
          content: Text('Submitted for Administrator approval.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Register New Laundromat')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const ScreenTitle(
                  title: 'Laundromat details',
                  subtitle: 'Pending until reviewed by the Administrator'),
              const SizedBox(height: 20),
              AppTextField(label: 'Laundromat name', controller: _name),
              const SizedBox(height: 14),
              AppTextField(label: 'Address', controller: _address, maxLines: 2),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: AppTextField(
                      label: 'Latitude',
                      controller: _latitude,
                      validator: (_) => null,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true, signed: true),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: AppTextField(
                      label: 'Longitude',
                      controller: _longitude,
                      validator: (_) => null,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true, signed: true),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: AppTextField(
                      label: 'Washers',
                      controller: _washerCount,
                      keyboardType: TextInputType.number,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: AppTextField(
                      label: 'Dryers',
                      controller: _dryerCount,
                      keyboardType: TextInputType.number,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const Text('Starting cycle times',
                  style: TextStyle(fontWeight: FontWeight.w700)),
              const Text('Used for every machine at first. You can change them per machine later.',
                  style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
              const SizedBox(height: 8),
              CycleTimesEditor(controller: _cycles),
              const SizedBox(height: 26),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                    onPressed: _submit,
                    child: const Text('Submit for Approval')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}