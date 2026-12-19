import 'package:airchat/features/home/open_chat_requests.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a request is taken once and notifies listeners', () {
    final requests = OpenChatRequests();
    var notified = 0;
    requests.addListener(() => notified++);

    expect(requests.take(), isNull);
    requests.open('bob');
    expect(notified, 1);
    expect(requests.take(), 'bob');
    expect(requests.take(), isNull);
  });

  test('the latest request wins', () {
    final requests = OpenChatRequests()
      ..open('bob')
      ..open('carol');
    expect(requests.take(), 'carol');
  });
}
