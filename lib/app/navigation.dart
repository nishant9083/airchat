import 'package:material_ui/material_ui.dart';

/// Root navigator key, used by services that must show UI without a
/// [BuildContext] (call overlay, incoming-call handling).
///
/// M2 replaces this with `go_router`; keep new usages to a minimum.
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

abstract final class Routes {
  static const String home = '/';
  static const String settings = '/settings';
}
