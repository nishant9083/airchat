# AirChat

AirChat is a private, offline chat app built with Flutter. Devices on the
same Wi-Fi or hotspot find each other automatically and talk directly: no
internet, no accounts, no server. Messages and files are end-to-end
encrypted.

<p align="center">
  <img src="images/device_1.jpg" alt="AirChat on a phone" width="320" style="display:inline-block; margin-right: 12px;"/>
  <img src="images/device_2.jpeg" alt="AirChat chat screen" width="320" style="display:inline-block;"/>
</p>

## Features

- **Automatic discovery** of AirChat devices on the local network
- **Encrypted chat**: X25519 key exchange and AES-256-GCM, with separate
  keys per connection, signed with each device's identity key; compare a
  security code to verify a contact
- **Reliable delivery**: messages sent while the other device is away are
  queued and go out when it is back, with delivered and read ticks
- **Media and files**: photos, videos, voice notes and any file, with
  transfer progress
- **Voice calls** over the local network (prototype; see the
  [known limits](docs/transport/calls.md))
- **Works offline**: everything is stored on your device
- **Light and dark themes**
- **Runs on** Android, iOS, macOS, Windows and Linux

What is and isn't protected is described honestly in the
[threat model](docs/security/threat-model.md).

## Install

Download from the repository's **Releases** page:

| Platform | File | Notes |
|---|---|---|
| Android | `AirChat-<version>-android-arm64-v8a.apk` | Almost every phone. Allow installing from your browser or file manager when asked |
| Windows | `…-windows-x64.zip` (unzip, run `airchat.exe`) or `.msix` | The MSIX installs only once it's signed; SmartScreen may warn about the zip |
| Linux | `…-x86_64.AppImage` (`chmod +x`, run) or `.tar.gz` | Needs GTK 3, libmpv, libsecret |
| macOS | `…-macos.dmg` | Unsigned for now: right-click → Open, or allow it in *Privacy & Security* |

`SHA256SUMS.txt` lists each file's checksum. There's no iOS build to
download: that needs an Apple developer account.

## Build from source

Requires **Flutter 3.50.3** (stable).

```sh
git clone https://github.com/nishant9083/airchat.git
cd airchat
flutter pub get
flutter run
```

Run it on two devices on the same network, set a display name on each, and
they will see each other. Platform notes (firewall prompts, iOS limits) are
in [docs/platforms](docs/platforms/README.md).

## Documentation

Everything about how AirChat works and how to work on it is in
[`docs/`](docs/README.md):

- [Architecture](docs/architecture/overview.md) and
  [project structure](docs/architecture/project-structure.md)
- [Networking](docs/transport/overview.md) and the
  [wire protocol](docs/transport/protocol.md)
- [Encryption](docs/security/encryption.md)
- [Platform notes](docs/platforms/README.md)

## Tech stack

| Area | Technology |
|---|---|
| UI | Flutter, `material_ui` |
| State | Riverpod |
| Networking | `dart:io`: UDP broadcast discovery, TCP messaging |
| Encryption | `cryptography`: X25519, HKDF-SHA256, AES-256-GCM; `webcrypto` (BoringSSL) for file chunks |
| Storage | SQLite via Drift (chat history), `hive_ce` (settings) |
| Media | `media_kit`, `just_audio`, `record` |

## Contributing

1. Read the [architecture overview](docs/architecture/overview.md).
2. Create a branch, make your change, and add or update tests and docs.
3. Make sure `flutter analyze`, `dart format` and `flutter test` pass (CI
   runs the same checks).
4. Open a pull request.

## License

MIT. See [LICENSE](LICENSE).

## History

AirChat started as a college project using Android's Nearby Connections API
(the `main` branch). It then moved to plain LAN networking so it could run on
every platform. See [CHANGELOG.md](CHANGELOG.md).
