import 'dart:async';

import 'package:airchat/features/chat/typing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('TypingSender', () {
    late List<bool> sent;
    late DateTime now;
    late TypingSender sender;

    setUp(() {
      sent = [];
      now = DateTime(2026);
      sender = TypingSender(
        send: (t) async => sent.add(t),
        refresh: const Duration(seconds: 3),
        idle: const Duration(milliseconds: 50),
        now: () => now,
      );
    });

    tearDown(() => sender.stop());

    test('typing once, refreshed at most every 3 s', () {
      sender
        ..onTextChanged('h')
        ..onTextChanged('he')
        ..onTextChanged('hel');
      expect(sent, [true]);
      now = now.add(const Duration(seconds: 3));
      sender.onTextChanged('hell');
      expect(sent, [true, true]);
    });

    test('clearing the text or sending stops it, once', () {
      sender
        ..onTextChanged('hi')
        ..onTextChanged('');
      expect(sent, [true, false]);
      sender.stop();
      expect(sent, [true, false]);
      // Whitespace only counts as empty.
      sender.onTextChanged('   ');
      expect(sent, [true, false]);
    });

    test('stops by itself after a pause', () async {
      sender.onTextChanged('hi');
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(sent, [true, false]);
    });

    test('a failing send is not an error', () {
      final failing = TypingSender(send: (_) async => throw StateError('x'));
      failing.onTextChanged('hi');
      failing.stop();
    });
  });

  group('typingOf', () {
    late StreamController<Map<String, dynamic>> events;

    setUp(() => events = StreamController<Map<String, dynamic>>.broadcast());
    tearDown(() => events.close());

    Future<void> settle() => Future<void>.delayed(Duration.zero);

    test('follows typing messages from that peer only', () async {
      final seen = <bool>[];
      final sub = typingOf(events.stream, 'bob').listen(seen.add);
      addTearDown(sub.cancel);
      await settle();
      events
        ..add({'type': 'typing', 'from': 'carol', 'typing': true})
        ..add({'type': 'typing', 'from': 'bob', 'typing': true});
      await settle();
      expect(seen, [false, true]);
      events.add({'type': 'typing', 'from': 'bob', 'typing': false});
      await settle();
      expect(seen, [false, true, false]);
    });

    test('a message from them ends it', () async {
      final seen = <bool>[];
      final sub = typingOf(events.stream, 'bob').listen(seen.add);
      addTearDown(sub.cancel);
      await settle();
      events
        ..add({'type': 'typing', 'from': 'bob', 'typing': true})
        ..add({'type': 'message', 'from': 'bob', 'message': 'hi'});
      await settle();
      expect(seen, [false, true, false]);
    });

    test('expires without a refresh, and ignores malformed values', () async {
      final seen = <bool>[];
      final sub = typingOf(
        events.stream,
        'bob',
        expiry: const Duration(milliseconds: 40),
      ).listen(seen.add);
      addTearDown(sub.cancel);
      await settle();
      events
        ..add({'type': 'typing', 'from': 'bob', 'typing': 'yes'})
        ..add({'type': 'typing', 'from': 'bob', 'typing': true});
      await settle();
      expect(seen, [false, true]);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(seen, [false, true, false]);
    });
  });
}
