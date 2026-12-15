import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// What a scan attempt produced.
class QrScanResult {
  const QrScanResult.read(this.payload) : problem = null;
  const QrScanResult.failed(this.problem) : payload = null;

  /// The text of the code, or `null` when nothing was read.
  final String? payload;

  /// What went wrong, when the camera said. `null` when the coordinator simply
  /// backed out.
  final String? problem;
}

/// Reads one QR code. An interface so the app can be driven in a test — and on
/// a desk — without a camera.
abstract interface class QrScanner {
  Future<QrScanResult> scan(BuildContext context);
}

/// The real camera, on a full screen of its own.
class PlatformQrScanner implements QrScanner {
  const PlatformQrScanner();

  @override
  Future<QrScanResult> scan(BuildContext context) async {
    final result = await Navigator.of(context).push<QrScanResult>(
      MaterialPageRoute<QrScanResult>(builder: (_) => const _QrScanPage()),
    );
    return result ?? const QrScanResult.failed(null);
  }
}

class _QrScanPage extends StatefulWidget {
  const _QrScanPage();

  @override
  State<_QrScanPage> createState() => _QrScanPageState();
}

class _QrScanPageState extends State<_QrScanPage> {
  final MobileScannerController _controller = MobileScannerController(
    formats: const <BarcodeFormat>[BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  bool _done = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _finish(QrScanResult result) {
    if (_done) return;
    _done = true;
    Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Scan the QR code')),
      body: Column(
        children: <Widget>[
          Expanded(
            child: MobileScanner(
              controller: _controller,
              onDetect: (capture) {
                final raw = capture.barcodes
                    .map((b) => b.rawValue)
                    .whereType<String>()
                    .map((v) => v.trim())
                    .where((v) => v.isNotEmpty)
                    .firstOrNull;
                if (raw == null) {
                  _finish(
                    const QrScanResult.failed(
                      'a code was seen but it carried no readable text',
                    ),
                  );
                  return;
                }
                _finish(QrScanResult.read(raw));
              },
              onDetectError: (error, _) =>
                  _finish(QrScanResult.failed('the scanner failed: $error')),
              errorBuilder: (context, error) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      Text(
                        'The camera is not available (${error.errorCode.name}).',
                        style: theme.textTheme.titleMedium,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Go back and record the attempt anyway: it will be kept '
                        'as an exception naming the unreadable code, never as '
                        'attendance.',
                        style: theme.textTheme.bodySmall,
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              'A QR code proves a code was presented to this camera. It does '
              'not prove who presented it: codes can be photographed and '
              'forwarded.',
              style: theme.textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}
