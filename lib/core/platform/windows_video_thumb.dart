/// Windows video thumbnails via the shell's `IShellItemImageFactory`.
///
/// The desktop library has no MediaStore, so the video grid used to show a
/// placeholder for every local video. Windows already ships thumbnail handlers
/// for common containers (mp4, mkv, webm, …) and caches the results; this file
/// asks the shell for a small still image and converts the returned HBITMAP
/// to PNG. Pure `dart:ffi` - no extra packages and no bundled ffmpeg.
///
/// Every failure (unsupported container, missing codec, shell error) is a
/// normal miss returning `null`, so callers keep their placeholder.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

/// Extracts a [width] x [height] thumbnail for the video at [path].
///
/// Returns PNG bytes, or `null` when Windows cannot produce a thumbnail.
/// Work runs on a short-lived isolate so a slow shell handler never blocks
/// the UI isolate.
Future<Uint8List?> windowsVideoThumbnail(
  String path, {
  int width = 320,
  int height = 180,
}) async {
  if (!Platform.isWindows || path.isEmpty || width <= 0 || height <= 0) {
    return null;
  }
  try {
    return await _withSlot(
      () => Isolate.run(() => _extractSync(path, width, height)),
    );
  } catch (_) {
    return null;
  }
}

/// Caps concurrent shell extractions: a just-opened Videos grid asks for a
/// dozen thumbnails at once, and spawning an isolate per visible card with no
/// limit would fight the UI isolate for CPU.
const int _maxConcurrent = 4;
int _active = 0;
final Queue<Completer<void>> _waiters = Queue<Completer<void>>();

Future<T> _withSlot<T>(Future<T> Function() task) async {
  if (_active >= _maxConcurrent) {
    final waiter = Completer<void>();
    _waiters.add(waiter);
    await waiter.future;
  }
  _active++;
  try {
    return await task();
  } finally {
    _active--;
    if (_waiters.isNotEmpty) {
      _waiters.removeFirst().complete();
    }
  }
}

// ── Native bindings (isolate-local lazy finals) ───────────────────────────

final _kernel32 = DynamicLibrary.open('kernel32.dll');
final _shell32 = DynamicLibrary.open('shell32.dll');
final _gdi32 = DynamicLibrary.open('gdi32.dll');
final _user32 = DynamicLibrary.open('user32.dll');
final _ole32 = DynamicLibrary.open('ole32.dll');

typedef _LocalAllocNative = Pointer<Void> Function(Uint32, IntPtr);
typedef _LocalAllocDart = Pointer<Void> Function(int, int);
typedef _LocalFreeNative = Pointer<Void> Function(Pointer<Void>);
typedef _LocalFreeDart = Pointer<Void> Function(Pointer<Void>);

final _localAlloc = _kernel32
    .lookupFunction<_LocalAllocNative, _LocalAllocDart>('LocalAlloc');
final _localFree = _kernel32
    .lookupFunction<_LocalFreeNative, _LocalFreeDart>('LocalFree');

final _shCreateItem = _shell32.lookupFunction<
    Int32 Function(
      Pointer<Uint16>,
      Pointer<Void>,
      Pointer<Void>,
      Pointer<Pointer<Void>>,
    ),
    int Function(
      Pointer<Uint16>,
      Pointer<Void>,
      Pointer<Void>,
      Pointer<Pointer<Void>>,
    )>('SHCreateItemFromParsingName');

final _coInitializeEx = _ole32.lookupFunction<
    Int32 Function(Pointer<Void>, Uint32),
    int Function(Pointer<Void>, int)>('CoInitializeEx');
final _coUninitialize = _ole32.lookupFunction<
    Void Function(),
    void Function()>('CoUninitialize');

final _getObject = _gdi32.lookupFunction<
    Int32 Function(Pointer<Void>, Int32, Pointer<Void>),
    int Function(Pointer<Void>, int, Pointer<Void>)>('GetObjectW');
final _deleteObject = _gdi32.lookupFunction<
    Int32 Function(Pointer<Void>),
    int Function(Pointer<Void>)>('DeleteObject');
final _getDibBits = _gdi32.lookupFunction<
    Int32 Function(
      Pointer<Void>,
      Pointer<Void>,
      Uint32,
      Uint32,
      Pointer<Void>,
      Pointer<Void>,
      Uint32,
    ),
    int Function(
      Pointer<Void>,
      Pointer<Void>,
      int,
      int,
      Pointer<Void>,
      Pointer<Void>,
      int,
    )>('GetDIBits');
final _getDc = _user32.lookupFunction<
    Pointer<Void> Function(Pointer<Void>),
    Pointer<Void> Function(Pointer<Void>)>('GetDC');
final _releaseDc = _user32.lookupFunction<
    Int32 Function(Pointer<Void>, Pointer<Void>),
    int Function(Pointer<Void>, Pointer<Void>)>('ReleaseDC');

