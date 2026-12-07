# Architecture

NetScope is a SwiftPM package with two targets: `NetScopeKit`, a UI-free library that does all
network and file work, and `NetScope`, the SwiftUI app. There are no third-party dependencies;
everything is built on Foundation, Network, SystemConfiguration, Darwin sockets and `Process`.

The split exists so the hard parts can be tested without a window: address arithmetic, OUI
lookup, TXT parsing, search grammar, export formatting and the annotation store are all plain
types or actors over value types.

```
Package.swift
Resources/oui.json  ──copy──▶  Sources/NetScopeKit/Resources/oui.json
Sources/NetScopeKit/          library, no SwiftUI
Sources/NetScope/             app, SwiftUI + AppKit bridges
Tests/NetScopeKitTests/       unit tests
scripts/                      build, bundle, dmg, snapshot
```

## Module map

### NetScopeKit

| File | Type | Responsibility |
|---|---|---|
| `Models.swift` | `NetworkHost`, `InterfaceInfo`, `ScanConfiguration`, `ScanEvent`, `HostAnnotation`, `ScanServicing` | The value types that cross every boundary. Shared file; not modified by feature work. |
| `Address.swift` | `IPv4Address`, `IPv4Subnet`, `AddressRange`, `MACAddress` | Parsing and arithmetic for dotted quads, prefix masks, inclusive ranges and MAC normalisation. Shared file. |
| `LiveScanService.swift` | `actor LiveScanService: ScanServicing` | The pipeline. Owns one scan, sequences ARP/NDP snapshot → TCP sweep → ICMP verify → vendors → names/NDI → port scan → annotations, and streams `ScanEvent`s. |
| `Interfaces.swift` | `Interfaces.all()` | Enumerates interfaces with `getifaddrs`, reads netmask/broadcast/MAC and IPv6 addresses, labels the primary service, returns `[InterfaceInfo]`. |
| `ARPTable.swift` | `ARPTable.entries()` | Reads the IPv4 neighbour cache with `sysctl(CTL_NET, PF_ROUTE, AF_INET, NET_RT_FLAGS, RTF_LLINFO)` and decodes `rt_msghdr` + `sockaddr_dl` into IP/MAC/interface entries, with an `/usr/sbin/arp -an` fallback when the kernel table holds no usable MAC. |
| `NeighborTable.swift` | `NeighborTable.entries()`, `NDPEntry` | The same for `AF_INET6`, yielding link-local and global IPv6 neighbours with their interface. |
| `SubnetMath.swift` | `SubnetMath.range(for:)` | Turns an `InterfaceInfo` into a first/last IPv4 address pair, excluding network and broadcast. |
| `Ping.swift` | `actor PingEngine` | Runs `/sbin/ping` (and `ping6`) with a single echo request, parses `time=` for latency and the exit status for reachability. Concurrency is capped: 12 in the live service, 8 by default. |
| `TCPSweep.swift` | `actor TCPSweeper` | Connect-scans a small discovery port set across the range to prove liveness and to force ARP/NDP entries. Default concurrency 192. |
| `NameResolver.swift` | `NameResolver`, `HostResolution` | Reverse DNS via `getaddrinfo`, plus Bonjour and NetBIOS orchestration; merges everything into one `HostResolution` per address. Also supplies `localComputerName()`. |
| `ReverseDNS.swift` | `ReverseDNS.lookup` | PTR lookup with a timeout and name clean-up (trailing dot, mDNS `.local` handling). |
| `BonjourNDI.swift` | `BonjourNDI`, `BonjourRecord`, `TXTRecords` | Browses the service types NetScope cares about, resolves each result, collects hostname, addresses and TXT key/values. |
| `NetBIOS.swift` | `NetBIOSNameService`, `NetBIOSNames` | Sends NBSTAT queries (UDP 137) and decodes the workstation name and workgroup. |
| `DeviceModels.swift` | `AppleModels`, `PrinterModels`, `CastModels`, `HomeKitCategories`, `DeviceIdentity` | Maps Apple model identifiers (`AppleTV6,2`, `Mac14,2`), printer `ty`, Chromecast `md` and HomeKit categories to marketing names, and defines the priority order when several services describe the same address. |
| `PortCatalog.swift` | `PortCatalog` | Port presets: `common`, `top1000`, 1–1024, all 65535; `ports(for:)` resolves a preset, `name(for:)` labels a port. |
| `PortScanner.swift` | `actor PortScanner` | Connect-scans an explicit port list against one host, bounded (default 256 in flight), with progress and cancellation. |
| `Vendors.swift` | `actor Vendors` | Loads `oui.json` (`{"v": [...] , "o": {"AABBCC": index}}`, 40,647 prefixes, 20,160 vendor names) once, answers `vendor(forMAC:)`, flags locally administered addresses. |
| `SearchQuery.swift` | `SearchQuery` | Parses the search field into required and excluded terms, including quoted phrases, and evaluates a host. |
| `ExportWriter.swift` | `ExportWriter`, `ExportColumn`, `ExportFormat` | Renders a header plus one row per host with RFC 4180 quoting, for CSV, TSV and PSV. |
| `HostStore.swift` | `actor HostStore` | Loads, merges and atomically saves annotations, saved ranges and the last configuration; applies annotations to hosts. |
| `PublicInfoClient.swift` | `PublicInfoClient` | Fetches public IP, ISP and country from `api64.ipify.org` and `ipapi.co`, with a 6 s timeout and a 10-minute in-process cache. |

