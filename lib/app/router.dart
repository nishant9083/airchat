import 'dart:io';

import 'package:airchat/features/calls/call_peer.dart';
import 'package:airchat/features/calls/calling_screen.dart';
import 'package:airchat/features/chat/chat_screen.dart';
import 'package:airchat/features/home/home_screen.dart';
import 'package:airchat/features/settings/desktop_settings.dart';
import 'package:airchat/features/settings/settings_screen.dart';
import 'package:airchat/shared/media/image_viewer.dart';
import 'package:airchat/shared/media/video_viewer.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// The app's pages. See `docs/architecture/navigation.md`.
abstract final class AppRoutes {
  static const home = '/';
  static const settings = '/settings';

  /// `/chat/<peerId>`: one conversation (phones; desktop shows chats in a
  /// pane of the home screen).
  static const chat = '/chat/:peerId';

  /// `/call/<peerId>?name=<display name>`: the full calling screen.
  static const call = '/call/:peerId';

  /// Full-screen images or videos; needs [MediaViewerArgs] as `extra`.
  static const media = '/media';

  static String chatOf(String peerId) => '/chat/${Uri.encodeComponent(peerId)}';

  static String callOf(CallPeer peer) => Uri(
    path: '/call/${Uri.encodeComponent(peer.id)}',
    queryParameters: {'name': peer.name},
  ).toString();
}

/// What the media viewer shows.
class MediaViewerArgs {
  const MediaViewerArgs({
    required this.paths,
    this.initialIndex = 0,
    this.video = false,
  });

  final List<String> paths;
  final int initialIndex;
  final bool video;
}

bool get _isDesktop =>
    Platform.isWindows || Platform.isLinux || Platform.isMacOS;

/// Builds the router. Kept separate from [routerProvider] so tests can
/// create one with another initial location.
GoRouter createRouter({String initialLocation = AppRoutes.home}) => GoRouter(
  initialLocation: initialLocation,
  routes: [
    GoRoute(path: AppRoutes.home, builder: (_, _) => const HomeScreen()),
    GoRoute(
      path: AppRoutes.settings,
      builder: (_, _) =>
          _isDesktop ? const DesktopSettingsPage() : const SettingsScreen(),
    ),
    GoRoute(
      path: AppRoutes.chat,
      builder: (_, state) =>
          ChatScreen(peerId: state.pathParameters['peerId']!),
    ),
    GoRoute(
      path: AppRoutes.call,
      builder: (_, state) {
        final id = state.pathParameters['peerId']!;
        return CallScreen(
          user: CallPeer(id: id, name: state.uri.queryParameters['name'] ?? id),
        );
      },
    ),
    GoRoute(
      path: AppRoutes.media,
      redirect: (_, state) =>
          state.extra is MediaViewerArgs ? null : AppRoutes.home,
      builder: (_, state) {
        final args = state.extra! as MediaViewerArgs;
        return args.video
            ? VideoViewer(
                filePaths: args.paths,
                initialIndex: args.initialIndex,
              )
            : FullScreenImageViewer(
                filePaths: args.paths,
                initialIndex: args.initialIndex,
              );
      },
    ),
  ],
);

/// The app's router. Also reachable outside the page tree (the in-call
/// banner sits above the navigator), so code there can navigate without a
/// global navigator key.
final routerProvider = Provider<GoRouter>((ref) {
  final router = createRouter();
  ref.onDispose(router.dispose);
  return router;
});

/// Typed navigation for screens.
extension AppNavigation on BuildContext {
  Future<void> openChat(String peerId) => push(AppRoutes.chatOf(peerId));

  Future<void> openCall(CallPeer peer) => push(AppRoutes.callOf(peer));

  Future<void> openSettings() => push(AppRoutes.settings);

  Future<void> openMedia(MediaViewerArgs args) =>
      push(AppRoutes.media, extra: args);
}
