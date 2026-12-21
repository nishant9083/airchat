import 'package:airchat/core/storage/hive_boxes.dart';
import 'package:airchat/features/calls/call_peer.dart';
import 'package:airchat/features/calls/calling_screen.dart';
import 'package:airchat/features/chat/chat_screen.dart';
import 'package:airchat/features/chat/gallery/chat_gallery_page.dart';
import 'package:airchat/features/chat/widgets/contact_info.dart';
import 'package:airchat/features/home/home_screen.dart';
import 'package:airchat/features/home/troubleshoot_page.dart';
import 'package:airchat/features/onboarding/welcome_page.dart';
import 'package:airchat/features/qr/contact_code.dart';
import 'package:airchat/features/qr/scan_page.dart';
import 'package:airchat/features/settings/connection_log_page.dart';
import 'package:airchat/features/settings/settings_screen.dart';
import 'package:airchat/features/share/share_page.dart';
import 'package:airchat/features/share/shared_content.dart';
import 'package:airchat/shared/media/viewer/media_item.dart';
import 'package:airchat/shared/media/viewer/media_viewer.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// The app's pages. See `docs/architecture/navigation.md`.
abstract final class AppRoutes {
  static const home = '/';
  static const settings = '/settings';

  /// `/settings/<section>`: one group of settings as a page (a
  /// [SettingsSection] name).
  static const settingsSection = '/settings/:section';

  static String settingsOf(SettingsSection section) =>
      '/settings/${section.name}';

  /// `/chat/<peerId>`: one conversation as a page (windows too narrow to
  /// show it beside the chat list).
  static const chat = '/chat/:peerId';

  /// `/call/<peerId>?name=<display name>`: the full calling screen.
  static const call = '/call/:peerId';

  /// `/gallery/<peerId>`: photos, videos, files and voice notes of a chat.
  static const gallery = '/gallery/:peerId';

  /// `/contact/<peerId>`: contact info as a page (windows too narrow for
  /// the side panel).
  static const contact = '/contact/:peerId';

  /// First run: what AirChat is, your name, notifications. Every other
  /// route redirects here until a name is saved.
  static const welcome = '/welcome';

  /// Why other devices may not show up, with live checks.
  static const troubleshoot = '/troubleshoot';

  /// This run's connection events (Settings → Connection).
  static const connectionLog = '/connection-log';

  /// The camera, scanning another device's QR code. Pops with a
  /// [ContactCode].
  static const scan = '/scan';

  /// Full-screen images or videos; needs [MediaViewerArgs] as `extra`.
  static const media = '/media';

  /// "Send to…" for something another app shared; needs [SharedContent]
  /// as `extra`.
  static const share = '/share';

  static String chatOf(String peerId) => '/chat/${Uri.encodeComponent(peerId)}';

  static String galleryOf(String peerId) =>
      '/gallery/${Uri.encodeComponent(peerId)}';

  static String contactOf(String peerId) =>
      '/contact/${Uri.encodeComponent(peerId)}';

  static String callOf(CallPeer peer) => Uri(
    path: '/call/${Uri.encodeComponent(peer.id)}',
    queryParameters: {'name': peer.name},
  ).toString();
}

/// What the media viewer shows.
class MediaViewerArgs {
  const MediaViewerArgs({
    required this.items,
    this.initialIndex = 0,
    this.peerId,
  });

  final List<MediaItem> items;
  final int initialIndex;

  /// The chat they come from, for the sender's name.
  final String? peerId;
}

/// Where to send [location]: to the welcome flow while it is [due], away
/// from it once done, otherwise nowhere (null).
String? welcomeRedirect(String location, {required bool due}) {
  final atWelcome = location == AppRoutes.welcome;
  if (due && !atWelcome) return AppRoutes.welcome;
  if (!due && atWelcome) return AppRoutes.home;
  return null;
}

