# QR codes

Each device can show a QR code. Scanning it with another device connects
the two and verifies the contact in one step. It works without discovery
(useful on networks that block it) and replaces reading 60 digits aloud
when you are in the same room.

## Files

| File | Role |
|---|---|
| `features/qr/contact_code.dart` | `ContactCode`: what a code carries, encoding and strict parsing |
| `features/qr/use_contact_code.dart` | `ContactCodeHandler`: what scanning does to the contact's key, and connecting |
| `features/qr/qr_flow.dart` | Showing your own code, scanning a code and reporting the result |
| `features/qr/scan_page.dart` | The camera page (`/scan`) |

## Where to find it

| Action | Where |
|---|---|
| **My code** (a bottom sheet on phones, a dialog on desktop) | Nearby (below the list, or in the empty state); Settings → the QR button on your profile card, or Profile → *My QR code* |
| **Scan code** | Nearby; chat menu → *Security code* → **Scan code** |

Scanning needs a camera plugin, available on Android, iOS and macOS.
Windows and Linux show their code only, so pair a desktop by scanning its
code with a phone.

## What a code contains

```
airchat:1?id=<user id>&n=<name>&h=<ip>,<ip>&p=<port>&k=<identity key>
```

| Field | Meaning | Checked when scanned |
|---|---|---|
| `id` | User id | 1–128 characters |
| `n` | Display name | 1–64 characters |
| `h` | This device's current IP addresses | Each a literal IPv4/IPv6 address (no host names), at most 8; may be empty |
| `p` | TCP port | 1–65535 |
| `k` | Ed25519 identity public key, base64url without padding | Exactly 32 bytes |

Anything else, or a code longer than 2,048 characters, is reported as "not
an AirChat code". No secrets are in the code: the identity key is public,
and anyone on the network can already see the name and addresses.

The code is drawn dark on white whatever the theme, because scanners need
the contrast.

## What scanning does

Scanning happens in person, so the key in the code is trusted. Depending
on what this device already knows about the contact
(see [encryption](../security/encryption.md#trust-on-first-use)):

| Key on record | Result |
|---|---|
| None | The code's key is stored and marked **verified** before connecting. A different device answering with the same id but another key is then refused by the handshake |
| Same as the code | Marked **verified** |
| Different, but the code matches the changed key waiting for approval | The new key is accepted and marked **verified** |
| Different, and not the waiting key | **Nothing changes** and nothing connects; you are told the code doesn't match and to check the security code |
| It's this device's own code | Reported; nothing happens |

Then the contact is added and the addresses are tried in order until one
answers with the expected id (an address answered by another device
doesn't count). If none answers (different network, device asleep), the
contact stays verified and connects once both devices are on the same
network. When scanning from Nearby the chat opens; from the security code
dialog the dialog stays open and shows **Verified**.

## Permissions

The camera permission is requested by the scanner the first time. If it was
denied, the scan page says how to allow it. It is declared on Android
(by the `mobile_scanner` plugin), iOS (`NSCameraUsageDescription`) and macOS
(camera entitlement and `NSCameraUsageDescription`).

## Tests

- `test/features/qr/contact_code_test.dart`: round trip, codes without
  addresses, and rejection of every malformed field.
- `test/features/qr/use_contact_code_test.dart`: every row of the table
  above over a real database, addresses tried in order, another device at
  the address, already-connected contacts, and that after scanning an
  impostor presenting another key is refused by `DbPeerTrust`.
