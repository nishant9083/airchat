# AirChat documentation

AirChat is a peer-to-peer chat app that works over the local network with no
internet connection or server. These docs describe how it is built and how
to work on it.

## Start here

| If you want to… | Read |
|---|---|
| Understand how the code is organised | [architecture/overview.md](architecture/overview.md) |
| Find which file does what | [architecture/project-structure.md](architecture/project-structure.md) |

## Reference

**Architecture**
- [Overview](architecture/overview.md): layers, startup sequence, rules between layers
- [Project structure](architecture/project-structure.md): every folder and file
- [Navigation](architecture/navigation.md): pages, routes and how to open them
- [Branding](architecture/branding.md): the logo, app icons and launch screens, and how to regenerate them
- [Design system](architecture/design-system.md): colours, type, spacing, breakpoints, accessibility
- [Localisation](architecture/localisation.md): ARB strings, adding a language

**Transport (networking)**
- [Transport overview](transport/overview.md): connections, keepalive, reconnecting, sending, file transfer
- [Discovery](transport/discovery.md): broadcast, mDNS, connect by address, network changes, troubleshooting
- [Wire protocol](transport/protocol.md): exact byte format of every message, v1 and v2
- [Calls](transport/calls.md): voice call signalling and audio

**Security**
- [Encryption](security/encryption.md): handshake and message encryption
- [Threat model](security/threat-model.md): what is and isn't protected

**Data**
- [Storage](data/storage.md): database tables, providers, `ChatService`, v1 import, file locations, compatibility rules

**Features**
- [Home](features/home.md) · [Chat](features/chat.md) · [Calls](features/calls.md) ·
  [Settings](features/settings.md) · [QR codes](features/qr.md) ·
  [Onboarding](features/onboarding.md) · [Sharing to AirChat](features/share.md) ·
  [Photo editor](features/photo-editor.md) · [Troubleshooter](features/troubleshooter.md)

**Platforms**
- [Support matrix](platforms/README.md) · [Android](platforms/android.md) ·
  [iOS](platforms/ios.md) · [macOS](platforms/macos.md) ·
  [Windows](platforms/windows.md) · [Linux](platforms/linux.md) ·
  [Desktop extras](platforms/desktop.md)

## Keeping docs current

Docs live next to the code and change in the same pull request. If you change
behaviour that a page describes, update that page. Code comments link to the
relevant page (for example `See docs/transport/protocol.md`), so check
those links when you move things.
