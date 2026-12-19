import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:airchat/shared/widgets/airchat_logo.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Renders [painter] at [size] px and returns RGBA bytes.
Future<ByteData> pixels(AirChatLogoPainter painter, int size) async {
  final recorder = ui.PictureRecorder();
  painter.paint(ui.Canvas(recorder), ui.Size.square(size.toDouble()));
  final image = await recorder.endRecording().toImage(size, size);
  final data = await image.toByteData();
  image.dispose();
  return data!;
}

/// (r, g, b, a) at [x], [y].
(int, int, int, int) at(ByteData d, int size, int x, int y) {
  final i = (y * size + x) * 4;
  return (
    d.getUint8(i),
    d.getUint8(i + 1),
    d.getUint8(i + 2),
    d.getUint8(i + 3),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const size = 256;
  // With the mark filling the canvas (markSize 1, scale 256/651) the wifi
  // dot (512, 606 in the 1024 grid) lands near (128, 165) and solid bubble
  // near (128, 28). In the square (markSize 0.62) the bubble's top is at
  // (128, 70).
  const blue = (0x00, 0x5C, 0xAE, 255);

  test('square: blue to the edges, white bubble, blue wifi', () async {
    final d = await pixels(
      const AirChatLogoPainter(style: LogoStyle.square),
      size,
    );
    expect(at(d, size, 1, 1), blue);
    expect(at(d, size, 128, 70), (255, 255, 255, 255));
  });

  test('tile: transparent corners, blue inside', () async {
    final d = await pixels(const AirChatLogoPainter(shadow: false), size);
    expect(at(d, size, 2, 2).$4, 0);
    expect(at(d, size, 40, 128), blue);
  });

  test('silhouette: the wifi is cut out of the white bubble', () async {
    final d = await pixels(
      const AirChatLogoPainter(style: LogoStyle.silhouette, markSize: 1),
      size,
    );
    // Somewhere on the bubble is opaque white, the dot is transparent.
    expect(at(d, size, 128, 165).$4, 0);
    expect(at(d, size, 128, 28), (255, 255, 255, 255));
    expect(at(d, size, 2, 2).$4, 0);
  });

  test('mark: wifi drawn in blue on white', () async {
    final d = await pixels(
      const AirChatLogoPainter(style: LogoStyle.mark, markSize: 1),
      size,
    );
    expect(at(d, size, 128, 165), blue);
    expect(at(d, size, 128, 28), (255, 255, 255, 255));
    expect(at(d, size, 2, 2).$4, 0);
  });

  testWidgets('the widget is labelled for screen readers', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Center(child: AirChatLogo(size: 64))),
    );
    expect(find.bySemanticsLabel('AirChat'), findsOneWidget);
    expect(tester.getSize(find.byType(AirChatLogo)), const Size.square(64));
  });
}
