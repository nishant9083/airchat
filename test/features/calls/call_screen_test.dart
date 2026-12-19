import 'package:airchat/app/theme/app_theme.dart';
import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/features/calls/call_actions.dart';
import 'package:airchat/features/calls/call_peer.dart';
import 'package:airchat/features/calls/call_state_provider.dart';
import 'package:airchat/features/calls/calling_screen.dart';
import 'package:airchat/features/calls/picture_in_picture.dart';
import 'package:airchat/features/calls/widgets/call_media_badges.dart';
import 'package:airchat/features/calls/widgets/call_video_view.dart';
import 'package:airchat/features/calls/widgets/video_call_stage.dart';
import 'package:airchat/transport/calls/call_media.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _peer = CallPeer(id: 'peer-1', name: 'Asha');

/// Mute goes to the call state like the real actions; the rest is only
/// recorded (no transport in widget tests).
class _Control implements CallControl {
  _Control(this.call);

  final CallStateProvider call;
  final log = <String>[];

  @override
  Future<void> accept(String peerId, {bool camera = true}) async =>
      log.add('accept $peerId camera=$camera');

  @override
  Future<void> reject(String peerId) async => log.add('reject $peerId');

  @override
  Future<void> hangUp(String peerId) async => log.add('hang up $peerId');

  @override
  Future<void> setMuted(bool muted) => call.setMuted(muted);
}

/// Picture-in-picture without Android: records what the screen asks.
class _FakePip extends PictureInPicture {
  _FakePip({this.isSupported = true, this.isActive = false})
    : super(android: false);

  final bool isSupported;
  final bool isActive;
  final allowed = <bool>[];
  var entered = 0;

  @override
  bool get supported => isSupported;

  @override
  bool get active => isActive;

  @override
  Future<void> allow(bool allowed) async => this.allowed.add(allowed);

  @override
  Future<void> enter() async => entered++;
}

CallStateProvider _inCall({CallMediaStatus? media}) {
  final call = CallStateProvider()
    ..currentCallUserId = _peer.id
    ..callId = 'call-1'
    ..callDirection = 'Outgoing'
    ..callState = CallState.inCall
    ..callStartTime = DateTime.now().subtract(const Duration(seconds: 65));
  call.setMedia(media);
  return call;
}

Future<_Control> _pump(
  WidgetTester tester,
  CallStateProvider call, {
  bool showSpeaker = true,
  PictureInPicture? pip,
}) async {
  final control = _Control(call);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        callStateProvider.overrideWith((ref) => call),
        callActionsProvider.overrideWithValue(control),
        pictureInPictureProvider.overrideWith(
          (ref) => pip ?? _FakePip(isSupported: false),
        ),
        // No native video in tests: the screen shows its fallbacks.
        callStreamsProvider.overrideWithValue(
          CallStreams(local: () => null, remote: () => null),
        ),
      ],
      child: MaterialApp(
        theme: AirChatTheme.light(),
        home: CallScreen(user: _peer, showSpeaker: showSpeaker),
      ),
    ),
  );
  await tester.pump();
  return control;
}

/// Opens the screen as a page over a home page, as the app does, with the
/// call marked as on screen.
Future<void> _pumpAsPage(WidgetTester tester, CallStateProvider call) async {
  call.setCallingScreen(true);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        callStateProvider.overrideWith((ref) => call),
        callActionsProvider.overrideWithValue(_Control(call)),
        pictureInPictureProvider.overrideWith(
          (ref) => _FakePip(isSupported: false),
        ),
        callStreamsProvider.overrideWithValue(
          CallStreams(local: () => null, remote: () => null),
        ),
      ],
      child: MaterialApp(
        theme: AirChatTheme.light(),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const CallScreen(user: _peer),
              ),
            ),
            child: const Text('home'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('home'));
  await tester.pumpAndSettle();
  expect(find.byType(CallScreen), findsOneWidget);
}

/// Removes the screen so its once-a-second timer stops.
Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
}

