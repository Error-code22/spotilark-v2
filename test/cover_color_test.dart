import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spotilark/features/library/presentation/widgets/cover_color.dart';

/// Renders a solid square PNG so the extractor has real encoded bytes to read.
Future<Uint8List> _solidPng(Color color, {int size = 32}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble()),
    Paint()..color = color,
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(size, size);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  return data!.buffer.asUint8List();
}

int _channelDelta(Color a, Color b) {
  final ar = (a.r * 255).round(), ag = (a.g * 255).round(), ab = (a.b * 255).round();
  final br = (b.r * 255).round(), bg = (b.g * 255).round(), bb = (b.b * 255).round();
  final dr = (ar - br).abs(), dg = (ag - bg).abs(), db = (ab - bb).abs();
  return dr > dg ? (dr > db ? dr : db) : (dg > db ? dg : db);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('extracts the dominant color from a solid cover', () async {
    const crimson = Color(0xFFC2185B);
    final bytes = await _solidPng(crimson);
    final color = await extractDominantColor(bytes);
    expect(color, isNotNull);
    expect(_channelDelta(color!, crimson), lessThanOrEqualTo(4));
  });

  test('keeps a usable color for a monochrome cover', () async {
    const grey = Color(0xFF808080);
    final bytes = await _solidPng(grey);
    final color = await extractDominantColor(bytes);
    expect(color, isNotNull);
    expect(_channelDelta(color!, grey), lessThanOrEqualTo(4));
  });

  test('returns null for undecodable bytes instead of throwing', () async {
    final garbage = Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8]);
    expect(await extractDominantColor(garbage), isNull);
  });
}
