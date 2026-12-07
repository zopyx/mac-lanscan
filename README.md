# NetScope

[![CI](https://github.com/zopyx/mac-lanscan/actions/workflows/ci.yml/badge.svg)](https://github.com/zopyx/mac-lanscan/actions/workflows/ci.yml)

A native macOS LAN scanner. NetScope finds the devices on the network this Mac is attached
to and tells you what they are: addresses, names, hardware vendor, brand and model where the
device announces it, open TCP ports and when each device was last heard from.

It is a single Swift 6 / SwiftUI app with no third-party dependencies, no root privileges, no
helper daemon, no account and no cloud component. Everything it learns stays in a JSON file in
your Application Support folder.

NetScope is an independent implementation. It is not affiliated with, endorsed by, or derived
from LanScan by iwaxx Sarl; see [License and credits](#license-and-credits).

## Screenshots

| Dark | Light |
|---|---|
| ![NetScope main window, dark appearance](docs/screenshots/window-dark.png) | ![NetScope main window, light appearance](docs/screenshots/window-light.png) |

![NetScope About window](docs/screenshots/about-dark.png)

The window shots come from a real scan of the author's LAN, rendered by
`NetScope --snapshot-live`; the About window by `--snapshot-about`. Both write PNGs without
needing screen-recording permission, so the images can be regenerated on any Mac:

```sh
scripts/snapshot.sh                       # demo data, dark and light
build/NetScope.app/Contents/MacOS/NetScope --snapshot-live out.png
```

## Features

**Discovery**

- Automatic detection of Wi-Fi, Ethernet, bridge and virtual interfaces, with the primary
  interface pre-selected.
- Scan the detected subnet, an arbitrary start–end range, or a single address.
- Discovery combines the kernel ARP/NDP tables, a TCP connect sweep and ICMP echo, so devices
  that block ping are still found through their TCP or neighbour-table presence.
- IPv4 plus IPv6 link-local and global addresses, taken from the kernel neighbour table and
  correlated by MAC address.

**Identification**

- Host names from reverse DNS, Bonjour/mDNS and NetBIOS/SMB, each kept in its own column with
  a defined precedence for the display name.
- Vendor from a bundled IEEE OUI table (40,647 prefixes).
- Brand and model (NDI) for devices that announce one over Bonjour: Apple model identifiers,
  printer `ty`, Chromecast `md`, HomeKit category.
- The Mac running NetScope identifies itself: its own row is flagged, named and populated before
  name resolution begins.

**Monitoring**

- Three ping states: green (ICMP echo answered), amber (no ICMP but the device is present via
  ARP/NDP or an open port), red (no sign of life). Latency is shown in the inspector.
- "Last seen" per device, with the evidence that last proved it present.
- TCP port scan with presets: common ports, top 1000, 1–1024, all 65535, or a custom list.
  Progress and cancellation for the whole scan and for individual port scans.

**Organisation**

- Editable custom name and comments per device, persisted across launches and keyed by MAC
  address, so a DHCP lease change does not lose them.
- Sortable table; show, hide and reorder columns, with the layout persisted.
- Search with exclusions (`-term`) and exact phrases (`"two words"`), applied live.
- Export the visible columns to CSV, TSV or PSV.
- Saved scan ranges, so a recurring subnet is one click away.
- A footer with the public IP, ISP and country of the current network (optional, see
  [Privacy](#privacy)).

## Requirements

| | |
|---|---|
| macOS | 15 (Sequoia) or later |
| Hardware | Apple silicon or Intel |
| Build | Xcode 16 or later, or the Swift 6 toolchain with the macOS SDK |
| Privileges | None. No root, no admin prompt, no helper tool |

## Build

From the repository root:

```sh
make app                        # release build, bundles build/NetScope.app
make dmg                        # additionally produces a disk image
swift build                     # debug binary at .build/debug/NetScope
scripts/build-app.sh --open     # build the .app bundle and launch it
```

`make app` is the normal path: it runs `scripts/build-app.sh`, which compiles the release
configuration, assembles the bundle (Info.plist, icon, `oui.json` resource), signs it ad hoc
and places it in `build/`. `scripts/build-app.sh --open` does the same and then opens the app.

Tests: `swift test`. See [docs/testing.md](docs/testing.md) for what is covered.

## First run

On macOS 15 and later, an app that sends traffic to the local network must ask for permission
the first time it does so. NetScope triggers that prompt on the first scan.

If the prompt was dismissed, or the first scan returned nothing at all, open **System Settings
→ Privacy & Security → Local Network** and enable NetScope, then quit and relaunch the app.
The permission is granted per app bundle; a rebuilt, differently signed bundle may need to be
allowed again. This is the single most common cause of an empty host list — see
[Troubleshooting](docs/user-guide.md#15-troubleshooting).

## Keyboard shortcuts

| Shortcut | Action |
|---|---|
| `⌘R` | New scan: start, or stop while a scan is running |
| `⌘↩` | Start a scan |
| `⌘.` | Stop the running scan |
| `⌘F` | Focus the search field |
| `⌘A` | Select all visible hosts |
| `⌘C` | Copy the selected host's IPv4 address |
| `⌘E` | Export as CSV |
| `⌥⌘I` | Show or hide the details pane |
| `⌘,` | Open the scan configuration |
| `⌘?` | Help |

Export in the other formats from **File → Export As**. Port-scan the selection from the
**Scan** menu, which lists every preset. Column visibility and order are in **View → Columns**
and **View → Columns → Customize Columns…**. **NetScope → About NetScope** opens the About
window, which also offers *Copy diagnostics* and *Show data folder*.

## Search syntax

The search field filters the table as you type. Terms are separated by spaces and combined
with AND. Matching is case- and diacritic-insensitive.

| Syntax | Meaning |
|---|---|
| `printer` | Any host whose visible data contains "printer" |
| `printer hp` | Hosts matching both terms |
| `-printer` | Exclude hosts matching "printer" |
| `"living room"` | Exact phrase, including the space |
| `-printer -"guest network"` | Both exclusions apply |

A term is tested against the custom name, DNS/mDNS/SMB names, vendor, identification, IPv4,
IPv6, MAC, comments, open ports and the Bonjour service list. There are no field qualifiers
(`vendor:apple`) in 1.0.0; a bare term matches any of those fields.

## Export

**File → Export CSV…** (`⌘E`) writes the current view; **File → Export As** offers TSV and PSV.
Either way, one row per host, only the visible columns, in display order and current sort order.

| Format | Extension | Notes |
|---|---|---|
| CSV | `.csv` | Comma separated, RFC 4180 quoting |
| TSV | `.tsv` | Tab separated, for spreadsheets and `cut`/`awk` |
| PSV | `.psv` | Pipe separated |

Files are UTF-8 without a BOM, with a header row and LF line endings. Dates are written as
ISO 8601. Open ports are joined with `, ` inside their cell; if that collides with the
delimiter, RFC 4180 quoting takes care of it.

## Privacy

NetScope has no analytics, no telemetry, no crash reporting, no accounts and no sync service.
Scan results, names and comments never leave the Mac; they are written to
`~/Library/Application Support/NetScope/state.json`.

There are exactly two outbound requests to the public internet, both only for the footer that
shows your public IP, ISP and country:

| Endpoint | Purpose |
|---|---|
| `https://api64.ipify.org?format=json` | Public IPv4/IPv6 address |
| `https://ipapi.co/json/` | ISP, organisation, country, city, ASN |

Neither request carries any scan data — only the connection itself, which necessarily reveals
your public address to those services. The lookup runs once when the window opens and is cached
for ten minutes. The footer can be switched off in the app's settings; with it off, NetScope
makes no request outside your LAN.

On the LAN, NetScope sends mDNS queries (multicast 224.0.0.251:5353), NetBIOS name queries
(broadcast UDP 137), reverse-DNS PTR queries to the resolver configured in System Settings,
and TCP connection attempts to the addresses in the scan range. Name resolution and device
identification can each be disabled in the scan setup sheet if you want a pure address sweep.

## Architecture

```
Sources/
  NetScopeKit/     domain logic: interfaces, ARP/NDP, ping, TCP sweep, name resolution,
                   Bonjour/NDI, NetBIOS, OUI vendors, port scan, search, export, store
  NetScope/        SwiftUI app: AppState, table, toolbar, inspector, sheets, menu commands
```

`NetScopeKit` has no SwiftUI import and no UI state; the app target owns presentation only.
A scan runs as a pipeline of actors that stream `ScanEvent` values to the main actor, which
attaches IPv6 addresses to their MAC, applies persisted annotations and sorts the result. Details,
the threading model, the persistence schema and the design decisions are in
[docs/architecture.md](docs/architecture.md).

## Limitations

- **Unprivileged by design.** NetScope cannot inject raw ARP or ICMP packets; ICMP goes through
  `/sbin/ping`, and discovery relies on the kernel's ARP/NDP cache plus TCP probes to a fixed set
  of ten ports (80, 443, 445, 22, 62078, 5000, 7000, 548, 9100, 631). A device that silently
  drops all of them, does not answer ICMP, and has not recently exchanged traffic with this Mac
  never enters the cache and cannot be listed. The practical workaround is to make the device
  talk: open its admin page, print to it, or port-scan its address from NetScope once it is
  known — any reply creates the ARP entry for the next scan. A wider port preset does not widen
  discovery itself; it only adds evidence for hosts the sweep already reached.
- Sleep, firewall DROP rules, Wi-Fi client isolation and devices on a different L2 segment are
  outside what any host-side scanner can see.
- IPv6 coverage depends on what the kernel's neighbour cache knows. Global addresses are
  frequently absent because of privacy extensions and because many devices never expose a
  global address on the local link.
- A single scan is capped at 65,536 addresses. Larger ranges must be split.
- Port scanning is TCP connect only: no UDP probes, no service-version detection, no OS
  fingerprinting.
- No Wake-on-LAN, no packet capture, no SNMP, no history or long-term monitoring. NetScope
  shows the network now, not a time series.
- No iCloud sync. Annotations are local to this Mac; the JSON file can be copied or versioned
  by hand.

## License and credits

MIT License, © 2026 Andreas Jung. See [LICENSE](LICENSE).

NetScope is an independent implementation of a LAN scanner. It shares no code, assets or
branding with LanScan by iwaxx Sarl and is not affiliated with or endorsed by that project.
LanScan's App Store feature list is quoted in [PARITY.md](PARITY.md) for a factual comparison
only.

Vendor names come from the public IEEE MA-L/MA-M/MA-S registries, bundled as
`Resources/oui.json`. Icons are SF Symbols. Apple, Bonjour, macOS and SF Symbols are trademarks
of Apple Inc.
