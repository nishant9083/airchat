import 'package:airchat/features/calls/widgets/video_call_stage.dart';
import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Stands in for a video view: counts how often its state is created, so
/// a test can tell whether a swap recreated it (a native renderer would be
/// torn down and set up again).
class _Probe extends StatefulWidget {
  const _Probe(this.name, this.cover, this.created, {super.key});

  final String name;
  final bool cover;
  final Map<String, int> created;

  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  @override
  void initState() {
    super.initState();
    widget.created.update(widget.name, (n) => n + 1, ifAbsent: () => 1);
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: widget.name == 'remote' ? Colors.blue : Colors.green,
    child: Text('${widget.name} ${widget.cover ? 'cover' : 'fit'}'),
  );
}

void main() {
  late Map<String, int> created;
  var taps = 0;

  setUp(() {
    created = {};
    taps = 0;
  });

  StageView view(String name) =>
      (cover) => _Probe(name, cover, created, key: ValueKey(name));

  Future<void> pump(
    WidgetTester tester, {
    bool local = true,
    bool pip = false,
  }) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: VideoCallStage(
            remote: view('remote'),
            local: local ? view('local') : null,
            onTap: () => taps++,
            insets: EdgeInsets.zero,
            pip: pip,
          ),
        ),
      ),
    );
  }

  VideoCallStageState stage(WidgetTester tester) =>
      tester.state<VideoCallStageState>(find.byType(VideoCallStage));

  Size sizeOf(WidgetTester tester, String name) =>
      tester.getSize(find.byKey(ValueKey('stage-$name')));

  testWidgets('the other side is big, this camera a tile at the top right', (
    tester,
  ) async {
    await pump(tester);
    expect(sizeOf(tester, 'remote'), const Size(400, 800));
    expect(sizeOf(tester, 'local'), VideoCallStage.tileSize);
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('stage-local'))),
      Offset(400 - VideoCallStage.tileSize.width, 0),
    );
  });

  testWidgets('tapping the tile swaps them, keeping both views', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.text('local cover'));
    await tester.pumpAndSettle();
    expect(stage(tester).swapped, isTrue);
    expect(sizeOf(tester, 'local'), const Size(400, 800));
    expect(sizeOf(tester, 'remote'), VideoCallStage.tileSize);
    // Not recreated: the renderers would be.
    expect(created, {'remote': 1, 'local': 1});

    await tester.tap(find.textContaining('remote'));
    await tester.pumpAndSettle();
    expect(stage(tester).swapped, isFalse);
    expect(created, {'remote': 1, 'local': 1});
  });

  testWidgets('the tile can be dragged and snaps to the nearest corner', (
    tester,
  ) async {
    await pump(tester);
    await tester.drag(find.text('local cover'), const Offset(-300, 500));
    await tester.pumpAndSettle();
    expect(stage(tester).corner, TileCorner.bottomLeft);
    expect(
      tester.getBottomLeft(find.byKey(const ValueKey('stage-local'))),
      const Offset(0, 800),
    );
    expect(taps, 0);
  });

  testWidgets('a tap on the big picture is passed on; a double tap switches '
      'between fill and fit', (tester) async {
    await pump(tester);
    await tester.tap(find.text('remote cover'));
    // A single tap waits out the double-tap window first.
    await tester.pump(kDoubleTapTimeout + const Duration(milliseconds: 50));
    expect(taps, 1);

    final big = find.text('remote cover');
    await tester.tap(big);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(big);
    await tester.pumpAndSettle();
    expect(stage(tester).cover, isFalse);
    expect(find.text('remote fit'), findsOneWidget);
    // The tile always fills.
    expect(find.text('local cover'), findsOneWidget);
  });

  testWidgets('no camera, no tile; turning it off while big swaps back', (
    tester,
  ) async {
    await pump(tester, local: false);
    expect(find.byKey(const ValueKey('stage-local')), findsNothing);

    await pump(tester);
    await tester.tap(find.text('local cover'));
    await tester.pumpAndSettle();
    expect(stage(tester).swapped, isTrue);
    await pump(tester, local: false);
    await tester.pumpAndSettle();
    expect(stage(tester).swapped, isFalse);
    expect(sizeOf(tester, 'remote'), const Size(400, 800));
  });

  testWidgets('picture-in-picture shows the big picture only', (tester) async {
    await pump(tester, pip: true);
    expect(find.byKey(const ValueKey('stage-local')), findsNothing);
    expect(sizeOf(tester, 'remote'), const Size(400, 800));
  });
}