### NetScope (app)

| File | Type | Responsibility |
|---|---|---|
| `NetScopeApp.swift` | `NetScopeApp` | `@main`, window scene, `.hiddenTitleBar`, service injection, `--snapshot*` launch modes, `MenuCommands`. |
| `AppState.swift` | `AppState` (`@MainActor`, `@Observable`) | Owns hosts, selection, search text, sort order, column visibility, scan progress and the running task; the only place scan events become UI state. |
| `ContentView.swift` | `ContentView` | Table + inspector split, sheet presentation, keyboard focus. |
| `HostTable.swift` | `HostTable` | The sortable host table, ping dots, monospaced addresses, context menu and rename/comment actions. |
| `ToolbarBar.swift` | `ToolbarBar` | 62 pt toolbar: scan button, interface picker, scan-range button, search field, port preset, columns/export menus, inspector toggle. |
| `StatusBar.swift` | `StatusBar` | 28 pt footer: host counts, progress, public IP / ISP / country. |
| `InspectorView.swift` | `InspectorView` | 336 pt detail pane: addresses, names, vendor, NDI, latency, ports, interface and the annotation fields. |
| `MenuCommands.swift` | `MenuCommands` | Menu bar and keyboard shortcuts, with disabled states derived from `AppState`. |
| `ScanConfigSheet.swift` | `ScanConfigSheet` | Interface, range, timeout, name/identify/port toggles. |
| `ColumnsSheet.swift` | `ColumnsSheet` | Column visibility and order. |
| `AboutSheet.swift`, `HelpSheet.swift` | `AboutSheet`, `HelpSheet` | Version, credits, search syntax, troubleshooting pointer. |
| `DemoService.swift` | `DemoService: ScanServicing` | Deterministic demo hosts for snapshots and previews. |
| `Shared/Theme.swift` | `Theme` and components | Colours, type ramp, metrics, `StatusDot`, `PillBadge`, `PanelCard`, `EmptyState`. Shared file. |

Both `LiveScanService` and `DemoService` conform to `ScanServicing`, so the UI never talks to
sockets directly and every surface can be rendered without a network. `NetScopeApp` picks the
service at launch and passes it to `AppState`.

## Data flow of one scan

`LiveScanService.scan(configuration:onEvent:)` runs these stages in order. It is one actor, so
the stages cannot interleave with a second scan; `cancelScan()` sets a flag and cancels the
sweeper and port scanner.

