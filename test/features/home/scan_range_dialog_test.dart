import 'dart:async';

import 'package:airchat/app/theme/app_theme.dart';
import 'package:airchat/features/home/widgets/scan_range_dialog.dart';
import 'package:airchat/transport/connection_service.dart';
import 'package:airchat/transport/lan/discovery/peer_directory.dart';
import 'package:airchat/transport/lan/lan_connection_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../transport/connection_service_test.dart' show FakeAudio;

void main() {
  late LanConnectionService lan;
  late ConnectionService connection;

  setUp(() {
    lan = LanConnectionService()
      ..userId = 'me'
      ..probeAvailable = (() => true)
      ..probeGap = Duration.zero
      ..probeReplyWait = Duration.zero
      ..listAddresses = (() async => const []);
    lan.sendProbe = (address) {
      if (address.address == '10.20.1.7') {
        scheduleMicrotask(
          () => lan.debugSighting(
            const PeerSighting(
              userId: 'bob',
              name: 'Bob',
              host: '10.20.1.7',
              port: 40402,
              source: SightingSource.probe,
            ),
          ),
        );
      }
      return true;
    };
    connection = ConnectionService(lan, audio: FakeAudio());
  });

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [connectionServiceProvider.overrideWithValue(connection)],
        child: MaterialApp(
          theme: AirChatTheme.light(),
          home: const Scaffold(body: ScanRangeDialog()),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('a bad range says what is wrong', (tester) async {
    await pump(tester);
    await tester.enterText(find.byType(TextField), '10.0.0.0/8');
    await tester.tap(find.text('Scan'));
    await tester.pump();
    expect(find.textContaining('too large'), findsOneWidget);
  });

  testWidgets('scanning lists the devices that answered', (tester) async {
    await pump(tester);
    await tester.enterText(find.byType(TextField), '10.20.1');
    await tester.runAsync(() async {
      await tester.tap(find.text('Scan'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    expect(find.text('Done. Found 1 device.'), findsOneWidget);
    expect(find.text('Bob'), findsOneWidget);
    expect(find.text('Connect'), findsOneWidget);
    // Let the directory's expiry timer go.
    await tester.runAsync(lan.stopDiscovery);
  });
}