final class _Bitmap extends Struct {
  @Int32()
  external int bmType;
  @Int32()
  external int bmWidth;
  @Int32()
  external int bmHeight;
  @Int32()
  external int bmWidthBytes;
  @Uint16()
  external int bmPlanes;
  @Uint16()
  external int bmBitsPixel;
  external Pointer<Void> bmBits;
}

final class _BitmapInfoHeader extends Struct {
  @Uint32()
  external int biSize;
  @Int32()
  external int biWidth;
  @Int32()
  external int biHeight;
  @Uint16()
  external int biPlanes;
  @Uint16()
  external int biBitCount;
  @Uint32()
  external int biCompression;
  @Uint32()
  external int biSizeImage;
  @Int32()
  external int biXPelsPerMeter;
  @Int32()
  external int biYPelsPerMeter;
  @Uint32()
  external int biClrUsed;
  @Uint32()
  external int biClrImportant;
}

/// `IID_IShellItemImageFactory` = {bcc18b79-ba16-442f-80c4-8a59c30c463b}
/// in the in-memory GUID layout (little-endian data1/2/3 + raw data4).
const List<int> _iidImageFactory = <int>[
  0x79, 0x8B, 0xC1, 0xBC, 0x16, 0xBA, 0x2F, 0x44, //
  0x80, 0xC4, 0x8A, 0x59, 0xC3, 0x0C, 0x46, 0x3B,
];

const int _lmptr = 0x0040; // LMEM_FIXED | LMEM_ZEROINIT
const int _siigbfThumbnailOnly = 0x008;
const int _coinitApartmentThreaded = 0x2;
const int _rpcEChangedMode = -2147417850; // 0x80010106
const int _sFalse = 1;

Uint8List? _extractSync(String path, int width, int height) {
  // Some shell handlers need COM; the isolate starts clean so pair init/uninit.
  final coHr = _coInitializeEx(nullptr, _coinitApartmentThreaded);
  if (coHr < 0 && coHr != _rpcEChangedMode) return null;
  final shouldUninit = coHr == 0 || coHr == _sFalse;

  Pointer<Uint16>? pathPtr;
  Pointer<Void>? iidPtr;
  Pointer<Void>? factoryPtr;
  Pointer<Void>? hbm;
  Pointer<Void>? bitmapMem;
  Pointer<Void>? headerMem;
  Pointer<Void>? pixels;
  Pointer<Void>? screenDc;

  try {
    // The shell returns SIZE by value; on 64-bit Windows an 8-byte struct is
    // passed in one register, so only x64/arm64 builds are supported here.
    if (sizeOf<IntPtr>() != 8) return null;

    pathPtr = _localAlloc(_lmptr, (path.codeUnits.length + 1) * 2)
        .cast<Uint16>();
    final pathUnits = pathPtr.asTypedList(path.codeUnits.length + 1);
    pathUnits.setAll(0, path.codeUnits);
    pathUnits[path.codeUnits.length] = 0;

    iidPtr = _localAlloc(_lmptr, _iidImageFactory.length);
    iidPtr.cast<Uint8>().asTypedList(_iidImageFactory.length)
        .setAll(0, _iidImageFactory);

    final factoryOut = _localAlloc(_lmptr, sizeOf<Pointer<Void>>())
        .cast<Pointer<Void>>();
    try {
      final hr = _shCreateItem(pathPtr, nullptr, iidPtr, factoryOut);
      if (hr < 0 || factoryOut.value == nullptr) return null;
      factoryPtr = factoryOut.value;
    } finally {
      _localFree(factoryOut.cast());
    }

    // IShellItemImageFactory vtable: IUnknown[0..2], GetImage at index 3.
    final vtable = factoryPtr.cast<Pointer<Pointer<Void>>>().value;
    final getImageAddress = (vtable.cast<UintPtr>() + 3).value;
    final getImage = Pointer<
          NativeFunction<
            Int32 Function(
              Pointer<Void>,
              Int64,
              Int32,
              Pointer<Pointer<Void>>,
            )
          >
        >.fromAddress(getImageAddress)
        .asFunction<
          int Function(Pointer<Void>, int, int, Pointer<Pointer<Void>>)
        >();

    final sizeParam =
        (width & 0xFFFFFFFF) | ((height & 0xFFFFFFFF) << 32);
    final hbmOut = _localAlloc(_lmptr, sizeOf<Pointer<Void>>())
        .cast<Pointer<Void>>();
    try {
      final hr = getImage(
        factoryPtr,
        sizeParam,
        _siigbfThumbnailOnly,
        hbmOut,
      );
      if (hr < 0 || hbmOut.value == nullptr) return null;
      hbm = hbmOut.value;
    } finally {
      _localFree(hbmOut.cast());
    }

    bitmapMem = _localAlloc(_lmptr, sizeOf<_Bitmap>());
    final bitmap = bitmapMem.cast<_Bitmap>();
    if (_getObject(hbm, sizeOf<_Bitmap>(), bitmapMem) == 0) return null;
    final thumbWidth = bitmap.ref.bmWidth;
    final thumbHeight = bitmap.ref.bmHeight;
    if (thumbWidth <= 0 || thumbHeight <= 0) return null;

    headerMem = _localAlloc(_lmptr, sizeOf<_BitmapInfoHeader>());
    final header = headerMem.cast<_BitmapInfoHeader>();
    header.ref
      ..biSize = sizeOf<_BitmapInfoHeader>()
      ..biWidth = thumbWidth
      ..biHeight = -thumbHeight // negative = top-down rows
      ..biPlanes = 1
      ..biBitCount = 32
      ..biCompression = 0; // BI_RGB

    final rowBytes = thumbWidth * 4;
    pixels = _localAlloc(_lmptr, rowBytes * thumbHeight);
    screenDc = _getDc(nullptr);
    if (screenDc == nullptr) return null;
    final lines = _getDibBits(
      screenDc,
      hbm,
      0,
      thumbHeight,
      pixels,
      headerMem,
      0, // DIB_RGB_COLORS
    );
    if (lines == 0) return null;

    final bgra = pixels.cast<Uint8>().asTypedList(rowBytes * thumbHeight);
    final rgba = Uint8List(rowBytes * thumbHeight);
    for (var i = 0; i < thumbWidth * thumbHeight; i++) {
      final offset = i * 4;
      rgba[offset] = bgra[offset + 2];
      rgba[offset + 1] = bgra[offset + 1];
      rgba[offset + 2] = bgra[offset];
      // Some shell handlers leave alpha at 0; force opaque for card display.
      rgba[offset + 3] = 255;
    }
    return _encodePng(rgba, thumbWidth, thumbHeight);
  } catch (_) {
    return null;
  } finally {
    if (screenDc != null) {
      _releaseDc(nullptr, screenDc);
    }
    if (pixels != null) _localFree(pixels);
    if (headerMem != null) _localFree(headerMem);
    if (bitmapMem != null) _localFree(bitmapMem);
    if (hbm != null) _deleteObject(hbm);
    if (factoryPtr != null) {
      try {
        final vtable = factoryPtr.cast<Pointer<Pointer<Void>>>().value;
        final releaseAddress = (vtable.cast<UintPtr>() + 2).value;
        final release = Pointer<
              NativeFunction<Uint32 Function(Pointer<Void>)>
            >.fromAddress(releaseAddress)
            .asFunction<int Function(Pointer<Void>)>();
        release(factoryPtr);
      } catch (_) {
        // Best-effort COM release.
      }
    }
    if (iidPtr != null) _localFree(iidPtr);
    if (pathPtr != null) _localFree(pathPtr.cast());
    if (shouldUninit) _coUninitialize();
  }
}