```
1  Interfaces.all()                      en0, 192.168.1.42/24, primary
2  resolveAddresses(configuration)       explicit range > subnet, cap 65 536
3  ARPTable.entries / NeighborTable      IP→MAC and IPv6 per MAC, pre-seeded
4  TCPSweeper.sweep(chunks of 64)        10 discovery ports, concurrency 192
5  candidate set                         sweep hits ∪ ARP entries in range ∪ self
6  PingEngine.pingAll(candidates)        green/red, latency, concurrency 12
7  Vendors.vendor(forMAC:)               vendor for every candidate
8  onEvent(.host) for each              table fills before names resolve
9  NameResolver.resolve(hosts:)          DNS + Bonjour + NetBIOS + NDI
10 PortScanner.scan(host, preset)        8 hosts in parallel, 256 sockets each
11 HostStore.apply + touch + apply        name, comments, first/last seen
12 onEvent(.host) / .finished             final rows, count, duration
```

1. **Interface.** The selected `InterfaceInfo` supplies IPv4, netmask, MAC and IPv6. Without
   one, `ScanError.noInterfaceAvailable` ends the scan before any traffic is sent.
2. **Range.** An explicit start/end pair wins (a single address is a range of one); otherwise
   the interface subnet. A reversed or malformed range throws `ScanError.invalidRange`, and a
   range above 65,536 addresses is rejected rather than truncated.
3. **Neighbour pre-seed.** The ARP and NDP tables are read first: free, instant, and the only
   way to see devices that answer nothing. NDP entries are grouped by MAC into link-local and
   global slots; IPv6-only neighbours become their own rows.
4. **TCP sweep.** The range is swept in chunks of 64 addresses against ten discovery ports
   (80, 443, 445, 22, 62078, 5000, 7000, 548, 9100, 631) with a 0.55 s timeout. An answered
   SYN proves the host is up and creates the ARP entry the next scan will see.
5. **Candidate set.** Union of sweep hits, ARP entries inside the scanned range, and the local
   address itself. Hosts outside the range are ignored even if the ARP table knows them.
6. **ICMP.** Every candidate is pinged with `configuration.timeoutMilliseconds`. A reply gives
   green and a latency; no reply with TCP evidence gives amber with `LastHeardVia.port`; no
   reply with only an ARP entry gives amber with `.arp`.
7. **Vendors.** OUI lookup per MAC, before the first rows are emitted so the table never shows
   an empty vendor that is about to be filled.
8. **First emission.** Hosts go out as `ScanEvent.host` so the table fills while names resolve.
9. **Names and NDI.** One `NameResolver.resolve(hosts:interfaceName:)` call resolves reverse
   DNS, browses Bonjour once for the whole scan, queries NetBIOS for what is still unnamed, and
   folds TXT records into an identification. Results are matched back by any of the host's
   addresses. Disabled by `configuration.resolvesNames`.
10. **Ports.** The preset from `PortCatalog` is applied to hosts that have evidence, at most
    eight hosts concurrently, each with a 256-socket budget. Results are merged with the port
    the discovery sweep already found, so that evidence is not lost.
11. **Annotations.** `HostStore.apply` overlays the custom name and comments; `touch` records
    first/last seen and the evidence; a second `apply` returns the merged annotation view.
12. **Finish.** Final rows are emitted, then `.finished(count:)` with the elapsed time.

## Threading model

| Component | Isolation | Notes |
|---|---|---|
| `AppState` | `@MainActor` | The only mutable UI state. Applies events; never blocks. |
| `LiveScanService` | `actor` | One scan at a time, stage sequencing, cancellation flag. |
| `PingEngine` | `actor` | Bounded `Process` children, 12 in the live service; each terminated on cancellation. |
| `TCPSweeper` | `actor` | 192 in-flight connects in the default configuration. |
| `PortScanner` | `actor` | 256 in-flight connects per host; cancellation-aware. |
| `Vendors` | `actor` | Loads the OUI table once; lookups are cheap and synchronous inside the actor. |
| `HostStore` | `actor` | Serialises annotation reads and atomic writes. |
| `NameResolver`, `ReverseDNS`, `NetBIOSNameService`, `BonjourNDI` | value types with async entry points | Each call owns its sockets and browser; the resolver caps Bonjour at a 2 s window. |

