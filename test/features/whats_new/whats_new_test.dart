import 'package:airchat/features/whats_new/whats_new.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _log = '''
## 2.0.0: New

### Added
- Video calls

## 1.1.0

- old
''';

WhatsNew _source({
  required String version,
  String? seen,
  List<String>? marked,
}) {
  var lastSeen = seen;
  return WhatsNew(
    version: () async => version,
    changelog: () async => _log,
    lastSeen: () => lastSeen,
    markSeen: (v) async {
      lastSeen = v;
      marked?.add(v);
    },
  );
}

void main() {
  test('an update shows the new notes once', () async {
    final marked = <String>[];
    final s = _source(version: '2.0.0', seen: '1.1.0', marked: marked);
    expect((await s.pending())!.version, '2.0.0');
    expect(await s.pending(), isNull);
    expect(marked, ['2.0.0']);
  });

  test('an update from 1.x (nothing stored) shows the notes', () async {
    expect(await _source(version: '2.0.0').pending(), isNotNull);
  });

  test('the same version shows nothing', () async {
    expect(await _source(version: '2.0.0', seen: '2.0.0').pending(), isNull);
  });

  test(
    'a version without notes shows nothing, and does not ask again',
    () async {
      final marked = <String>[];
      final s = _source(version: '2.0.1', seen: '2.0.0', marked: marked);
      expect(await s.pending(), isNull);
      expect(marked, ['2.0.1']);
    },
  );

  testWidgets('the dialog shows the notes; failures show nothing', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Column(
            children: [
              TextButton(
                onPressed: () => maybeShowWhatsNew(
                  context,
                  source: _source(version: '2.0.0', seen: '1.1.0'),
                ),
                child: const Text('update'),
              ),
              TextButton(
                onPressed: () => maybeShowWhatsNew(
                  context,
                  source: WhatsNew(
                    version: () async => throw StateError('no plugin'),
                    changelog: () async => _log,
                    lastSeen: () => null,
                    markSeen: (_) async {},
                  ),
                ),
                child: const Text('broken'),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.text('broken'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);

    await tester.tap(find.text('update'));
    await tester.pumpAndSettle();
    expect(find.text("What's new in 2.0.0"), findsOneWidget);
    expect(find.text('Added'), findsOneWidget);
    expect(find.text('Video calls'), findsOneWidget);
    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });
}
