import 'package:material_ui/material_ui.dart';

/// Material 3 window size classes, by window width. Layouts switch on these
/// rather than on the platform, so a narrow desktop window gets the phone
/// layout and a tablet gets the wide one. See
/// docs/architecture/design-system.md.
enum WindowSize {
  /// Under 600 dp: phones in portrait. One pane, bottom navigation.
  compact,

  /// 600–839 dp: small tablets, foldables, phones in landscape. One pane,
  /// navigation rail.
  medium,

  /// 840–1199 dp: tablets in landscape, small desktop windows. List and
  /// detail side by side.
  expanded,

  /// 1200 dp and up: desktop. List and detail, with room for a side panel.
  large;

  static WindowSize forWidth(double width) => switch (width) {
    < 600 => compact,
    < 840 => medium,
    < 1200 => expanded,
    _ => large,
  };

  /// Whether a list and its detail fit side by side.
  bool get showsTwoPanes => index >= expanded.index;

  /// Whether navigation is a rail on the side instead of a bottom bar.
  bool get usesRail => index >= medium.index;
}

extension WindowSizeOf on BuildContext {
  /// The window size class of the current window.
  WindowSize get windowSize =>
      WindowSize.forWidth(MediaQuery.sizeOf(this).width);
}
