# Linux

## Build dependencies (Debian/Ubuntu)

```sh
sudo apt-get install clang cmake ninja-build pkg-config \
  libgtk-3-dev liblzma-dev libstdc++-12-dev libmpv-dev mpv \
  libayatana-appindicator3-dev libsecret-1-dev
```

`libmpv` is required at build and run time by `media_kit`, which plays audio
and video. `libayatana-appindicator3` is for the [tray icon](desktop.md#system-tray);
GNOME needs the AppIndicator extension to show it. `libsecret` stores the
[identity key](../security/encryption.md#identity-keys) in the desktop's
keyring (GNOME Keyring, KWallet); without a running keyring the key stays
in the settings file.

The build treats compiler warnings as errors (Flutter's default), except
deprecation warnings: Ubuntu 24.04's `libayatana-appindicator` marks the
function `tray_manager` uses as deprecated, which would otherwise stop the
build. See `APPLY_STANDARD_SETTINGS` in `linux/CMakeLists.txt`.

## Runtime notes

- Files are saved to `~/airchat`.
- If a firewall such as `ufw` is active, allow the [ports](README.md#ports-used),
  for example `sudo ufw allow 40401/udp && sudo ufw allow 40402/tcp`.
- Notifications use the desktop's notification service over D-Bus.
- mDNS discovery talks to the **Avahi** daemon over D-Bus. It runs on most
  desktops; if it doesn't (`systemctl status avahi-daemon`), UDP broadcast
  discovery still works. See [discovery](../transport/discovery.md).

## Packages

CI runs `linux/packaging/build-appimage.sh <version>` after
`flutter build linux --release`:

| File | What |
|---|---|
| `AirChat-<version>-x86_64.AppImage` | One file; `chmod +x` and run |
| `AirChat-<version>-linux-x64.tar.gz` | The bundle as Flutter builds it; run `./airchat` |

The AppDir carries `linux/packaging/com.airchat.app.desktop` and the icon,
so AppImage integrators add a menu entry. The AppImage still needs the
system libraries the app links: GTK 3, `libmpv`, Ayatana AppIndicator (tray)
and `libsecret` (keystore), present on most desktops.

The script was dry-run in WSL against a stand-in bundle and a fake
`appimagetool` (layout, tarball, `AppRun`); the real build runs in CI.

Not done: Flatpak. It needs a manifest with every native dependency
(`libmpv`, WebRTC) built in the sandbox, plus the network and device
permissions; worth doing for Flathub.

## Icons

- **Window** (taskbar, dock, Alt-Tab): the runner sets it at start from
  `data/flutter_assets/assets/icon/icon.png` next to the executable, scaled
  to 256 px (`set_window_icon` in `linux/runner/my_application.cc`).
  Desktops otherwise look for an installed `.desktop` file, and running the
  AppImage or the tarball installs none. GNOME on Wayland ignores window
  icons and only goes by an installed `.desktop` file: integrate the
  AppImage (AppImageLauncher, Gear Lever) to get the icon and a menu entry
  there.
- **Notifications**: `defaultIcon: AssetsLinuxIcon('assets/icon/icon.png')`
  in `NotificationUtil`; the plugin resolves it inside `data/flutter_assets`
  through `/proc/self/exe`, so it works from the AppImage mount too.
- **Tray**: `tray_manager` is given the same PNG.

## App identity

GTK application id `com.airchat.app` (`linux/CMakeLists.txt`), matching
the `.desktop` file's `StartupWMClass` so docks group the window with its
launcher. The id also names the data folder
(`~/.local/share/com.airchat.app`); builds before M5 used the placeholder
`com.example.airchat`, which no release shipped with a database.
