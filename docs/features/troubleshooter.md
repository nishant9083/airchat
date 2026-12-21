# "Can't see a device?"

`features/home/troubleshoot_page.dart`, route `/troubleshoot`, opened from
the **Can't see a device?** button under Nearby.

## Live checks (this device)

| Check | Problem shown when | Fix suggested |
|---|---|---|
| Network | No local address (`ConnectionService.localAddresses`) | Connect to Wi-Fi or Ethernet |
| Receiving connections | The server's port couldn't be opened, or it accepts connections without answering even after a restart (`ServerStatus`; the page runs the [self-check](../transport/overview.md#server-self-check) when it opens and on refresh) | Close apps using the port or restart the device; or close AirChat completely and open it again |
| Discovery | Not looking for devices | Open Nearby; AirChat looks while open |
| Devices found | — (informational) | Count of discovered and connected devices |

The addresses found are shown so they can be typed into **Connect by
address** on the other device. The refresh button runs the checks again.

## Tips (both devices)

Same Wi-Fi (not a guest network); on large networks with several routers,
connect once by address and AirChat reconnects by itself; no AP/client
isolation on the router, no VPN, AirChat open on the other device, plus one
platform tip: Windows firewall and Private network (Domain networks on
office PCs follow the company's rules), Local Network access on Apple devices,
on Android *Stay reachable* plus the battery-optimisation and vendor
autostart exemptions ([android](../platforms/android.md#staying-reachable-in-the-background)), firewall ports on Linux (see
[platforms](../platforms/README.md#ports-used)).

## Without discovery

Buttons for **Connect by address**, **Scan a QR code** (where a camera
scanner exists), **Show my QR code** ([QR codes](qr.md)) and **Scan
network range** ([scanning](../transport/discovery.md#scanning)). The
large-network tip mentions connecting once by address or scanning.

## Tests

`test/features/home/troubleshoot_page_test.dart`: problems flagged, a
healthy device, platform tips, whether other devices can connect, the
large-network tip, accessibility guidelines.
