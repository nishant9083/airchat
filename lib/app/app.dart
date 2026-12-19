import 'package:airchat/app/android/keep_alive_host.dart';
import 'package:airchat/app/notification_tap_listener.dart';
import 'package:airchat/app/providers/theme_provider.dart';
import 'package:airchat/app/router.dart';
import 'package:airchat/app/theme/app_theme.dart';
import 'package:airchat/features/calls/call_event_listener.dart';
import 'package:airchat/features/calls/call_state_provider.dart';
import 'package:airchat/features/calls/call_window.dart';
import 'package:airchat/features/calls/widgets/call_overlay_widget.dart';
import 'package:airchat/features/share/share_listener.dart';
import 'package:airchat/l10n/l10n.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Top of the widget tree, inside the app's `ProviderScope`.
class AirChatRoot extends StatelessWidget {
  const AirChatRoot({super.key});

  @override
  Widget build(BuildContext context) => const KeepAliveHost(
    child: CallEventListener(
      child: ShareListener(child: NotificationTapListener(child: AirChatApp())),
    ),
  );
}

class AirChatApp extends ConsumerWidget {
  const AirChatApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appearance = ref.watch(themeModeProvider);
    final accent = ref.watch(systemAccentProvider);
    final seed = appearance.useSystemColors ? accent : null;
    return MaterialApp.router(
      title: 'AirChat',
      theme: AirChatTheme.light(seed: seed),
      darkTheme: AirChatTheme.dark(seed: seed),
      themeMode: appearance.themeMode,
      debugShowCheckedModeBanner: false,
      routerConfig: ref.watch(routerProvider),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => _CallBannerHost(child: child),
    );
  }
}

/// Shows the in-call banner above every route while a call is active and the
/// full calling screen is not open, and the desktop floating call window.
class _CallBannerHost extends ConsumerWidget {
  const _CallBannerHost({required this.child});

  final Widget? child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final showBanner = ref.watch(
      callStateProvider.select(
        (c) =>
            !c.isCallingScreenOpen &&
            c.callState != CallState.idle &&
            c.callState != CallState.ended,
      ),
    );
    return Stack(
      children: [
        Column(
          children: [
            if (showBanner) const CallOverlayWidget(),
            Expanded(child: child ?? const SizedBox.shrink()),
          ],
        ),
        const Positioned.fill(child: CallWindowLayer()),
      ],
    );
  }
}
