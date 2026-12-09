import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';
import '../../models/models.dart';
import '../../services/data_service.dart';

/// Figure 35: Scan QR on machine.
/// RLQ-013/RLQ-014: verifies the scanned machine ID against the user's
/// active queue entry, then writes the (simulated) unlock signal.
class QrScanScreen extends StatefulWidget {
  final Machine machine;
  final QueueEntry entry;
  const QrScanScreen({super.key, required this.machine, required this.entry});

  @override
  State<QrScanScreen> createState() => _QrScanScreenState();
}

class _QrScanScreenState extends State<QrScanScreen> {
  final _controller = MobileScannerController();
  bool _handled = false;

  void _handleCode(String code) {
    if (_handled) return;
    _handled = true;
    final data = context.read<DataService>();
    final ok = data.scanQrAndUnlock(widget.entry.id, code);
    if (ok) {
      Navigator.of(context).pop(true);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(data.queueError ?? 'Invalid QR code')),
      );
      Future.delayed(const Duration(milliseconds: 900), () {
        _handled = false;
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text('Scan ${widget.machine.label}'),
      ),
      body: Column(
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                MobileScanner(
                  controller: _controller,
                  onDetect: (capture) {
                    final barcodes = capture.barcodes;
                    if (barcodes.isNotEmpty && barcodes.first.rawValue != null) {
                      _handleCode(barcodes.first.rawValue!);
                    }
                  },
                ),
                Center(
                  child: Container(
                    width: 220,
                    height: 220,
                    decoration: BoxDecoration(
                      border: Border.all(color: Colors.white, width: 2),
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Container(
            width: double.infinity,
            color: Colors.black,
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                const Text(
                  'Point your camera at the QR sticker on the machine',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white70),
                ),
                const SizedBox(height: 16),
                // Demo helper: physical camera / printed QR isn't available
                // in this preview, so this simulates a successful scan of
                // the correct machine's code.
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white54),
                  ),
                  onPressed: () => _handleCode(widget.machine.qrCode),
                  icon: const Icon(Icons.qr_code_2),
                  label: const Text('Simulate successful scan (demo)'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