Rules that keep the pipeline predictable:

- No locks. Mutable state lives inside actors; value types are `Sendable`.
- Every network operation has a timeout, and cancellation is checked between chunks of 64
  addresses, not only at stage boundaries.
- The `onEvent` callback is `@Sendable` and cheap: it hops to `AppState` and returns. It never
  performs work or blocks.
- Progress is coarse by design: one `.progress` per 64-address chunk plus stage transitions, so
  a /24 scan emits tens of events rather than thousands.
- Port scanning is bounded at two levels (hosts in parallel, sockets per host) so a wide range
  cannot exhaust file descriptors.

## Persistence

Two stores, deliberately separate:

| Store | Location | Contents |
|---|---|---|
| State file | `~/Library/Application Support/NetScope/state.json` | Annotations, saved ranges, last scan configuration |
| Preferences | `UserDefaults` (bundle `de.zopyx.netscope`) | Column visibility and order, inspector visibility |

The state file is written atomically (temporary file in the same directory, then `rename`),
pretty-printed, sorted keys, ISO 8601 dates. A file that fails to decode is reported in
`lastError` and the store continues with empty state rather than overwriting it with silence;
every field is decoded leniently so a file from a newer build still opens.

```json
{
  "schemaVersion": 1,
  "annotations": {
    "mac:74:42:7f:68:64:c3": {
      "name": "Living room TV",
      "comments": "Apple TV, 3rd gen. HDMI 2.",
      "firstSeen": "2026-11-02T19:14:08Z",
      "lastSeen": "2026-12-07T18:02:41Z",
      "lastHeardVia": "ping",
      "vendorCache": "Apple, Inc.",
      "identificationCache": "Apple TV 4K (3rd generation)"
    },
    "mac:3c:22:fb:11:0a:9e": {
      "name": "Office printer",
      "firstSeen": "2026-10-19T08:31:55Z",
      "lastSeen": "2026-12-06T16:44:02Z",
      "lastHeardVia": "port"
    }
  },
  "ranges": [
    {
      "id": "0E6B4C1A-6A2E-4F0B-9C77-2B7E4A1D3F55",
      "name": "Home LAN",
      "configuration": {
        "interfaceName": "en0",
        "resolvesNames": true,
        "identifiesDevices": true,
        "portScanEnabled": true,
        "portPreset": { "common": {} },
        "timeoutMilliseconds": 700
      }
    }
  ],
  "lastConfiguration": {
    "interfaceName": "en0",
    "startAddress": "192.168.1.1",
    "endAddress": "192.168.1.254",
    "resolvesNames": true,
    "identifiesDevices": true,
    "portScanEnabled": true,
    "portPreset": { "top1000": {} },
    "timeoutMilliseconds": 700
  }
}
```

Keys and invariants:

- Annotation keys are the host's stable id: `mac:<normalised-mac>` when a MAC is known,
  `ipv4:<address>` otherwise. An annotation stored under an IPv4 key stays reachable after the
  MAC becomes known, because lookup falls back to the address.
- Dates are ISO 8601 with `Z`, seconds precision, because the encoder uses `.iso8601`.
- `schemaVersion` gates migrations. Absent or unreadable, it defaults to 1.
- `portPreset` encodes as a single-key object (`{"common":{}}`, `{"custom":[22,80]}`), matching
  the synthesized `Codable` for the enum with an associated value.
- `ranges` — not `savedRanges` — is the persisted key; each entry carries the complete
  `ScanConfiguration`, so a saved range restores timeout and preset as well as addresses.
- Column layout and inspector visibility live in `UserDefaults` because they are pure view
  preferences and do not belong in a file users may copy between machines.