void main() {
  group('callStatusLabel', () {
    test('follows the call and then the media link', () {
      final call = _inCall();
      expect(callStatusLabel(call), 'Connecting…');
      call.setMedia(
        const CallMediaStatus(link: CallLink.reconnecting, encrypted: true),
      );
      expect(callStatusLabel(call), 'Reconnecting…');
      call.setMedia(
        const CallMediaStatus(link: CallLink.connected, encrypted: true),
      );
      expect(callStatusLabel(call), matches(RegExp(r'^01:0\d$')));
      call.callState = CallState.ringing;
      expect(callStatusLabel(call), 'Incoming call');
      call.callState = CallState.calling;
      expect(callStatusLabel(call), 'Calling…');
    });
  });

  group('CallScreen', () {
    testWidgets('an encrypted, connected call shows its duration and lock', (
      tester,
    ) async {
      final call = _inCall(
        media: const CallMediaStatus(
          link: CallLink.connected,
          encrypted: true,
          quality: CallQuality.good,
        ),
      );
      await _pump(tester, call);
      expect(find.text('Asha'), findsOneWidget);
      expect(find.text('End-to-end encrypted'), findsOneWidget);
      expect(find.text('Good connection'), findsOneWidget);
      expect(find.textContaining(RegExp(r'^01:0\d$')), findsOneWidget);
      expect(find.text('Mute'), findsOneWidget);
      expect(find.text('Speaker off'), findsOneWidget);
      expect(find.text('Hang up'), findsOneWidget);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await _unmount(tester);
    });

    testWidgets('a call to an older device says it is not encrypted', (
      tester,
    ) async {
      final call = _inCall(
        media: const CallMediaStatus(
          link: CallLink.connected,
          encrypted: false,
        ),
      );
      await _pump(tester, call);
      expect(find.textContaining('Not encrypted'), findsOneWidget);
      expect(find.text('End-to-end encrypted'), findsNothing);
      await _unmount(tester);
    });

    testWidgets('failed audio explains why and keeps hang up', (tester) async {
      final call = _inCall(
        media: const CallMediaStatus(
          link: CallLink.failed,
          encrypted: true,
          error: 'Microphone access is turned off for AirChat',
        ),
      );
      await _pump(tester, call);
      expect(find.text('No audio'), findsOneWidget);
      expect(
        find.text('Microphone access is turned off for AirChat'),
        findsOneWidget,
      );
      expect(find.text('Hang up'), findsOneWidget);
      final control = await _pump(tester, call);
      await tester.tap(find.bySemanticsLabel('Hang up'));
      await tester.pump();
      expect(control.log, ['hang up peer-1']);
      await _unmount(tester);
    });

    testWidgets('mute and speaker go through the call state', (tester) async {
      final call = _inCall(
        media: const CallMediaStatus(link: CallLink.connected, encrypted: true),
      );
      await _pump(tester, call);
      await tester.tap(find.bySemanticsLabel('Mute'));
      await tester.pump();
      expect(call.isMuted, isTrue);
      expect(find.text('Unmute'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Speaker off'));
      await tester.pump();
      expect(call.isSpeaker, isTrue);
      expect(find.text('Speaker on'), findsOneWidget);
      await _unmount(tester);
    });

    testWidgets('no speaker button where there is no earpiece', (tester) async {
      await _pump(tester, _inCall(), showSpeaker: false);
      expect(find.text('Speaker off'), findsNothing);
      expect(find.text('Mute'), findsOneWidget);
      await _unmount(tester);
    });

    // The in-call banner shows while the call screen isn't open; it's the
    // way back to the call.
    testWidgets('leaving with the system Back keeps a way back to the call', (
      tester,
    ) async {
      final call = _inCall();
      await _pumpAsPage(tester, call);
      final dynamic app = tester.state(find.byType(WidgetsApp));
      // ignore: avoid_dynamic_calls
      await app.didPopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(CallScreen), findsNothing);
      expect(call.isCallingScreenOpen, isFalse);
      expect(call.callState, CallState.inCall);
      await _unmount(tester);
    });

    testWidgets('Minimise does the same', (tester) async {
      final call = _inCall();
      await _pumpAsPage(tester, call);
      await tester.tap(find.byTooltip('Minimise'));
      await tester.pumpAndSettle();
      expect(find.byType(CallScreen), findsNothing);
      expect(call.isCallingScreenOpen, isFalse);
      await _unmount(tester);
    });

    testWidgets('a ringing call offers accept and decline only', (
      tester,
    ) async {
      final call = _inCall()..callState = CallState.ringing;
      await _pump(tester, call);
      expect(find.text('Incoming call'), findsOneWidget);
      expect(find.text('Accept'), findsOneWidget);
      expect(find.text('Decline'), findsOneWidget);
      expect(find.text('Mute'), findsNothing);
      await _unmount(tester);
    });
  });

  group('video calls', () {
    CallStateProvider videoCall(CallMediaStatus media) => _inCall(media: media)
      ..isVideo = true
      ..isSpeaker = true;

    const connected = CallMediaStatus(
      link: CallLink.connected,
      encrypted: true,
      video: true,
      localCamera: true,
      cameraAvailable: true,
      remoteCamera: true,
    );

    testWidgets('camera controls, and the avatar while the other camera '
        'is off', (tester) async {
      await _pump(tester, videoCall(connected.copyWith(remoteCamera: false)));
      expect(find.text('Asha turned their camera off'), findsOneWidget);
      expect(find.byType(CallVideoView), findsNothing);
      expect(find.byTooltip('Mute'), findsOneWidget);
      expect(find.byTooltip('Turn camera off'), findsOneWidget);
      expect(find.byTooltip('Switch camera'), findsOneWidget);
      expect(find.byTooltip('Speaker on'), findsOneWidget);
      expect(find.byTooltip('Hang up'), findsOneWidget);
      expect(find.bySemanticsLabel('End-to-end encrypted'), findsOneWidget);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await _unmount(tester);
    });

    testWidgets('small buttons in one row; the self view stays above them', (
      tester,
    ) async {
      await _pump(tester, videoCall(connected));
      final labels = [
        'Mute',
        'Turn camera off',
        'Switch camera',
        'Speaker on',
        'Hang up',
      ];
      final rects = [
        for (final l in labels)
          tester.getRect(
            find
                .ancestor(
                  of: find.byTooltip(l),
                  matching: find.byType(SizedBox),
                )
                .first,
          ),
      ];
      for (final r in rects) {
        expect(r.height, 48, reason: 'compact buttons');
        expect(r.center.dy, rects.first.center.dy, reason: 'one row');
      }
      // No labels under the buttons: they are tooltips now.
      expect(find.text('Hang up'), findsNothing);

      // Where the stage keeps the tile while the buttons show: its bottom
      // edge is above the bar (the buttons plus the bar's padding).
      final stage = tester.widget<VideoCallStage>(find.byType(VideoCallStage));
      final height = tester.getSize(find.byType(VideoCallStage)).height;
      final tileBottom = height - stage.insets.bottom;
      expect(tileBottom, lessThanOrEqualTo(rects.first.top - Spacing.s));
      await _unmount(tester);
    });

    testWidgets('camera off: turn it on, no switching', (tester) async {
      await _pump(tester, videoCall(connected.copyWith(localCamera: false)));
      expect(find.byTooltip('Turn camera on'), findsOneWidget);
      expect(find.byTooltip('Switch camera'), findsNothing);
      await _unmount(tester);
    });

    testWidgets('answered without a camera: no camera buttons', (tester) async {
      await _pump(
        tester,
        videoCall(
          connected.copyWith(localCamera: false, cameraAvailable: false),
        ),
      );
      expect(find.byTooltip('Turn camera off'), findsNothing);
      expect(find.byTooltip('Turn camera on'), findsNothing);
      expect(find.byTooltip('Switch camera'), findsNothing);
      expect(find.byTooltip('Mute'), findsOneWidget);
      await _unmount(tester);
    });

    testWidgets('a video call allows picture-in-picture while on screen, '
        'with a button for it', (tester) async {
      final pip = _FakePip();
      await _pump(tester, videoCall(connected), pip: pip);
      expect(pip.allowed, [true]);
      await tester.tap(find.byTooltip('Picture in picture'));
      expect(pip.entered, 1);
      await _unmount(tester);
      // Leaving the screen stops it.
      expect(pip.allowed, [true, false]);
    });

    testWidgets('voice calls never use picture-in-picture', (tester) async {
      final pip = _FakePip();
      await _pump(tester, _inCall(), pip: pip);
      expect(pip.allowed, isEmpty);
      expect(find.byTooltip('Picture in picture'), findsNothing);
      await _unmount(tester);
    });

    testWidgets('in picture-in-picture only the picture shows', (tester) async {
      await _pump(
        tester,
        videoCall(connected.copyWith(remoteCamera: false)),
        pip: _FakePip(isActive: true),
      );
      expect(find.byTooltip('Hang up'), findsNothing);
      expect(find.byTooltip('Minimise'), findsNothing);
      expect(find.text('Asha turned their camera off'), findsOneWidget);
      await _unmount(tester);
    });

    testWidgets('an incoming video call can be answered with voice only', (
      tester,
    ) async {
      final call = _inCall()
        ..isVideo = true
        ..callState = CallState.ringing;
      await _pump(tester, call);
      expect(find.text('Incoming video call'), findsOneWidget);
      expect(find.text('Voice only'), findsOneWidget);
      expect(find.text('Accept'), findsOneWidget);
      expect(find.text('Decline'), findsOneWidget);
      final control = await _pump(tester, call);
      await tester.tap(find.bySemanticsLabel('Voice only'));
      await tester.pump();
      expect(control.log, ['accept peer-1 camera=false']);
      await _unmount(tester);
    });
  });
}
