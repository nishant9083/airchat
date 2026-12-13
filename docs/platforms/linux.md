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

## Runtime notes

- Files are saved to `~/airchat`.
- If a firewall such as `ufw` is active, allow the [ports](README.md#ports-used),
  for example `sudo ufw allow 40401/udp && sudo ufw allow 40402/tcp`.
- Notifications use the desktop's notification service over D-Bus.
- mDNS discovery talks to the **Avahi** daemon over D-Bus. It runs on most
  desktops; if it doesn't (`systemctl status avahi-daemon`), UDP broadcast
  discovery still works. See [discovery](../transport/discovery.md).

## Planned (M5)

Flatpak and AppImage packages.
