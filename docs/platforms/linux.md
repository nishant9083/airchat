# Linux

## Build dependencies (Debian/Ubuntu)

```sh
sudo apt-get install clang cmake ninja-build pkg-config \
  libgtk-3-dev liblzma-dev libstdc++-12-dev libmpv-dev mpv
```

`libmpv` is required at build and run time by `media_kit`, which plays audio
and video.

## Runtime notes

- Files are saved to `~/airchat`.
- If a firewall such as `ufw` is active, allow the [ports](README.md#ports-used),
  for example `sudo ufw allow 40401/udp && sudo ufw allow 40402/tcp`.
- Notifications use the desktop's notification service over D-Bus.

## Planned (M5)

Flatpak and AppImage packages.