/// Builds the router. Kept separate from [routerProvider] so tests can
/// create one with another initial location.
///
/// [needsWelcome] says whether the first-run flow is still due (no name
/// saved); tests leave it out.
GoRouter createRouter({
  String initialLocation = AppRoutes.home,
  bool Function()? needsWelcome,
}) => GoRouter(
  initialLocation: initialLocation,
  redirect: (_, state) => welcomeRedirect(
    state.matchedLocation,
    due: needsWelcome?.call() ?? false,
  ),
  routes: [
    GoRoute(path: AppRoutes.welcome, builder: (_, _) => const WelcomePage()),
    GoRoute(
      path: AppRoutes.troubleshoot,
      builder: (_, _) => const TroubleshootPage(),
    ),
    GoRoute(path: AppRoutes.home, builder: (_, _) => const HomeScreen()),
    GoRoute(
      path: AppRoutes.connectionLog,
      builder: (_, _) => const ConnectionLogPage(),
    ),
    GoRoute(
      path: AppRoutes.settings,
      builder: (_, _) => const SettingsScreen(),
    ),
    GoRoute(
      path: AppRoutes.settingsSection,
      redirect: (_, state) =>
          SettingsSection.byName(state.pathParameters['section']) == null
          ? AppRoutes.settings
          : null,
      builder: (_, state) => SettingsScreen(
        section: SettingsSection.byName(state.pathParameters['section']),
      ),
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
    GoRoute(
      path: AppRoutes.contact,
      builder: (_, state) =>
          ContactInfoPage(peerId: state.pathParameters['peerId']!),
    ),
    GoRoute(path: AppRoutes.scan, builder: (_, _) => const ScanCodePage()),
    GoRoute(
      path: AppRoutes.share,
      redirect: (_, state) =>
          state.extra is SharedContent ? null : AppRoutes.home,
      builder: (_, state) => SharePage(content: state.extra! as SharedContent),
    ),
    GoRoute(
      path: AppRoutes.media,
      redirect: (_, state) =>
          state.extra is MediaViewerArgs ? null : AppRoutes.home,
      pageBuilder: (_, state) {
        final args = state.extra! as MediaViewerArgs;
        return CustomTransitionPage<void>(
          key: state.pageKey,
          // See-through: dragging a photo to close shows the chat behind.
          opaque: false,
          transitionDuration: const Duration(milliseconds: 250),
          reverseTransitionDuration: const Duration(milliseconds: 220),
          transitionsBuilder: (_, animation, _, child) =>
              FadeTransition(opacity: animation, child: child),
          child: MediaViewer(
            items: args.items,
            initialIndex: args.initialIndex,
            peerId: args.peerId,
          ),
        );
      },
    ),
  ],
);

/// The app's router. Also reachable outside the page tree (the in-call
/// banner sits above the navigator), so code there can navigate without a
/// global navigator key.
final routerProvider = Provider<GoRouter>((ref) {
  final router = createRouter(
    needsWelcome: () =>
        ((HiveBoxes.settingsBox.get(SettingsKeys.displayName) as String?) ?? '')
            .trim()
            .isEmpty,
  );
  ref.onDispose(router.dispose);
  return router;
});

/// Typed navigation for screens.
extension AppNavigation on BuildContext {
  Future<void> openChat(String peerId) => push(AppRoutes.chatOf(peerId));

  Future<void> openCall(CallPeer peer) => push(AppRoutes.callOf(peer));

  /// Settings, or straight to one [section] of it.
  Future<void> openSettings([SettingsSection? section]) => push(
    section == null ? AppRoutes.settings : AppRoutes.settingsOf(section),
  );

  /// The "can't see a device?" helper.
  Future<void> openTroubleshooter() => push(AppRoutes.troubleshoot);

  /// The connection log.
  Future<void> openConnectionLog() => push(AppRoutes.connectionLog);

  /// Everything shared in the chat with [peerId].
  Future<void> openGallery(String peerId) => push(AppRoutes.galleryOf(peerId));

  /// Contact info as a page.
  Future<void> openContactInfo(String peerId) =>
      push(AppRoutes.contactOf(peerId));

  /// Opens the scanner; completes with the code scanned, or null.
  Future<ContactCode?> scanCode() => push<ContactCode>(AppRoutes.scan);

  Future<void> openMedia(MediaViewerArgs args) =>
      push(AppRoutes.media, extra: args);
}
