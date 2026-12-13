import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/features/qr/contact_code.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// The camera, looking for an AirChat QR code. Pops with the
/// [ContactCode] found, or null if closed.
class ScanCodePage extends StatefulWidget {
  const ScanCodePage({super.key});

  @override
  State<ScanCodePage> createState() => _ScanCodePageState();
}

class _ScanCodePageState extends State<ScanCodePage> {
  final _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
  );
  bool _done = false;
  bool _sawOtherCode = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_done) return;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue;
      if (raw == null) continue;
      final code = ContactCode.tryParse(raw);
      if (code != null) {
        _done = true;
        Navigator.of(context).pop(code);
        return;
      }
      if (!_sawOtherCode) setState(() => _sawOtherCode = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Scan code')),
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: _onDetect,
            errorBuilder: (context, error) => Center(
              child: Padding(
                padding: const EdgeInsets.all(Spacing.xl),
                child: Text(switch (error.errorCode) {
                  MobileScannerErrorCode.permissionDenied =>
                    'AirChat needs the camera to scan codes. Allow it in '
                        'the system settings.',
                  _ => 'The camera could not start (${error.errorCode.name}).',
                }, textAlign: TextAlign.center),
              ),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.all(Spacing.xl),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(Spacing.l),
                  child: Text(
                    _sawOtherCode
                        ? "That isn't an AirChat code. On the other device "
                              'open Nearby → My code.'
                        : 'Point the camera at the code on the other device '
                              '(Nearby → My code).',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
