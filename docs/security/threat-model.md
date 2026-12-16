# Threat model

What AirChat protects against today, what it doesn't, and what is planned.
Keep this page honest: users rely on it to decide what to send.

## Assumptions

- Devices are on a shared local network (home or office Wi-Fi, hotspot).
- Other people on that network may be curious or hostile.
- A device itself (OS, storage) is trusted.

## Protected (1.2)

| Threat | Protection |
|---|---|
| Someone on the network **passively** capturing chat messages or files | AES-256-GCM with per-connection keys |
| Modifying messages or files in transit | GCM authentication; modified data is rejected. v2 file chunks are also bound to their file, position and end-of-file flag, so they can't be reordered, replayed or cut short |
| One peer reading traffic meant for another peer | Separate keys per connection |
| A malicious peer writing files outside the download folder | File names are sanitised (`sanitizeFileName`); output paths always stay in the media folder for the file's kind (`Media/AirChat …/`), and an unknown or hostile `fileType` is filed as a document |
| A malicious peer exhausting memory with a huge frame length | Frames over 16 MiB are rejected |
| Malformed discovery packets crashing the app | Parsed defensively; ignored on error |
| A connected peer posting messages or files **under another peer's id** | The sender id is taken from the connection, not from the payload, and a connection can't be rebound to another id (since 1.2) |
| An active attacker **intercepting** a connection between two 1.2 devices (man-in-the-middle) | Handshake keys are signed with each device's identity key (protocol v2). After the first connection, a different key is refused and the user is warned (trust on first use) |
| An attacker **impersonating a known contact** (same `userId`, different device) | Refused: the identity key doesn't match |
| An attacker forcing two 1.2 devices back to unauthenticated v1 | Refused once the peer's key is known (downgrade protection) |
| Lost messages when a peer drops mid-conversation | Outbox: messages wait until the peer reconnects; unacknowledged texts are resent and duplicates dropped by id |

## Not protected (known gaps)

| Gap | Impact | Plan |
|---|---|---|
| **A peer edits or deletes messages** | A connected contact could try to change or remove messages | Edits and deletions apply only to messages that contact wrote, identified by the authenticated connection, never by a field in the message ([protocol 4.7](../transport/protocol.md#47-replies-and-message-actions)). Deleting for everyone can't be enforced on a modified app: the other device might keep a copy |
| **The first connection is trusted blindly** (trust on first use) | An attacker present the *first* time two devices connect can intercept that and later connections | Compare the security code in the chat menu, or scan each other's QR code in person ([QR codes](../features/qr.md)) |
| **Older peers are unauthenticated.** 1.0/1.1 devices speak v1 | Connections with them can be intercepted as before | Update both devices |
| **Discovery is unauthenticated** | Anyone can announce themselves with any name, including another user's name, under a new `userId` | Check the security code for contacts that matter; discovery tied to identity keys planned |
| **Identity key on desktops without a keyring** | The key is in the platform keystore; only where none works (a Linux session without a keyring) it stays in the app's settings file, where someone who can read it can copy the identity | Run a keyring (GNOME Keyring, KWallet) |
| **Calls with 1.0/1.1 devices are unencrypted** | Anyone on the network can listen to those calls. Calls between v2 devices use WebRTC with DTLS-SRTP, keys bound to the identity keys ([calls](../transport/calls.md#why-it-is-secure)) | Update both devices |
| File names and sizes travel in clear text **with v1 peers** | Observers learn what is being sent to or from a 1.0/1.1 device | Encrypted for v2 (since 1.2); v1 can't change |
| Partially received files are kept for up to 7 days | Decrypted parts of unfinished files stay in `.partial/` so transfers can resume | Same exposure as received files; deleted when finished, cancelled, or after 7 days |
| Data at rest is unencrypted | Anyone with access to the device's storage can read chat history (`airchat.sqlite`) and files. Phones protect app storage with the OS sandbox and device encryption; desktops rely on the user account | Use the OS's full-disk encryption (on by default on phones; BitLocker, FileVault, LUKS on desktops). Database encryption (SQLCipher) was considered and deferred; see below |
| Replay **with v1 peers** | A captured frame to or from a 1.0/1.1 device could be re-sent within that connection (text duplicates are dropped by message id). v2 connections refuse replayed and reflected frames ([protocol 4.3b](../transport/protocol.md#43b-sealed-envelope-v2)) | Update both devices |
| Received files are trusted once saved | A malicious file could exploit the app that opens it | Out of scope; same as any file download |

## Reporting

Report security issues privately to the maintainer rather than in a public
issue.

## Why the database isn't encrypted (yet)

Encrypting `airchat.sqlite` with SQLCipher was considered in 2.0 and
deferred:

- **Partial.** Received files, the bulk of what's private, sit in normal
  folders the user opens with other apps; encrypting only the database
  leaves them readable.
- **Same lock, same key.** Without a passphrase, the database key would
  live in the platform keystore, which anyone signed in as the user can
  read. So it only helps when the disk is read offline, which full-disk
  encryption already covers, for files too.
- **Risk.** Losing the keystore entry (reinstalling the OS keyring,
  restoring a backup to new hardware) would make the history unreadable,
  whereas losing the identity key only means re-verifying contacts.

It becomes worth doing together with an **app lock**: a passphrase or PIN
from which the database key is derived, so a signed-in attacker can't open
the history either. Tracked as a future feature.

