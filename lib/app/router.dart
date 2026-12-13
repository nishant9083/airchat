import 'package:airchat/features/calls/call_peer.dart';
import 'package:airchat/features/calls/calling_screen.dart';
import 'package:airchat/features/chat/chat_screen.dart';
import 'package:airchat/features/chat/gallery/chat_gallery_page.dart';
import 'package:airchat/features/home/home_screen.dart';
import 'package:airchat/features/qr/contact_code.dart';
import 'package:airchat/features/qr/scan_page.dart';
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

  /// `/chat/<peerId>`: one conversation as a page (windows too narrow to
  /// show it beside the chat list).
  static const chat = '/chat/:peerId';

  /// `/call/<peerId>?name=<display name>`: the full calling screen.
  static const call = '/call/:peerId';

  /// `/gallery/<peerId>`: photos, videos, files and voice notes of a chat.
  static const gallery = '/gallery/:peerId';

  /// The camera, scanning another device's QR code. Pops with a
  /// [ContactCode].
  static const scan = '/scan';

  /// Full-screen images or videos; needs [MediaViewerArgs] as `extra`.
  static const media = '/media';

  static String chatOf(String peerId) => '/chat/${Uri.encodeComponent(peerId)}';

  static String galleryOf(String peerId) =>
      '/gallery/${Uri.encodeComponent(peerId)}';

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

/// Builds the router. Kept separate from [routerProvider] so tests can
/// create one with another initial location.
GoRouter createRouter({String initialLocation = AppRoutes.home}) => GoRouter(
  initialLocation: initialLocation,
  routes: [
    GoRoute(path: AppRoutes.home, builder: (_, _) => const HomeScreen()),
    GoRoute(
      path: AppRoutes.settings,
      builder: (_, _) => const SettingsScreen(),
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
      path: AppRoutes.gallery,
      builder: (_, state) =>
          ChatGalleryPage(peerId: state.pathParameters['peerId']!),
    ),
    GoRoute(path: AppRoutes.scan, builder: (_, _) => const ScanCodePage()),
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

  /// Everything shared in the chat with [peerId].
  Future<void> openGallery(String peerId) => push(AppRoutes.galleryOf(peerId));

  /// Opens the scanner; completes with the code scanned, or null.
  Future<ContactCode?> scanCode() => push<ContactCode>(AppRoutes.scan);

  Future<void> openMedia(MediaViewerArgs args) =>
      push(AppRoutes.media, extra: args);
}
