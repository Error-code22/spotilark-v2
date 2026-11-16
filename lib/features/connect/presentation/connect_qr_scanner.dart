/// Camera QR scanning for Connect pairing.
///
/// The launcher is a provider so widget tests can return a payload without a
/// camera. Camera scanning is intentionally Android/iOS-only: mobile_scanner
/// has no Windows plugin, and manual entry stays available everywhere.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../domain/connect_qr.dart';

/// Pushes the scanner and returns the raw QR string, or null when cancelled.
typedef ConnectQrScanLauncher = Future<String?> Function(BuildContext context);

/// Whether this build should offer the camera scan button.
final connectQrScanSupportedProvider = Provider<bool>((ref) {
  if (kIsWeb) return false;
  return Platform.isAndroid || Platform.isIOS;
});

/// Injectable camera seam. Tests override this with a payload-returning fake.
final connectQrScanLauncherProvider = Provider<ConnectQrScanLauncher>((ref) {
  return (context) {
    return Navigator.of(context, rootNavigator: true).push<String>(
      MaterialPageRoute<String>(
        builder: (_) => const ConnectQrScannerScreen(),
        fullscreenDialog: true,
      ),
    );
  };
});

class ConnectQrScannerScreen extends StatefulWidget {
  const ConnectQrScannerScreen({super.key});

  @override
  State<ConnectQrScannerScreen> createState() => _ConnectQrScannerScreenState();
}

class _ConnectQrScannerScreenState extends State<ConnectQrScannerScreen>
    with WidgetsBindingObserver {
  final MobileScannerController _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.noDuplicates,
  );

  bool _handled = false;
  String? _lastRejected;
  String? _error;

  bool get _cameraSupported =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_controller.dispose());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_cameraSupported || !_controller.value.hasCameraPermission) return;
    switch (state) {
      case AppLifecycleState.resumed:
        unawaited(_controller.start());
      case AppLifecycleState.inactive:
        unawaited(_controller.stop());
      case AppLifecycleState.detached:
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        return;
    }
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled || !mounted) return;

    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue;
      if (raw == null || raw.isEmpty) continue;

      if (ConnectQrPayload.tryParse(raw) == null) {
        // Keep scanning instead of closing on the first unrelated QR code.
        if (raw != _lastRejected) {
          _lastRejected = raw;
          setState(() {
            _error = 'That QR code is not a Spotilark Connect code.';
          });
        }
        continue;
      }

      _handled = true;
      Navigator.of(context).pop(raw);
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_cameraSupported) {
      return Scaffold(
        appBar: AppBar(title: const Text('Scan QR code')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.no_photography_outlined, size: 48),
                const SizedBox(height: 12),
                const Text(
                  'Camera scanning is available on the Android app. '
                  'Enter the PC address and pairing code instead.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Enter manually'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: const Text('Scan QR code'),
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: _onDetect,
            errorBuilder: (context, error) {
              return _CameraError(
                message: error.errorCode.message,
                onManualEntry: () => Navigator.of(context).pop(),
              );
            },
          ),
          IgnorePointer(
            child: Center(
              child: Container(
                width: 260,
                height: 260,
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.white70, width: 3),
                  borderRadius: BorderRadius.circular(24),
                ),
              ),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_error != null) ...[
                      _ScannerBanner(
                        text: _error!,
                        background: const Color(0xCC8B1A1A),
                      ),
                      const SizedBox(height: 12),
                    ],
                    const _ScannerBanner(
                      text: 'Point the camera at the QR code on the PC.',
                      background: Color(0xCC000000),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CameraError extends StatelessWidget {
  const _CameraError({required this.message, required this.onManualEntry});

  final String message;
  final VoidCallback onManualEntry;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Colors.black,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.no_photography_outlined,
                color: Colors.white,
                size: 48,
              ),
              const SizedBox(height: 12),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white),
              ),
              const SizedBox(height: 16),
              OutlinedButton(
                onPressed: onManualEntry,
                style: OutlinedButton.styleFrom(foregroundColor: Colors.white),
                child: const Text('Enter code manually'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ScannerBanner extends StatelessWidget {
  const _ScannerBanner({required this.text, required this.background});

  final String text;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: const TextStyle(color: Colors.white),
      ),
    );
  }
}