// ── Minimal PNG encoder (RGBA 8-bit, no interlace) ────────────────────────

int _crc32(Uint8List data) {
  var crc = 0xFFFFFFFF;
  for (final byte in data) {
    crc ^= byte;
    for (var k = 0; k < 8; k++) {
      crc = (crc & 1) != 0 ? (0xEDB88320 ^ (crc >> 1)) : (crc >> 1);
    }
  }
  return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}

void _writeChunk(BytesBuilder out, String type, List<int> data) {
  final typeBytes = type.codeUnits;
  final length = ByteData(4)..setUint32(0, data.length);
  out.add(length.buffer.asUint8List());
  final body = Uint8List(typeBytes.length + data.length)
    ..setAll(0, typeBytes)
    ..setAll(typeBytes.length, data);
  out.add(body);
  final crc = ByteData(4)..setUint32(0, _crc32(body));
  out.add(crc.buffer.asUint8List());
}

Uint8List _encodePng(Uint8List rgba, int width, int height) {
  final rowBytes = width * 4;
  final raw = BytesBuilder(copy: false);
  for (var y = 0; y < height; y++) {
    raw.addByte(0); // filter type 0 (None)
    raw.add(Uint8List.sublistView(rgba, y * rowBytes, (y + 1) * rowBytes));
  }
  final compressed = ZLibCodec(level: 6).encode(raw.takeBytes());
  final ihdr = ByteData(13)
    ..setUint32(0, width)
    ..setUint32(4, height)
    ..setUint8(8, 8) // bit depth
    ..setUint8(9, 6) // color type RGBA
    ..setUint8(10, 0)
    ..setUint8(11, 0)
    ..setUint8(12, 0);
  final out = BytesBuilder(copy: false)
    ..add(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
  _writeChunk(out, 'IHDR', ihdr.buffer.asUint8List());
  _writeChunk(out, 'IDAT', compressed);
  _writeChunk(out, 'IEND', const []);
  return out.takeBytes();
}
