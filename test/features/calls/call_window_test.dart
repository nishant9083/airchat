import 'package:airchat/app/theme/app_theme.dart';
import 'package:airchat/features/calls/call_actions.dart';
import 'package:airchat/features/calls/call_peer.dart';
import 'package:airchat/features/calls/call_state_provider.dart';
import 'package:airchat/features/calls/call_window.dart';
import 'package:airchat/features/calls/calling_screen.dart';
import 'package:airchat/features/calls/widgets/call_video_view.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _asha = CallPeer(id: 'peer-1', name: 'Asha');
const _ravi = CallPeer(id: 'peer-2', name: 'Ravi');

class _Control implements CallControl {
  @override
  Future<void> accept(String peerId, {bool camera = true}) async {}
  @override
  Future<void> reject(String peerId) async {}
  @override
  Future<void> hangUp(String peerId) async {}
  @override
  Future<void> setMuted(bool muted) async {}
}

/// The app's layout in miniature: pages below, the call window layer on
/// top (as `app/app.dart` does). The page has a button behind the window's
/// empty space, to check taps get through.
Future<(CallStateProvider, WidgetRef)> _pump(WidgetTester tester) async {
  final call = CallStateProvider();
  late WidgetRef ref;
  var behindTaps = 0;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        callStateProvider.overrideWith((ref) => call),
        callActionsProvider.overrideWithValue(_Control()),
        callStreamsProvider.overrideWithValue(
          CallStreams(local: () => null, remote: () => null),
        ),
      ],
      child: MaterialApp(
        theme: AirChatTheme.light(),
        builder: (context, child) => Stack(
          children: [
            child!,
            const Positioned.fill(child: CallWindowLayer()),
          ],
        ),
        home: Consumer(
          builder: (context, r, _) {
            ref = r;
            return Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: StatefulBuilder(
                  builder: (context, setState) => TextButton(
                    onPressed: () => setState(() => behindTaps++),
                    child: Text('Behind $behindTaps'),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
  return (call, ref);
}

Future<void> _call(
  WidgetTester tester,
  CallStateProvider call,
  CallPeer p,
) async {
  call.startOutgoingCall(p.id, 'call-${p.id}');
  await tester.pump();
}

/// Ends the call and lets its reset-to-idle timer run.
Future<void> _end(WidgetTester tester, CallStateProvider call) async {
  call.endCall();
  await tester.pump(const Duration(seconds: 3));
}

void main() {
  // Tests run on a desktop host, where voice calls use the window.
  testWidgets('a voice call shows the window; ending the call hides it', (
    tester,
  ) async {
    final (call, ref) = await _pump(tester);
    await _call(tester, call, _asha);
    presentCall(ref, _asha, video: false);
    await tester.pump();
    expect(find.byType(DraggableOverlayWidget), findsOneWidget);
    expect(find.text('Asha'), findsOneWidget);

    call.endCall();
    await tester.pump();
    expect(find.byType(DraggableOverlayWidget), findsNothing);
    expect(ref.read(callWindowProvider).peer, isNull);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('the next call shows the window again (1.1 kept it hidden '
      'after a call ended on its own)', (tester) async {
    final (call, ref) = await _pump(tester);
    await _call(tester, call, _asha);
    presentCall(ref, _asha, video: false);
    await tester.pump();
    call.endCall();
    await tester.pump();

    await _call(tester, call, _ravi);
    presentCall(ref, _ravi, video: false);
    await tester.pump();
    expect(find.text('Ravi'), findsOneWidget);
    await _end(tester, call);
  });

  testWidgets('Hide closes the window and brings the banner back', (
    tester,
  ) async {
    final (call, ref) = await _pump(tester);
    await _call(tester, call, _asha);
    presentCall(ref, _asha, video: false);
    await tester.pump();
    expect(call.isCallingScreenOpen, isTrue);

    await tester.tap(find.byTooltip('Hide'));
    await tester.pump();
    expect(find.byType(DraggableOverlayWidget), findsNothing);
    expect(call.isCallingScreenOpen, isFalse);
    await _end(tester, call);
  });

  testWidgets('taps outside the window reach the page below', (tester) async {
    final (call, ref) = await _pump(tester);
    await _call(tester, call, _asha);
    presentCall(ref, _asha, video: false);
    await tester.pump();
    await tester.tap(find.text('Behind 0'));
    await tester.pump();
    expect(find.text('Behind 1'), findsOneWidget);
    await _end(tester, call);
  });

  testWidgets('stays on screen: bottom right by default, clamped after '
      'the window shrinks', (tester) async {
    tester.view
      ..physicalSize = const Size(1200, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final (call, ref) = await _pump(tester);
    ref.read(callWindowProvider).position = const Offset(1100, 700);
    await _call(tester, call, _asha);
    presentCall(ref, _asha, video: false);
    await tester.pump();

    Rect box() => tester.getRect(find.byType(DraggableOverlayWidget));
    expect(box().right, lessThanOrEqualTo(1200));
    expect(box().bottom, lessThanOrEqualTo(800));

    tester.view.physicalSize = const Size(700, 500);
    await tester.pump();
    expect(box().right, lessThanOrEqualTo(700));
    expect(box().bottom, lessThanOrEqualTo(500));
    expect(box().left, greaterThanOrEqualTo(0));
    await _end(tester, call);
  });

  test('phones and video calls use the full screen', () {
    expect(callUsesFullScreen(video: true), isTrue);
  });
}
