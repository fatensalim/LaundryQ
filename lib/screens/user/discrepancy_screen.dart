import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../services/data_service.dart';
import '../../widgets/common_widgets.dart';

/// Figure 26: Report discrepancy page.
/// RLQ-020: user submits a report describing a mismatch between the app
/// and the actual laundry room conditions.
class DiscrepancyScreen extends StatefulWidget {
  final String laundromatId;
  const DiscrepancyScreen({super.key, required this.laundromatId});

  @override
  State<DiscrepancyScreen> createState() => _DiscrepancyScreenState();
}

class _DiscrepancyScreenState extends State<DiscrepancyScreen> {
  final _formKey = GlobalKey<FormState>();
  final _description = TextEditingController();

  @override
  void dispose() {
    _description.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final data = context.watch<DataService>();
    final laundromat = data.laundromatFor(widget.laundromatId);

    return Scaffold(
      appBar: AppBar(title: const Text('Report a Discrepancy')),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ScreenTitle(
              title: laundromat.name,
              subtitle:
                  'Let the manager know if machine count, room number, or '
                  'default cycle times don\'t match reality.',
            ),
            const SizedBox(height: 18),
            Form(
              key: _formKey,
              child: AppTextField(
                label: 'Describe the discrepancy',
                controller: _description,
                maxLines: 4,
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () {
                  if (!_formKey.currentState!.validate()) return;
                  data.submitDiscrepancy(
                      widget.laundromatId, _description.text.trim());
                  _description.clear();
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                        content: Text('Report submitted. Track it under Alerts.')),
                  );
                },
                child: const Text('Submit Report'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}