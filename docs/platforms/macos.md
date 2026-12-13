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
