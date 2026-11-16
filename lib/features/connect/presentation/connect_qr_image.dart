/// The QR image shown by a Connect host.
///
/// Kept as a widget with an inspectable [payload] so widget tests can verify
/// exactly what the phone will scan without decoding the painted modules.
library;

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../domain/connect_qr.dart';

class ConnectQrImage extends StatelessWidget {
  const ConnectQrImage({super.key, required this.payload, this.size = 200});

  final ConnectQrPayload payload;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: QrImageView(
        data: payload.encode(),
        size: size,
        padding: EdgeInsets.zero,
        backgroundColor: Colors.white,
        errorCorrectionLevel: QrErrorCorrectLevel.M,
        eyeStyle: const QrEyeStyle(
          eyeShape: QrEyeShape.square,
          color: Colors.black,
        ),
        dataModuleStyle: const QrDataModuleStyle(
          dataModuleShape: QrDataModuleShape.square,
          color: Colors.black,
        ),
        semanticsLabel: 'Connect pairing QR code',
      ),
    );
  }
}
