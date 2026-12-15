import 'dart:convert';
import 'dart:io';

import 'package:airchat/shared/media/video_thumbnails.dart';
import 'package:airchat/shared/media/viewer/media_item.dart';
import 'package:airchat/shared/media/viewer/media_viewer.dart';
import 'package:airchat/shared/media/viewer/video_page.dart';
import 'package:airchat/shared/media/viewer/zoomable_image.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// A 1x1 PNG.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
);

void main() {
  late Directory dir;
  late List<MediaItem> photos;
  var playersMade = 0;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('airchat_viewer_');
    photos = [
      for (var i = 0; i < 3; i++)
        MediaItem(
          path: (File('${dir.path}/p$i.png')..writeAsBytesSync(_png)).path,
          id: 'm$i',
          outgoing: i.isEven,
          sentAt: DateTime(2026, 12, 14, 10, i),
        ),
    ];
    playersMade = 0;
  });

  tearDown(() => dir.deleteSync(recursive: true));

  /// A screen with a button that opens the viewer the way the app does:
  /// see-through route over it.
  Future<void> open(
    WidgetTester tester,
    List<MediaItem> items, {
    int at = 0,
  }) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          videoThumbProvider.overrideWith((ref, path) async => null),
          viewerPlayerFactoryProvider.overrideWithValue(() {
            playersMade++;
            throw StateError('no native player in tests');
          }),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    PageRouteBuilder<void>(
                      opaque: false,
                      pageBuilder: (_, _, _) =>
                          MediaViewer(items: items, initialIndex: at),
                    ),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  bool viewerOpen() => find.byType(MediaViewer).evaluate().isNotEmpty;

  double topBarOpacity(WidgetTester tester) => tester
      .widget<AnimatedOpacity>(
        find.ancestor(
          of: find.byTooltip('Close'),
          matching: find.byType(AnimatedOpacity),
        ),
      )
      .opacity;

  testWidgets('opens where asked, with sender and "n of m"', (tester) async {
    await open(tester, photos, at: 1);
    expect(find.text('2 of 3'), findsOneWidget);
    // m1 is theirs; with no chat given the title falls back to "Photo".
    expect(find.text('Photo'), findsOneWidget);
  });

  testWidgets('swipe and arrow keys move; Esc closes', (tester) async {
    await open(tester, photos);
    expect(find.text('You'), findsOneWidget);

    await tester.fling(find.byType(PageView), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('2 of 3'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(find.text('3 of 3'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(find.text('2 of 3'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(viewerOpen(), isFalse);
  });

  testWidgets('a short drag springs back; a long one closes', (tester) async {
    await open(tester, photos);
    await tester.drag(find.byType(ZoomableImage), const Offset(0, 60));
    await tester.pumpAndSettle();
    expect(viewerOpen(), isTrue);
    expect(find.text('1 of 3'), findsOneWidget);

    await tester.drag(find.byType(ZoomableImage), const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(viewerOpen(), isFalse);
  });

  testWidgets('a tap hides the bars and another brings them back', (
    tester,
  ) async {
    await open(tester, photos);
    expect(topBarOpacity(tester), 1);
    await tester.tap(find.byType(ZoomableImage));
    // Past the double-tap wait, so it counts as a single tap.
    await tester.pumpAndSettle(const Duration(milliseconds: 400));
    expect(topBarOpacity(tester), 0);
    await tester.tap(find.byType(ZoomableImage));
    await tester.pumpAndSettle(const Duration(milliseconds: 400));
    expect(topBarOpacity(tester), 1);
  });

  testWidgets('double-tap zooms (and locks paging), again zooms out', (
    tester,
  ) async {
    await open(tester, photos);
    ScrollPhysics? physics() =>
        tester.widget<PageView>(find.byType(PageView)).physics;
    double scale() => tester
        .widget<InteractiveViewer>(find.byType(InteractiveViewer))
        .transformationController!
        .value
        .getMaxScaleOnAxis();

    Future<void> doubleTap() async {
      final at = tester.getCenter(find.byType(ZoomableImage));
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tapAt(at);
      await tester.pumpAndSettle();
    }

    await doubleTap();
    expect(scale(), closeTo(2.5, 0.01));
    expect(physics(), isA<NeverScrollableScrollPhysics>());

    await doubleTap();
    expect(scale(), closeTo(1, 0.01));
    expect(physics(), isA<PageScrollPhysics>());
  });

  testWidgets('a pinch that drifts sideways zooms instead of paging', (
    tester,
  ) async {
    await open(tester, photos, at: 1);
    final c = tester.getCenter(find.byType(ZoomableImage));
    final a = await tester.startGesture(c - const Offset(20, 0), pointer: 1);
    final b = await tester.startGesture(c + const Offset(20, 0), pointer: 2);
    await tester.pump();
    // Spreading, but both fingers drift left, as real pinches do.
    for (var i = 0; i < 10; i++) {
      await a.moveBy(const Offset(-14, 0));
      await b.moveBy(const Offset(4, 0));
      await tester.pump();
    }
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
    expect(find.text('2 of 3'), findsOneWidget, reason: 'did not page');
    final scale = tester
        .widget<InteractiveViewer>(find.byType(InteractiveViewer))
        .transformationController!
        .value
        .getMaxScaleOnAxis();
    expect(scale, greaterThan(1.5), reason: 'zoomed');
  });

  testWidgets('from a video, swiping pages and dragging down closes', (
    tester,
  ) async {
    // No native player in tests: the page shows "can't play", which is
    // enough to check that nothing on a video page swallows the gestures.
    final video = MediaItem(path: '${dir.path}/v.mp4', id: 'v', video: true);
    await open(tester, [video, photos.first]);
    expect(find.text("Can't play this video"), findsOneWidget);

    await tester.fling(find.byType(VideoPage), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('2 of 2'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(find.text('1 of 2'), findsOneWidget);
    await tester.drag(find.byType(VideoPage), const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(viewerOpen(), isFalse);
  });

  testWidgets('a video next door is not loaded while a photo is shown', (
    tester,
  ) async {
    final video = MediaItem(path: '${dir.path}/v.mp4', id: 'v', video: true);
    await open(tester, [photos.first, video]);
    // Built next door while idle, but nothing loaded for it.
    expect(playersMade, 0);
    expect(find.byType(VideoPage, skipOffstage: false), findsNothing);
  });
}
