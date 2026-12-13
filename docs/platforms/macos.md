# macOS

| | |
|---|---|
| Deployment target | 12.0 (Flutter 3.50 minimum) |
| Sandbox | enabled |

## Entitlements

`macos/Runner/DebugProfile.entitlements` and `Release.entitlements` hold the
same permissions; Debug/Profile also allows JIT for hot reload.

| Entitlement | Why |
|---|---|
| `com.apple.security.network.server` | Accept TCP connections and bind UDP ports |
| `com.apple.security.network.client` | Connect to other devices |
| `com.apple.security.device.audio-input` | Voice notes and calls |
| `com.apple.security.device.camera` | Video calls, taking photos, scanning QR codes |
| `com.apple.security.files.user-selected.read-write` | Attaching files picked in the open panel |

In v1.0 the Release entitlements had only the sandbox, so release builds
couldn't connect at all.

The [identity key](../security/encryption.md#identity-keys) goes in the
login keychain through the legacy (file-based) keychain API, which needs no
`keychain-access-groups` entitlement or provisioning profile, so unsigned
and ad-hoc builds work on any Mac.

## Info.plist

`NSMicrophoneUsageDescription` and `NSCameraUsageDescription` provide the
permission prompt text.

## Notes

- Received files are saved to `~/airchat`. Inside the sandbox that resolves
  to the app container's home, not the user's home folder.
  M5 adds a "Save to…" option.
- Distribution outside the App Store needs signing and notarisation (M5).

## Packages

CI makes `AirChat-<version>-macos.dmg` (the app plus an Applications link,
via `hdiutil`). It is **unsigned**: macOS blocks it until the user allows
it (right-click → Open, or *System Settings → Privacy & Security*). Signing
and notarisation come with the release pipeline.

## App identity

Bundle id `com.airchat.app` (`macos/Runner/Configs/AppInfo.xcconfig`); the
menu bar shows `AirChat` (`CFBundleName`). The binary and `.app` are still
named `airchat` (`PRODUCT_NAME`) to keep the Xcode project untouched; the
DMG renames the app to `AirChat.app`. The sandbox container follows the
bundle id, so builds before M5 (`com.example.airchat`) don't share data
with this one.

`flutter_secure_storage` needs the Keychain Sharing capability (a signing
team) in the sandbox; until then the identity key falls back to the
settings file, as [encryption](../security/encryption.md) describes.
