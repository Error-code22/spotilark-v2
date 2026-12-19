// Memory regression coverage: cover art is decoded at display size × device
// pixel ratio (instead of the file's full resolution) for the row/tile/player
// artwork widgets.
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/features/library/data/art_cache.dart';
import 'package:spotilark/features/library/presentation/widgets/album_art.dart';
import 'package:spotilark/features/library/presentation/widgets/playlist_cover.dart';

/// Valid 1×1 PNG bytes; the widget is built and inspected before decode.
final Uint8List _solidPngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);

void main() {
  testWidgets('AlbumArt decodes at display size × device pixel ratio', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 2.0;
    tester.view.physicalSize = const Size(800, 600);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          albumArtProvider.overrideWith((ref, albumId) async => _solidPngBytes),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: Center(
              // Explicit radius mirrors the player call site and keeps the
              // test from subscribing to the DB-backed cover-shape setting.
              child: AlbumArt(
                albumId: 1,
                size: 40,
                borderRadius: BorderRadius.all(Radius.circular(8)),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    final image = tester.widget<Image>(find.byType(Image));
    final provider = image.image;
    expect(provider, isA<ResizeImage>());
    final resized = provider as ResizeImage;
    expect(resized.width, 80);
    // Height is intentionally null: pinning both cacheWidth and cacheHeight
    // would stretch non-square artwork (ResizeImage defaults to exact size).
    expect(resized.height, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('PlaylistCover fallback art uses display-sized decode', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 3.0;
    tester.view.physicalSize = const Size(800, 600);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          albumArtProvider.overrideWith((ref, albumId) async => _solidPngBytes),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: Center(
              child: PlaylistCover(
                coverPath: null,
                size: 30,
                fallbackAlbumId: 9,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    final image = tester.widget<Image>(find.byType(Image));
    final provider = image.image;
    expect(provider, isA<ResizeImage>());
    final resized = provider as ResizeImage;
    expect(resized.width, 90);
    expect(resized.height, isNull);
    expect(tester.takeException(), isNull);
  });
}
