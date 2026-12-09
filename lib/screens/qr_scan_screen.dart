import 'dart:convert';

import 'package:material_ui/material_ui.dart' hide Text;
import 'package:mobile_scanner/mobile_scanner.dart';

import '../core/allo_typography.dart';
import '../core/theme.dart';
import '../l10n/strings.dart';

/// Returns the raw QR payload. The caller decides whether it is a server URL,
/// an API key or a JSON object with both.
class QrScanScreen extends StatefulWidget {
  const QrScanScreen({super.key});

  @override
  State<QrScanScreen> createState() => _QrScanScreenState();
}

class _QrScanScreenState extends State<QrScanScreen> {
  final _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  bool _handled = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled) return;
    final value = capture.barcodes
        .map((barcode) => barcode.rawValue)
        .whereType<String>()
        .firstWhere((value) => value.trim().isNotEmpty, orElse: () => '');
    if (value.isEmpty) return;
    _handled = true;
    _controller.stop();
    Navigator.pop(context, value.trim());
  }

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    return Scaffold(
      appBar: AppBar(title: Text(tr("Scan server QR"))),
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(controller: _controller, onDetect: _onDetect),
          Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              margin: const EdgeInsets.all(20),
              padding: const EdgeInsets.all(14),
              decoration: panelDecoration(color: kSurface),
              child: Text(
                tr(
                  "Point the camera at a Scrob server QR code. It can contain the server URL, an API key, or JSON with both.",
                ),
                style: TextStyle(fontSize: 12, color: kBody, height: 1.4),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Parses a scanned payload into server/API-key fields.
({String? server, String? apiKey}) parseQrPayload(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return (server: null, apiKey: null);
  if (text.startsWith('{')) {
    try {
      final data = _asMap(jsonDecode(text));
      return (
        server: data['server']?.toString() ?? data['url']?.toString(),
        apiKey: data['api_key']?.toString() ?? data['apiKey']?.toString(),
      );
    } catch (_) {
      return (server: null, apiKey: null);
    }
  }
  if (text.startsWith('http://') || text.startsWith('https://')) {
    return (server: text, apiKey: null);
  }
  if (text.length >= 16 && !text.contains(' ')) {
    return (server: null, apiKey: text);
  }
  return (server: null, apiKey: null);
}

Map<String, dynamic> _asMap(dynamic value) =>
    value is Map ? value.cast<String, dynamic>() : const {};
