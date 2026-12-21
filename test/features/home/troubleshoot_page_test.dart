import 'package:airchat/app/providers/connection_state_provider.dart';
import 'package:airchat/features/home/troubleshoot_page.dart';
import 'package:airchat/l10n/l10n.dart';
import 'package:airchat/transport/connection_service.dart';
import 'package:airchat/transport/lan/lan_connection_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../transport/connection_service_test.dart' show FakeAudio;

void main() {
  Future<ConnectionStateProvider> pump(
    WidgetTester tester, {
    required List<String> addresses,
    bool discovering = false,
    TipPlatform platform = TipPlatform.windows,
    ServerStatus server = ServerStatus.stopped,
  }) async {
    // Tall enough for every check and tip without scrolling.
    tester.view
      ..physicalSize = const Size(800, 1600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final lan = LanConnectionService()..tcpPort = 40402;
    lan.serverStatus.value = server;
    final connection = ConnectionService(lan, audio: FakeAudio());
    final state = ConnectionStateProvider(connection)
      ..setDiscovering(discovering);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          connectionServiceProvider.overrideWithValue(connection),
          connectionStateProvider.overrideWith((_) => state),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: TroubleshootPage(
            loadAddresses: () async => addresses,
            platform: platform,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return state;
  }

  testWidgets('no network and discovery off are flagged', (tester) async {
    await pump(tester, addresses: const []);
    expect(find.text('Not connected to a network'), findsOneWidget);
    expect(find.text('Not looking for devices'), findsOneWidget);
    expect(
      find.textContaining('Windows: the network is set to Private'),
      findsOneWidget,
    );
  });

  testWidgets('a healthy device shows its address and what was found', (
    tester,
  ) async {
    await pump(
      tester,
      addresses: const ['192.168.1.20'],
      discovering: true,
      platform: TipPlatform.apple,
    );
    expect(find.text('Connected to a network'), findsOneWidget);
    expect(find.text('This device: 192.168.1.20'), findsOneWidget);
    expect(find.text('Looking for devices'), findsOneWidget);
    expect(find.text('No devices found yet'), findsOneWidget);
    expect(find.textContaining('Local Network access'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Connect by address'), 200);
    expect(find.text('Connect by address'), findsOneWidget);
  });

  testWidgets('meets the accessibility guidelines', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester, addresses: const ['10.0.0.2'], discovering: true);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    handle.dispose();
  });

  testWidgets('says whether other devices can connect to this one', (
    tester,
  ) async {
    await pump(
      tester,
      addresses: const ['192.168.1.20'],
      server: ServerStatus.listening,
    );
    expect(find.text('Other devices can connect to this one'), findsOneWidget);

    await pump(
      tester,
      addresses: const ['192.168.1.20'],
      server: ServerStatus.notResponding,
    );
    expect(
      find.text("Other devices can't connect to this one"),
      findsOneWidget,
    );
    expect(find.textContaining('Close it completely'), findsOneWidget);
  });

  testWidgets('suggests connecting by address across routers', (tester) async {
    await pump(tester, addresses: const ['192.168.1.20']);
    expect(find.textContaining("different routers don't see"), findsOneWidget);
  });
}
