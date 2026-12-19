# Branding: logo, icons and launch screens

One drawing, one blue. The logo is a white speech bubble with wifi arcs on
**brand blue `#005CAE`** (`Brand.blue`). It's drawn in code by
`AirChatLogoPainter` (`lib/shared/widgets/airchat_logo.dart`); every icon
and launch image is rendered from that painter, so all platforms match and
the art can be changed in one place.

The app's own colour scheme has its own seed (see
[design system](design-system.md)); the brand blue is for the logo, icons
and launch screens.

## Styles

| `LogoStyle` | Looks like | Used for |
|---|---|---|
| `square` | Blue to the edges, white bubble | iOS app icon, Android icon before 8.0 (the platform rounds it) |
| `tile` | Blue rounded square with margins (macOS grid: 824 of 1024, radius 185), optional soft shadow | macOS icon, Windows `.ico`, tray, MSIX and Linux icon, in the app |
| `mark` | White bubble, blue wifi, transparent around | Android adaptive foreground, launch screens |
| `silhouette` | White bubble with the wifi cut out | Android themed icon (13+), notification icons |

In the app: `AirChatLogo` (the tile) on the first welcome step and in
*Settings → About AirChat*.

## Where each image goes

| Platform | Icon | Launch |
|---|---|---|
| Android | Adaptive icon: blue background, `mark` foreground (kept inside the 66% safe zone), `silhouette` for themed icons; `square` for Android 7 and older | Blue with the white mark (128 dp); Android 12+ uses the system splash with the mark in its circle. Same in dark mode |
| iOS | `square`, all sizes, no alpha | Blue with the white mark, light and dark |
| macOS | `tile` with shadow, all sizes | none (desktop) |
| Windows | `.ico` with 16–256 px (`app_icon.ico`; `tray.ico` 16–64 px). Small sizes enlarge the mark | none |
| Linux | `assets/icon/icon.png` (tile) in the AppImage and `.desktop` | none |
| Notifications | Android: `ic_stat_airchat` white silhouette, tinted blue; Windows: `assets/icon/icon.png` | |

## Files

| Path | What |
|---|---|
| `lib/shared/widgets/airchat_logo.dart` | `Brand`, `AirChatLogoPainter`, `AirChatLogo` |
| `tool/brand/generate_brand_test.dart` | Renders every image below |
| `branding/` | Build-time sources, not bundled: `app_icon.png`, `app_icon_macos.png`, `adaptive_foreground.png`, `adaptive_monochrome.png`, `splash.png` (512 px, shown at 128 dp), `splash_android12.png` (1152 px, mark inside the middle 768 px circle) |
| `assets/icon/icon.png`, `assets/icon/tray.ico` | Bundled: tray and Windows notifications |
| `windows/runner/resources/app_icon.ico` | The Windows app icon |
| `android/app/src/main/res/drawable-*/ic_stat_airchat.png` | Android notification icon (24 dp) |
| `flutter_launcher_icons.yaml`, `flutter_native_splash.yaml` | Generator settings |

## Changing the logo

1. Change `AirChatLogoPainter` (or `Brand.blue`).
2. `flutter test tool/brand/generate_brand_test.dart` (from the project
   root) rewrites everything in the table above. Add
   `--dart-define=PREVIEW=<folder>` to write into a folder instead, to look
   first.
3. `dart run flutter_launcher_icons` and
   `dart run flutter_native_splash:create` regenerate the Android, iOS and
   macOS icons and launch screens from `branding/`. If you change the blue,
   change it in both YAML files too.
4. On Android the new icon and launch screen need a full rebuild
   (`flutter run`, not a hot restart).

`tool/` isn't under `test/`, so CI's `flutter test` never runs the
generator.

## Tests

`test/shared/widgets/airchat_logo_test.dart` renders each style and checks
pixels: blue to the edges for `square`, transparent corners for `tile`, the
wifi cut out of the `silhouette`, the label for screen readers.
