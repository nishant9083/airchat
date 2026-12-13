import 'package:airchat/features/settings/widgets/battery_optimization_tile.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Widget host(Widget child) => MaterialApp(home: Scaffold(body: child));

  testWidgets('hidden when AirChat is exempt', (tester) async {
    await tester.pumpWidget(
      host(BatteryOptimizationTile(check: () async => true)),
    );
    await tester.pump();
    expect(find.byType(ListTile), findsNothing);
  });

  testWidgets('shown when optimised; tap opens settings; hides after '
      'returning exempt', (tester) async {
    var exempt = false;
    var opened = 0;
    await tester.pumpWidget(
      host(
        BatteryOptimizationTile(
          check: () async => exempt,
          open: () async => opened++,
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Battery optimisation is on'), findsOneWidget);
    await tester.tap(find.byType(ListTile));
    expect(opened, 1);

    exempt = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump();
    expect(find.byType(ListTile), findsNothing);
  });

  testWidgets('a failing check stays hidden', (tester) async {
    await tester.pumpWidget(
      host(BatteryOptimizationTile(check: () async => throw StateError('x'))),
    );
    await tester.pump();
    expect(find.byType(ListTile), findsNothing);
  });
}
