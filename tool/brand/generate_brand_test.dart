// Renders every icon and splash image from AirChatLogoPainter.
//
//   flutter test tool/brand/generate_brand_test.dart
//
// then `dart run flutter_launcher_icons` and
// `dart run flutter_native_splash:create` (see docs/architecture/branding.md).
// Run from the project root. --dart-define=PREVIEW=<dir> writes everything
// into that folder instead.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:airchat/shared/widgets/airchat_logo.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const _preview = String.fromEnvironment('PREVIEW');

Future<Uint8List> render(AirChatLogoPainter painter, int size) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  painter.paint(canvas, ui.Size.square(size.toDouble()));
  final image = await recorder.endRecording().toImage(size, size);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

/// An .ico holding PNG images (Windows Vista and later).
Uint8List ico(List<(int, Uint8List)> images) {
  final out = BytesBuilder();
  final header = ByteData(6)
    ..setUint16(0, 0, Endian.little)
    ..setUint16(2, 1, Endian.little)
    ..setUint16(4, images.length, Endian.little);
  out.add(header.buffer.asUint8List());
  var offset = 6 + 16 * images.length;
  for (final (size, png) in images) {
    final entry = ByteData(16)
      ..setUint8(0, size >= 256 ? 0 : size)
      ..setUint8(1, size >= 256 ? 0 : size)
      ..setUint8(2, 0)
      ..setUint8(3, 0)
      ..setUint16(4, 1, Endian.little)
      ..setUint16(6, 32, Endian.little)
      ..setUint32(8, png.length, Endian.little)
      ..setUint32(12, offset, Endian.little);
    out.add(entry.buffer.asUint8List());
    offset += png.length;
  }
  for (final (_, png) in images) {
    out.add(png);
  }
  return out.toBytes();
}

Future<void> write(String path, Uint8List bytes) async {
  final target = _preview.isEmpty
      ? path
      : p.join(_preview, path.replaceAll(RegExp(r'[\\/]'), '_'));
  await File(target).create(recursive: true);
  await File(target).writeAsBytes(bytes);
}

/// A tile for an .ico: small sizes fill more of the square.
AirChatLogoPainter icoTile(int size) => AirChatLogoPainter(
  shadow: false,
  tileShare: size <= 32 ? 0.94 : 0.88,
  markSize: size <= 32 ? 0.74 : (size <= 64 ? 0.68 : 0.62),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('render brand images', () async {
    // Build-time sources (not bundled into the app).
    await write(
      'branding/app_icon.png',
      await render(const AirChatLogoPainter(style: LogoStyle.square), 1024),
    );
    await write(
      'branding/app_icon_macos.png',
      await render(const AirChatLogoPainter(), 1024),
    );
    await write(
      'branding/adaptive_foreground.png',
      await render(
        const AirChatLogoPainter(style: LogoStyle.mark, markSize: 0.44),
        1024,
      ),
    );
    await write(
      'branding/adaptive_monochrome.png',
      await render(
        const AirChatLogoPainter(style: LogoStyle.silhouette, markSize: 0.44),
        1024,
      ),
    );
    // Shown at 128 dp (the image is taken as xxxhdpi).
    await write(
      'branding/splash.png',
      await render(
        const AirChatLogoPainter(style: LogoStyle.mark, markSize: 1),
        512,
      ),
    );
    // Android 12+: 1152 px, the mark inside the middle 768 px circle.
    await write(
      'branding/splash_android12.png',
      await render(
        const AirChatLogoPainter(style: LogoStyle.mark, markSize: 0.42),
        1152,
      ),
    );

    // Bundled: tray (macOS, Linux), Windows notifications; also the MSIX
    // and AppImage icon.
    await write(
      'assets/icon/icon.png',
      await render(const AirChatLogoPainter(shadow: false), 1024),
    );
    const traySizes = [16, 20, 24, 32, 40, 48, 64];
    await write(
      'assets/icon/tray.ico',
      ico([for (final s in traySizes) (s, await render(icoTile(s), s))]),
    );
    const appSizes = [16, 20, 24, 32, 40, 48, 64, 96, 128, 256];
    await write(
      'windows/runner/resources/app_icon.ico',
      ico([for (final s in appSizes) (s, await render(icoTile(s), s))]),
    );

    // Android notification icons: white silhouette, 24 dp.
    const densities = {
      'mdpi': 24,
      'hdpi': 36,
      'xhdpi': 48,
      'xxhdpi': 72,
      'xxxhdpi': 96,
    };
    for (final MapEntry(key: density, value: size) in densities.entries) {
      await write(
        'android/app/src/main/res/drawable-$density/ic_stat_airchat.png',
        await render(
          const AirChatLogoPainter(style: LogoStyle.silhouette, markSize: 0.9),
          size,
        ),
      );
    }
  });
}
