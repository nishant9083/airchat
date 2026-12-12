# iOS

| | |
|---|---|
| Deployment target | 15.0 (Flutter 3.50 minimum) |
| Bundle id | set in Xcode (`ios/Runner.xcodeproj`) |

## Info.plist usage strings

`ios/Runner/Info.plist`. iOS terminates the app if a feature is used without
its string.

| Key | Used for |
|---|---|
| `NSLocalNetworkUsageDescription` | The local-network permission prompt (iOS 14+) |
| `NSMicrophoneUsageDescription` | Voice notes and calls |
| `NSCameraUsageDescription` | Taking photos to send |
| `NSPhotoLibraryUsageDescription` | Choosing photos and videos to send |

## Discovery limitation

iOS 14+ only allows sending or receiving UDP **broadcast** and multicast
with the `com.apple.developer.networking.multicast` entitlement, which
Apple must grant on request. Without it, an iPhone can't discover others by
broadcast, though TCP connections to a known address still work.

Plan (M2): discover with Bonjour/mDNS (`_airchat._tcp`), which iOS allows
with an `NSBonjourServices` entry and no special entitlement, and add
connect-by-IP/QR as a fallback.

## Not yet done

- CallKit for native incoming-call UI (M4/M5).
- Background modes: the app stops receiving when suspended.
- Code signing and App Store setup.