- There is no scan history. Only annotations and configuration persist; the host list is always
  the result of the current scan.

## Privacy and network egress

| Destination | Protocol | When | Data sent | Can be disabled |
|---|---|---|---|---|
| LAN hosts in range | TCP connect | Every scan; port scan | SYN to the probed ports | `portScanEnabled` for the port stage |
| LAN hosts | ICMP echo via `/sbin/ping` | Every scan | Echo request, no payload | — |
| mDNS group `224.0.0.251:5353`, `ff02::fb` | UDP multicast | When names are resolved | Service-type queries, no host data | `resolvesNames` |
| Broadcast `255.255.255.255:137` | UDP | When names are resolved | NBSTAT query | `resolvesNames` |
| Configured DNS resolver | UDP/TCP 53 | When names are resolved | PTR queries for scanned addresses | `resolvesNames` |
| `api64.ipify.org` | HTTPS | Footer refresh, at most every 10 min | Nothing but the request | Footer setting |
| `ipapi.co` | HTTPS | Footer refresh, at most every 10 min | Nothing but the request | Footer setting |

No analytics endpoint, no crash reporter, no update check, no licence server. The public-info
lookup runs when the window first appears and is cached for ten minutes; with the footer
switched off, NetScope generates no traffic outside the LAN.

## Decision log

**Unprivileged, no helper.** Discovery uses the kernel's ARP/NDP tables and TCP connect probes
instead of raw sockets. This keeps the app sandboxable, avoids a privileged helper and its
launchd job, avoids an admin prompt, and makes the build a plain `codesign -s -`. The cost is
that ARP requests cannot be injected, so a host that is silent on every probed port and absent
from the cache stays invisible. The ten discovery ports cover the common services on printers,
NAS, routers, Macs and IoT gear; for a host that drops all of them, generating traffic to the
device is the reliable way to get it into the neighbour cache.

**`/sbin/ping` instead of a raw ICMP socket.** A raw ICMP socket requires root, and a setuid
helper would reintroduce exactly the privilege problem the first decision avoids. `ping` is
already installed, setuid, audited, and its output gives both reachability and round-trip time.
Cost: one process per probe, so concurrency is capped at 12. If the binary is missing, the ping
column degrades to amber/red based on ARP and TCP evidence rather than failing the scan.

**No iCloud, local JSON.** iCloud would require an entitlement, a container, an Apple ID and a
conflict-resolution story, and it would put annotations on a server. A single JSON file keeps
the app offline-capable, auditable and portable. The cost is manual sync between Macs, which is
documented rather than hidden.

**Ad-hoc signing.** The build has no Developer ID and the app is distributed as source plus a
locally built bundle, so `codesign --sign -` is sufficient for local use and for the
local-network TCC prompt. Consequence: a bundle copied to another Mac is quarantined by
Gatekeeper and needs `xattr -dr com.apple.quarantine` or a proper Developer ID signature and
notarisation. A distribution limitation, not a functional one.

**Bundled OUI table rather than an online lookup.** Vendor resolution makes no network request
and works on an isolated LAN. The table is generated from the public IEEE registry and costs
about 1 MB in the bundle. Cost: it ages; a rebuild refreshes it.

**Two persistence stores rather than one.** Annotations need atomic multi-key writes, readable
format and a corruption story; `UserDefaults` offers none of that. Column layout, by contrast,
is a per-machine view preference that should not travel with the data. Splitting them keeps the
JSON file meaningful and the view state cheap.

**`connect(2)` port scan rather than a SYN scan.** A SYN scan needs raw sockets and root; a
connect scan works unprivileged and gives an unambiguous "port accepted a connection" answer.
Cost: slower, noisier in host logs, and unable to distinguish filtered from closed on some
firewalls.

**Discovery ports chosen for coverage, not for a full scan.** Ten ports that are open on
printers, NAS, Macs, routers and IoT gear are enough to prove presence and to prime ARP without
turning discovery into a port scan. The full preset belongs in the explicit port stage.
