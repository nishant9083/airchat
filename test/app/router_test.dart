import 'package:airchat/app/router.dart';
import 'package:airchat/features/calls/call_peer.dart';
import 'package:flutter_test/flutter_test.dart';

/// Route paths and how they are parsed. See docs/architecture/navigation.md.
void main() {
  final router = createRouter();
  tearDownAll(router.dispose);

  Map<String, String> paramsOf(String location) =>
      router.configuration.findMatch(Uri.parse(location)).pathParameters;

  test('chat paths carry the peer id, even with unusual characters', () {
    const id = 'peer/with spaces?#';
    final location = AppRoutes.chatOf(id);
    expect(location, startsWith('/chat/'));
    expect(paramsOf(location)['peerId'], id);
  });

  test('call paths carry the peer id and display name', () {
    final location = AppRoutes.callOf(
      const CallPeer(id: 'abc-123', name: 'Ana & Bo'),
    );
    final uri = Uri.parse(location);
    expect(paramsOf(location)['peerId'], 'abc-123');
    expect(uri.queryParameters['name'], 'Ana & Bo');
  });

  test('every page path resolves to a route', () {
    for (final location in [
      AppRoutes.home,
      AppRoutes.settings,
      AppRoutes.chatOf('x'),
      AppRoutes.callOf(const CallPeer(id: 'x', name: 'X')),
      AppRoutes.media,
      AppRoutes.welcome,
      AppRoutes.troubleshoot,
      AppRoutes.galleryOf('x'),
    ]) {
      expect(
        router.configuration.findMatch(Uri.parse(location)).isNotEmpty,
        isTrue,
        reason: location,
      );
    }
  });

  test('the welcome flow is forced until a name is saved', () {
    expect(welcomeRedirect(AppRoutes.settings, due: true), AppRoutes.welcome);
    expect(welcomeRedirect(AppRoutes.welcome, due: true), isNull);
    expect(welcomeRedirect(AppRoutes.welcome, due: false), AppRoutes.home);
    expect(welcomeRedirect(AppRoutes.settings, due: false), isNull);
  });
}
