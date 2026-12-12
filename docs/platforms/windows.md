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

## Planned (M5)

MSIX packaging, a firewall rule added by the installer, a tray icon, and
launch at startup.
