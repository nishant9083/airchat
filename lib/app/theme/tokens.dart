import 'package:material_ui/material_ui.dart';

/// Spacing scale (logical pixels). Use these instead of literal numbers so
/// layouts stay consistent. See docs/architecture/design-system.md.
abstract final class Spacing {
  static const double xxs = 2;
  static const double xs = 4;
  static const double s = 8;
  static const double m = 12;
  static const double l = 16;
  static const double xl = 24;
  static const double xxl = 32;
  static const double xxxl = 48;
}

/// Corner radii.
abstract final class Radii {
  static const double s = 8;
  static const double m = 12;
  static const double l = 16;
  static const double xl = 24;
  static const double full = 999;

  static const BorderRadius smallAll = BorderRadius.all(Radius.circular(s));
  static const BorderRadius mediumAll = BorderRadius.all(Radius.circular(m));
  static const BorderRadius largeAll = BorderRadius.all(Radius.circular(l));
  static const BorderRadius extraLargeAll = BorderRadius.all(
    Radius.circular(xl),
  );
}

// Motion: use the framework's Material 3 `Durations` and `Easing`.
