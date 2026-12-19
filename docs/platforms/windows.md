# Windows

## Data locations

| What | Where |
|---|---|
| Chat database (`airchat.sqlite`) and settings (Hive) | `%LOCALAPPDATA%\AirChat` |
| Sent and received files | `%USERPROFILE%\airchat` |

## Firewall

On first run, Windows Defender Firewall asks whether AirChat may communicate
on networks. Allow **Private networks**, or discovery and incoming
connections won't work. If the prompt was dismissed, allow `airchat.exe` in
*Windows Security → Firewall & network protection → Allow an app through
firewall*, or open the [ports](README.md#ports-used).

Discovery also fails when Windows treats the Wi-Fi as a **Public** network.
Switch it to Private in the network settings.

## Notifications

Toast notifications use the app user model id `com.airchat.app` and a fixed
GUID (`NotificationUtil._windowsGuid`). Don't change the GUID: Windows uses it
to recognise the app, and v1.0 generated a new one on every launch.

## Build requirements

Visual Studio 2022 with the *Desktop development with C++* workload.

## Packages

CI builds two, from `flutter build windows --release`:

| File | What |
|---|---|
| `AirChat-<version>-windows-x64.msix` | Installer, made from `msix_config` in `pubspec.yaml` (identity `com.airchat.app`): `dart run msix:build`, then `windows/packaging/add_share_target.ps1`, then `dart run msix:pack` |
| `AirChat-<version>-windows-x64.zip` | Portable: unzip and run `airchat.exe` |

**Signing.** Without a certificate the MSIX is signed with a test
certificate, which Windows won't install until that certificate is trusted.
Use the zip, or sign it (step 5 of the release work adds signing from CI
secrets). The Store signs submitted packages itself.

**MSIX data.** An MSIX-installed AirChat is a packaged app: Windows keeps
its `%LOCALAPPDATA%` writes in a per-package folder. So the MSIX and the zip
(or a 1.x install) don't share chats. Pick one.

Not done: a firewall rule from the installer (Windows still asks on first
run; MSIX can't add one), launch at startup.

## Share target

The MSIX registers AirChat as a share target, so it shows in the Windows
share window (any files, text and links). The `msix` package can't declare
one, so CI patches the built `AppxManifest.xml` with
`windows/packaging/add_share_target.ps1` between `msix:build` and
`msix:pack`. The runner (`windows/runner/share_activation.cpp`, C++/WinRT,
linked with `windowsapp.lib`, C++20) reads the share at start-up. The
portable zip isn't packaged, so it can't be a share target. See
[sharing](../features/share.md#windows).

## App identity

`windows/runner/Runner.rc` sets company and product to `AirChat`. Data
paths don't depend on them (they're fixed to `%LOCALAPPDATA%\AirChat`),
except the keystore file of `flutter_secure_storage`; that changed before
any release used it.
