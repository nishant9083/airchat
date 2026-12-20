# iOS

| | |
|---|---|
| Deployment target | 15.0 (Flutter 3.50 minimum) |
| Bundle id | `com.airchat.app` (`ios/Runner.xcodeproj`); display name `AirChat` |

## Info.plist usage strings

`ios/Runner/Info.plist`. iOS terminates the app if a feature is used without
its string.

| Key | Used for |
|---|---|
| `NSLocalNetworkUsageDescription` | The local-network permission prompt (iOS 14+) |
| `NSBonjourServices` | Lists `_airchat._tcp`; without it iOS blocks mDNS discovery |
| `NSMicrophoneUsageDescription` | Voice notes and calls |
| `NSCameraUsageDescription` | Video calls, taking photos to send, scanning QR codes |
| `NSPhotoLibraryUsageDescription` | The attach sheet's Gallery showing the photo library, and choosing photos and videos to send |
| `PHPhotoLibraryPreventAutomaticLimitedAccessAlert` | With only some photos allowed, iOS doesn't ask again each launch; the sheet's **Manage** opens the selection instead |
| `NSPhotoLibraryAddUsageDescription` | Saving received photos and videos to the AirChat album ([media folders](../data/storage.md#media-folders)) |
| `UIFileSharingEnabled`, `LSSupportsOpeningDocumentsInPlace` | The app's Documents folder, with its `Media/` folders, shows in the Files app |
| `UIBackgroundModes` `audio`, `voip` | Call audio that keeps going in the background, and [CallKit](../features/calls.md#system-call-screen) |

## Discovery

iOS 14+ only allows UDP **broadcast** with the
`com.apple.developer.networking.multicast` entitlement, which Apple must
grant on request. So iPhones find others, and are found, through
**Bonjour/mDNS** (`_airchat._tcp`, allowed with the `NSBonjourServices`
entry) and **Connect by address**. Other devices run mDNS too, so an
iPhone and an Android phone or a PC find each other. See
[discovery](../transport/discovery.md).

Not yet tested on a real iPhone.

## Not yet done

- Receiving while suspended. CallKit can only ring while the app still
  runs: waking a suspended app needs PushKit, which needs a push server,
  and AirChat has no servers. So an iPhone rings for calls only while
  AirChat is open or was just backgrounded.
- CallKit and WebRTC both manage the audio session; not yet checked on a
  real iPhone.
- Code signing and App Store setup.
