# Platform support

| Platform | Minimum | Status | Notes |
|---|---|---|---|
| Android | 7.0 (API 24), targets API 36 | Supported; debug build verified locally | [android.md](android.md) |
| iOS | 15.0 | Builds | Discovery by mDNS and by address (broadcast needs an Apple entitlement). [ios.md](ios.md) |
| macOS | 12.0 | Supported | [macos.md](macos.md) |
| Windows | 10 | Supported | Firewall prompt on first run. [windows.md](windows.md) |
| Linux | x64, GTK 3 | Supported | Needs `libmpv`. [linux.md](linux.md) |
| Web | — | **Not supported** | Browsers can't open raw TCP/UDP sockets |

"Supported" means CI builds it. Real-device testing is still manual.

Desktop extras (tray, drag and drop, paste, shortcuts): [desktop.md](desktop.md).

## Ports used

All platforms must allow these on the local network:

| Port | Protocol | Use |
|---|---|---|
| 40401 | UDP | Discovery broadcast |
| 5353 | UDP (multicast) | mDNS discovery (system service on most platforms) |
| 40402 | TCP | Messages and files |
| 5555 | UDP | Call audio with 1.0/1.1 devices only |
| 40403 | TCP, loopback only | Desktop: [one instance](desktop.md#one-instance) per user |
| any | UDP | WebRTC call audio (ports chosen per call; allow the app, not a port) |

## Why web isn't supported

AirChat talks to devices directly with `dart:io` sockets, and browsers
don't allow that. A web client would need a relay server or WebRTC data
channels with a signalling server, which conflicts with the app's
"no internet, no server" design. The `web/` folder is still the generated
default and is not built in CI.
