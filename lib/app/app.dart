import 'package:airchat/app/navigation.dart';
import 'package:airchat/app/providers/connection_state_provider.dart';
import 'package:airchat/app/providers/theme_provider.dart';
import 'package:airchat/app/theme/app_theme.dart';
import 'package:airchat/features/calls/call_event_listener.dart';
import 'package:airchat/features/calls/call_state_provider.dart';
import 'package:airchat/features/calls/widgets/call_overlay_widget.dart';
import 'package:airchat/features/home/home_screen.dart';
import 'package:airchat/features/settings/settings_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Top of the widget tree: registers app-wide state, then builds [AirChatApp].
class AirChatRoot extends StatelessWidget {
  const AirChatRoot({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => ConnectionStateProvider()),
        ChangeNotifierProvider(create: (_) => CallStateProvider()),
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
      ],
      child: const CallEventListener(child: AirChatApp()),
    );
  }
}

class AirChatApp extends StatelessWidget {
  const AirChatApp({super.key});

  @override
  Widget build(BuildContext context) {
    final themeMode = context.select<ThemeProvider, ThemeMode>(
      (p) => p.themeMode,
    );
    return MaterialApp(
      title: 'AirChat',
      theme: AirChatTheme.lightTheme,
      darkTheme: AirChatTheme.darkTheme,
      themeMode: themeMode,
      debugShowCheckedModeBanner: false,
      navigatorKey: navigatorKey,
      initialRoute: Routes.home,
      routes: {
        Routes.home: (_) => const HomeScreen(),
        Routes.settings: (_) => const SettingsScreen(),
      },
      builder: (context, child) => _CallBannerHost(child: child),
    );
  }
}

/// Shows the in-call banner above every route while a call is active and the
/// full calling screen is not open.
class _CallBannerHost extends StatelessWidget {
  const _CallBannerHost({required this.child});

  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final showBanner = context.select<CallStateProvider, bool>(
      (c) =>
          !c.isCallingScreenOpen &&
          c.callState != CallState.idle &&
          c.callState != CallState.ended,
    );
    return Column(
      children: [
        if (showBanner) CallOverlayWidget(navigatorKey: navigatorKey),
        Expanded(child: child ?? const SizedBox.shrink()),
      ],
    );
  }
}
