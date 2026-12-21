# Discovery

How AirChat devices find each other, and how to connect when they can't.
The code is in `lib/transport/lan/discovery/`.

## Sources

Four sources feed one list. Any one of them is enough to find a device.

| Source | File | Works when | Notes |
|---|---|---|---|
| **UDP broadcast** | `udp_discovery.dart` | The network passes broadcasts (most home Wi-Fi and phone hotspots) | Compatible with every AirChat version |
| **mDNS / DNS-SD** (Bonjour) | `mdns_discovery.dart` | The network passes multicast | The only discovery iOS allows without a special entitlement. Uses the `bonsoir` plugin |
| **Probe** | `udp_discovery.dart`, `address_range.dart` | Unicast UDP reaches the device (also through routers) | **Scan network range**, or looking for a missing contact; see [Scanning](#scanning). Listed for 2 minutes |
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

## Scanning

Devices on another subnet can be found by asking addresses one by one: a
unicast **probe** on UDP 40401, answered by `here`
([protocol 1.1](protocol.md#11-probes-since-20)). Only devices with
AirChat running and discovery on answer. Devices found this way are
listed in Nearby for 2 minutes (`probeStaleAfter`), and contacts among
them are connected as if discovered.

**Scan network range** (Settings → Connection, and "Can't see a
device?"): the user types a range (`scan_range_dialog.dart`):

- `10.20.0.0/22` (CIDR, prefix 22 or longer), `10.20.1.10-10.20.3.200`,
  `10.20.1.10-200`, or `10.20.1` / `10.20.1.*` for the /24;
- at most 1024 addresses (`AddressRange.maxHosts`), so a typo can't scan
  a whole company network; this device's own addresses are skipped;
- 50 probes a second (`probeGap`), then 2 seconds for late answers;
- suggestions: the /22 around each of this device's addresses;
- the dialog shows progress and who answered, with **Connect**. A new
  scan, **Stop**, or discovery stopping ends it.

Discovery must be on: the probe socket is discovery's.

**Looking for contacts automatically** (Settings → Connection → *Look for
contacts where they were last seen*, on by default, `searchKnownRanges`):
30 seconds after discovery starts or the network changes, then every 10
minutes, the service takes the contacts it is trying to reach that
aren't connected or listed, and probes the /24 block around each of
their remembered and last known addresses (`autoProbeNow`):

- blocks this device is on are skipped (broadcast covers them);
- each block at most once every 10 minutes, at most 4 blocks a round,
  20 probes a second (`autoProbeGap`);
- a block stops being probed once every contact looked for there has
  answered.

This finds a contact that got a new address on its old subnet (a new
DHCP lease, another access point of the same network). A contact that
moved to an unknown subnet needs peer exchange, a manual scan or its
address.

Some company networks treat scans as an attack. Manual scans are limited
in size and the dialog says so; automatic probing only touches blocks
where a contact really was.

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

The first connection to a device is the user's choice: tapping it in
Nearby, opening its chat, typing its address or scanning its QR code.
After that AirChat keeps it connected by itself, also when discovery can't
see it (another subnet, after a restart).

Reconnecting starts with discovery but doesn't stop with it: with the
discovery switch off, this device stops announcing itself and listing
others, yet keeps dialling its contacts at their remembered and reported
addresses, and keeps watching for network changes. Only probing stops,
since it uses discovery's socket. Stopping the server (the app shutting
down) stops reconnecting.

Two kinds of peers are reconnected (see
[transport overview](overview.md#auto-reconnect)):

| Peer | Why | Retried |
|---|---|---|
| **Wanted** | queued messages or actions, a call, a "call ended" to deliver | every 5 s (`reconnectInterval`) |
| **Auto-connect** | in the chat list with auto-connect on (`peers.auto_connect`, on by default) | with backoff: 5 s, 15 s, 30 s, then every 60 s; every 5 min after an hour unreachable (`ReconnectBackoff`) |

An attempt tries the peer's addresses one after another, 3 s each
(`candidateAddresses`):

1. where discovery sees it now;
2. where another connected device says it is (peer exchange, kept 10
   minutes, see [protocol 4.9](protocol.md#49-nat-and-peer-exchange));
3. its **remembered addresses** (`peer_addresses`, up to 5, most recently
   successful first), saved after every completed handshake, kept across
   restarts;
4. the last address seen this run.

The backoff starts over, and auto-connect peers are tried at once, when:

- discovery starts (app start, or back from the background);
- this device's network changes (see below);
- the connection to the peer drops (retried after 1 s);
- the peer appears in discovery, or at a new address.

A peer that is discovered but won't connect follows its backoff rather than
being dialled on every announce.

**Across subnets** only the devices' addresses connect them. When one
device moves, it reaches the other at its remembered address, and the
other learns the new address from that connection. Behind NAT only the
inside device can dial out; once it has, the connection works both ways.
When both move, a third device that is still connected to both tells each
where the other is now (peer exchange): every device asks its connected
peers about the devices it is looking for, and they answer for the ones
connected to them. With no device in common, AirChat probes the blocks
they were last seen in, and the user can scan a range (see
[Scanning](#scanning)). Not covered: devices behind two different NATs
(that needs a relay).

**NAT** is spotted from the handshake: each device announces its own
addresses (`addrs`), so a connection arriving from another address came
through a router. That address isn't saved, and contact info says the
device has to connect to this one.

Every completed handshake is saved with how it was made: `dialed` (this
device connected there) or `incoming` (the peer connected from there).
Not saved: incoming connections through NAT (that is the router's
address) and incoming v1 connections (they don't tell their server port).

## Network changes

The service watches for this device's addresses changing: every 10
seconds (`addressPollInterval`) and, after a one-second debounce, on every
`connectivity_plus` event. Comparing addresses catches moving from one
Wi-Fi network or subnet to another, which `connectivity_plus` reports as no
change (still `wifi`). On a change it re-reads the interfaces (new
broadcast targets), restarts mDNS so the service is registered on the new
network, and tries every wanted and auto-connect peer at once. Expiry
clears out devices from the old network.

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
   route between them. Once connected, the devices reconnect by themselves
   at their remembered addresses. Behind a NAT router, type the address on
   the device behind it: the other side can't reach in.
   A **scan** of the other device's range finds it if unicast gets
   through.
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
- `test/transport/lan/auto_connect_test.dart`: auto-connect peers dialled
  at remembered addresses without discovery, reconnected after a drop,
  stopped when turned off; handshakes saved as dialled or incoming; a
  network change retrying at once; address order.
- `test/transport/lan/peer_exchange_test.dart`: own addresses and features
  in `CONN_INIT`, NAT detection (and not saving the router's address),
  answering and pushing `peers`, dialling a reported address, ignoring
  reports about unknown devices, address order.
- `test/transport/lan/discovery/address_range_test.dart`: range forms,
  size limit, refusals, /24 blocks.
- `test/transport/lan/probe_scan_test.dart`: a scan skips own addresses
  and lists who answered, stopping, needing discovery; automatic probing
  of a contact's last block (found, logged, tried there), once per
  interval, never own blocks, off with the setting.
- `test/features/home/scan_range_dialog_test.dart`: bad ranges, results.
- `test/transport/lan/reconnect_backoff_test.dart`: the backoff steps,
  slow retries after an hour, resets.
- `test/transport/peer_address_book_test.dart`,
  `test/data/db_peer_address_book_test.dart`: address order and the limit
  of five, auto-connect following the chat list.

mDNS itself runs in platform code and is only tested on devices.
