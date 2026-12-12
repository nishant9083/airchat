# Discovery

How AirChat devices find each other, and how to connect when they can't.
The code is in `lib/transport/lan/discovery/`.

## Sources

Three sources feed one list. Any one of them is enough to find a device.

| Source | File | Works when | Notes |
|---|---|---|---|
| **UDP broadcast** | `udp_discovery.dart` | The network passes broadcasts (most home Wi-Fi and phone hotspots) | Compatible with every AirChat version |
| **mDNS / DNS-SD** (Bonjour) | `mdns_discovery.dart` | The network passes multicast | The only discovery iOS allows without a special entitlement. Uses the `bonsoir` plugin |
| **Direct** | `lan_connection_service.dart` | The device can be reached at its IP address | The user typed the address, or the device connected to us |

### UDP broadcast

Every 2 seconds the device sends an announce to the broadcast address of
**each** network interface, and to `255.255.255.255`:

```json
{"type": "discovery", "userId": "<uuid>", "name": "<display name>", "port": 40402}
```

When discovery stops it sends `"type": "off"` so others drop it at once.
The format is in [protocol.md](protocol.md#1-discovery-udp-port-40401).

Dart doesn't expose netmasks, so each interface's broadcast address is
guessed as if it were a /24 (`a.b.c.255`), which fits nearly all home
networks and hotspots. The limited broadcast `255.255.255.255` and mDNS
cover the rest. Up to 1.1, only the first interface was used, so a VPN or
virtual adapter (Docker, Hyper-V, WSL) could hide the Wi-Fi.

### mDNS

Each device registers a DNS-SD service:

| Field | Value |
|---|---|
| Type | `_airchat._tcp` |
| Instance name | the device's `userId` (unique) |
| Port | the TCP port (`tcpPort`, default 40402) |
| TXT `id` | `userId` |
| TXT `name` | display name, cut to 200 bytes |
| TXT `v` | highest protocol version (`2`) |

It browses for the same type, resolves each service and picks an address:
a routable IPv4 address first, then a global IPv6 one (link-local IPv6 would
need a scope id). Platforms report a service once, so resolved services are
re-announced to the directory every 3 seconds until the platform reports
them lost.

If mDNS isn't available (Linux without the Avahi daemon, for example),
the error is logged and the other sources carry on.

### Direct

`connectToAddress(host, port)` opens a TCP connection and completes with
the peer's `userId` once the handshake is done. It throws
`SocketException` if nothing answers, `TimeoutException` if the handshake
doesn't finish within 10 seconds, and `StateError` if the connection is
refused (for example a changed identity key).

Every established connection, typed or not, is added to the list as a
*direct* sighting. For the port, the service uses the one it dialled, or
the one a v2 peer announces in `CONN_INIT` (`"port"`, see
[protocol.md](protocol.md#41-negotiation)). An incoming v1 connection
doesn't say which port its server uses, so it isn't listed.

In the app: the **Connect by address** button (link icon) on the home
screen. The dialog also shows this device's addresses and port, so the
other person can type them instead.

## The peer directory

`PeerDirectory` (`peer_directory.dart`) merges every sighting into
`discoveredPeers`:

- **One entry per device** (`userId`). A device seen on two interfaces or
  through two sources appears once, at the address it was most recently
  seen at. Up to 1.1 it could appear twice.
- **Expiry.** Broadcast and mDNS sightings expire 10 seconds after the last
  one, so a device that left without saying goodbye (Wi-Fi off, crash,
  battery) disappears. Up to 1.1 it stayed listed until discovery was
  restarted.
- **Direct** entries don't expire while their connection is open. When it
  closes they start the same 10-second clock, so a peer that left doesn't
  stay "Available". A newer broadcast or mDNS sighting replaces them.
- **Last known address.** The directory remembers where each device was
  last seen, even after it expires.
- Sorted by name.

## Reconnecting

While a peer has queued messages it is *wanted* (see
[transport overview](overview.md#auto-reconnect)). The service connects to
it:
- whenever a sighting of it arrives, and
- every 5 seconds through a timer, at its current address or, if it isn't
  listed, its **last known** address. This is what reconnects two devices
  that only ever found each other by typed address.

## Network changes

`connectivity_plus` reports when the device joins, leaves or switches a
network. After a one-second debounce the service re-reads the interfaces
(new broadcast targets) and restarts mDNS so the service is registered on
the new network. Expiry clears out devices from the old network.

Start, stop and this refresh run one after another, never at the same
time, so a quick stop-then-start (the app coming back to the foreground)
can't leave a socket half closed.

## Platform notes

| Platform | Notes |
|---|---|
| Android | `bonsoir` uses Android NSD and holds a Wi-Fi multicast lock while browsing, which also lets UDP broadcasts through on devices that would filter them. It declares `CHANGE_WIFI_MULTICAST_STATE` itself |
| iOS | Needs `NSBonjourServices` (`_airchat._tcp`) and `NSLocalNetworkUsageDescription` in `Info.plist`. Broadcast still needs Apple's multicast entitlement, so iPhones rely on mDNS and direct connections |
| macOS | Same `Info.plist` keys as iOS (macOS 15 asks for local-network permission too) |
| Windows | Uses the system DNS-SD API. The firewall prompt on first run must be allowed for private networks |
| Linux | mDNS talks to the Avahi daemon over D-Bus (`avahi-daemon` must be running; it is on most desktops). Without it, broadcast still works |

## When devices don't find each other

1. Both devices must be on the **same network**. Different subnets (for
   example `192.168.0.x` and `192.168.1.x` from two routers) don't pass
   broadcast or mDNS, but a typed address may still work if the routers
   route between them.
2. Guest networks and some public Wi-Fi isolate clients from each other.
   Nothing works there; use a phone hotspot instead.
3. Use **Connect by address** with the address shown on the other device.
4. Check the firewall allows the [ports](../platforms/README.md#ports-used).

## Testing

- `test/transport/lan/discovery/peer_directory_test.dart`: merging,
  expiry, direct entries, last known address, ordering.
- `test/transport/lan/discovery/discovery_parsing_test.dart`: UDP packet
  parsing (including malformed and own packets), a real UDP socket on
  loopback receiving announces and goodbyes, mDNS address choice and
  service parsing.
- `test/transport/lan/lan_protocol_v2_test.dart`: connect by address
  (success, nobody answering, refused handshake), announced ports, and
  reconnecting at a last known address.

mDNS itself runs in platform code and is only tested on devices.
