import 'package:airchat/app/theme/app_theme.dart';
import 'package:airchat/features/calls/call_peer.dart';
import 'package:airchat/features/calls/call_state_provider.dart';
import 'package:airchat/features/calls/calling_screen.dart';
import 'package:airchat/features/calls/widgets/call_media_badges.dart';
import 'package:airchat/transport/calls/call_media.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _peer = CallPeer(id: 'peer-1', name: 'Asha');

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

Future<void> _pump(
  WidgetTester tester,
  CallStateProvider call, {
  bool showSpeaker = true,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [callStateProvider.overrideWith((ref) => call)],
      child: MaterialApp(
        theme: AirChatTheme.light(),
        home: CallScreen(user: _peer, showSpeaker: showSpeaker),
      ),
    ),
  );
  await tester.pump();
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
}
