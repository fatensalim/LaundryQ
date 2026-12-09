import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../services/data_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common_widgets.dart';
import '../../widgets/cycle_times_editor.dart';

/// Figure 18: Manager registration page, followed by laundromat details.
/// RLQ-002 / RLQ-003: a Laundry Manager account is created together with
/// their first laundromat, both set to "Pending Approval".
class ManagerRegisterScreen extends StatefulWidget {
  const ManagerRegisterScreen({super.key});

  @override
  State<ManagerRegisterScreen> createState() => _ManagerRegisterScreenState();
}

class _ManagerRegisterScreenState extends State<ManagerRegisterScreen> {
  final _pageController = PageController();
  int _step = 0;

  final _stepOneKey = GlobalKey<FormState>();
  final _stepTwoKey = GlobalKey<FormState>();

  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _contact = TextEditingController();
  String _document = '';
  Uint8List? _documentBytes;
  String _documentMime = 'application/pdf';

  final _laundromatName = TextEditingController();
  final _address = TextEditingController();
  final _latitude = TextEditingController();
  final _longitude = TextEditingController();
  final _washerCount = TextEditingController();
  final _dryerCount = TextEditingController();
  final _cycles = CycleTimesController();

  @override
  void dispose() {
    _pageController.dispose();
    _name.dispose();
    _email.dispose();
    _password.dispose();
    _contact.dispose();
    _laundromatName.dispose();
    _address.dispose();
    _latitude.dispose();
    _longitude.dispose();
    _washerCount.dispose();
    _dryerCount.dispose();
    _cycles.dispose();
    super.dispose();
  }

  Future<void> _pickDocument() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return;
    final file = result.files.first;
    final bytes = file.bytes;
    if (!mounted) return;
    if (bytes == null) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not read that file. Try again.')));
      return;
    }
    // Stored inside a Firestore document (about 1 MB limit), so keep it small.
    if (bytes.length > 650 * 1024) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('File is too large (max 650 KB). Use a smaller file.')));
      return;
    }
    setState(() {
      _document = file.name;
      _documentBytes = bytes;
      _documentMime = 'application/pdf';
    });
  }

  void _next() {
    if (!_stepOneKey.currentState!.validate()) return;
    if (_documentBytes == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Please upload your supporting document.')));
      return;
    }
    setState(() => _step = 1);
    _pageController.animateToPage(1,
        duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  void _submit() async {
    if (!_stepTwoKey.currentState!.validate()) return;
    final data = context.read<DataService>();
    final ok = await data.registerManagerWithLaundromat(
      name: _name.text.trim(),
      email: _email.text.trim(),
      password: _password.text,
      contactNumber: _contact.text.trim(),
      supportingDocument: _document,
      documentBytes: _documentBytes,
      documentMime: _documentMime,
      laundromatName: _laundromatName.text.trim(),
      address: _address.text.trim(),
      latitude: double.tryParse(_latitude.text.trim()) ?? 0,
      longitude: double.tryParse(_longitude.text.trim()) ?? 0,
      washerCount: int.tryParse(_washerCount.text) ?? 0,
      dryerCount: int.tryParse(_dryerCount.text) ?? 0,
      defaultCycleTime: (_cycles.defaultSeconds / 60).round().clamp(1, 180),
      cycleOptionsSeconds: _cycles.custom,
      defaultCycleSeconds: _cycles.defaultSeconds,
    );
    if (!mounted) return;
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(data.loginError ?? 'Registration failed')),
      );
      return;
    }
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Request submitted'),
        content: const Text(
            'Your Laundry Manager account and laundromat have been submitted '
            'for Administrator approval. You will be notified by email once '
            'reviewed.'),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(context).pop();
              Navigator.of(context).popUntil((r) => r.isFirst);
            },
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_step == 0 ? 'Manager Registration' : 'Register Laundromat'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            child: Row(
              children: [
                const _StepDot(active: true),
                const Expanded(child: Divider(thickness: 2)),
                _StepDot(active: _step == 1),
              ],
            ),
          ),
          Expanded(
            child: PageView(
              controller: _pageController,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                _buildManagerStep(),
                _buildLaundromatStep(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildManagerStep() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Form(
        key: _stepOneKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const ScreenTitle(
                title: 'Your details',
                subtitle: 'Step 1 of 2 · Manager account information'),
            const SizedBox(height: 20),
            AppTextField(label: 'Full name', controller: _name),
            const SizedBox(height: 14),
            AppTextField(
                label: 'Email address',
                controller: _email,
                keyboardType: TextInputType.emailAddress),
            const SizedBox(height: 14),
            AppTextField(
                label: 'Password', controller: _password, obscure: true),
            const SizedBox(height: 14),
            AppTextField(
                label: 'Contact number',
                controller: _contact,
                keyboardType: TextInputType.phone),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: _pickDocument,
              icon: const Icon(Icons.upload_file),
              label: Text(_document.isEmpty
                  ? 'Upload supporting document'
                  : 'Attached: $_document'),
            ),
            const SizedBox(height: 4),
            const Text('PDF only, up to 650 KB',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
            const SizedBox(height: 28),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(onPressed: _next, child: const Text('Next')),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLaundromatStep() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Form(
        key: _stepTwoKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const ScreenTitle(
                title: 'Your laundromat',
                subtitle: 'Step 2 of 2 · First laundromat details'),
            const SizedBox(height: 20),
            AppTextField(label: 'Laundromat name', controller: _laundromatName),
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
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true, signed: true),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: AppTextField(
                    label: 'Longitude',
                    controller: _longitude,
                    validator: (_) => null,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true, signed: true),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
              'Tip: open Google Maps, long-press your laundromat\'s location, '
              'and copy the two numbers shown (e.g. 3.0219, 101.7930).',
              style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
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
            const SizedBox(height: 28),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () {
                      setState(() => _step = 0);
                      _pageController.previousPage(
                          duration: const Duration(milliseconds: 250),
                          curve: Curves.easeOut);
                    },
                    child: const Text('Back'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: _submit,
                    child: const Text('Submit for Approval'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StepDot extends StatelessWidget {
  final bool active;
  const _StepDot({required this.active});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        color: active ? AppColors.primary : Colors.white,
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: Icon(
        active ? Icons.check : Icons.circle,
        size: 14,
        color: active ? Colors.white : AppColors.textSecondary,
      ),
    );
  }
}