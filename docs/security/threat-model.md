# Threat model

What AirChat protects against today, what it doesn't, and what is planned.
Keep this page honest: users rely on it to decide what to send.

## Assumptions

- Devices are on a shared local network (home or office Wi-Fi, hotspot).
- Other people on that network may be curious or hostile.
- A device itself (OS, storage) is trusted.

## Protected (v1.2)

| Threat | Protection |
|---|---|
| Someone on the network **passively** capturing chat messages or files | AES-256-GCM with per-connection keys |
| Modifying messages or files in transit | GCM authentication; modified data is rejected |
| One peer reading traffic meant for another peer | Separate keys per connection |
| A malicious peer writing files outside the download folder | File names are sanitised (`sanitizeFileName`); output paths always stay in `received_files/` |
| A malicious peer exhausting memory with a huge frame length | Frames over 16 MiB are rejected |
| Malformed discovery packets crashing the app | Parsed defensively; ignored on error |
| A connected peer posting messages or files **under another peer's id** | Since 1.2 the sender id is taken from the connection, not from the message payload. (The connection's id is still self-declared until identity keys arrive, see below) |

## Not protected (known gaps)

| Gap | Impact | Plan |
|---|---|---|
| **No peer authentication.** Handshake keys are not signed | An active attacker on the network can intercept the key exchange (man-in-the-middle) and read or alter everything | M2: identity keys + verification |
| **Discovery is unauthenticated** | Anyone can announce themselves with any name, including another user's name | M2: discovery tied to identity keys |
| **Call audio is unencrypted** | Anyone on the network can listen to calls | M4: WebRTC (DTLS-SRTP) |
| File names and sizes travel in clear text | Observers learn what is being sent | M2: encrypted headers |
| Data at rest is unencrypted | Anyone with access to the device's storage can read chat history (`airchat.sqlite`) and files | M2: SQLCipher for the database |
| No replay protection | A captured message could be re-sent within the same connection | M2: Noise handshake with counters |
| Received files are trusted once saved | A malicious file could exploit the app that opens it | Out of scope; same as any file download |

## Reporting

Report security issues privately to the maintainer rather than in a public
issue.
