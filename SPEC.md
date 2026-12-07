# NetScope — build contract

A native macOS LAN scanner with LanScan feature parity. Swift 6 / SwiftUI, no third-party
dependencies, unprivileged (no root, no helper daemon).

Repo: `/Users/ajung/src/lanscan` — SwiftPM package `NetScope`.

```
Package.swift
Resources/oui.json                 -> Sources/NetScopeKit/Resources/oui.json (app resource)
Sources/NetScopeKit/               domain logic, no SwiftUI
  Models.swift   (SHARED, do not edit)
  Address.swift  (SHARED, do not edit)
  Resources/oui.json
Sources/NetScope/                  SwiftUI app
  Shared/Theme.swift (SHARED, do not edit)
  ...
Tests/NetScopeKitTests/
scripts/
work/<agent>/                      each subagent's sandbox; parent copies files into the tree
```

## Shared model surface (already written, compile against it, never modify)

`Sources/NetScopeKit/Models.swift` defines: `InterfaceInfo`, `Host` (id, ipv4, ipv6LinkLocal,
ipv6Global, mac, name, dnsName, mdnsName, smbName, smbDomain, vendor, identification, ping,
latencyMS, openPorts, comments, lastSeen, lastHeardVia, isSelf, services, interfaceName),
`PingState`, `LastHeardVia`, `PortPreset`, `ScanConfiguration`, `SavedRange`, `ScanEvent`,
`PublicNetworkInfo`, `HostAnnotation`, `ScanError`, and the `ScanServicing` protocol:

```swift
public protocol ScanServicing: Sendable {
    func interfaces() async -> [InterfaceInfo]
    func scan(configuration: ScanConfiguration,
              onEvent: @escaping @Sendable (ScanEvent) -> Void) async throws
    func scanPorts(hostAddress: String, ports: [Int]) async -> [Int]
    publicNetworkInfo() async -> PublicNetworkInfo?
    func cancelScan() async
}
```

`Sources/NetScopeKit/Address.swift` defines `IPv4Address`, `IPv4Subnet`, `AddressRange`,
`MACAddress` (ouiPrefix / normalized / isLocallyAdministered).

`Sources/NetScope/Shared/Theme.swift` defines `Theme` (accent, online/offline/noPing colours,
page/panel/header surfaces, mono font, metrics) and components `StatusDot`,
`ToolbarActionButton`, `SectionCaption`, `FieldRow`, `PillBadge`, `ScanProgressRail`,
`EmptyState`, `PanelCard`.

## Workstreams and owned files

| Agent | Sandbox | Files (final destination) |
|---|---|---|
| netcore | `work/netcore` | `Sources/NetScopeKit/Interfaces.swift`, `ARPTable.swift`, `NeighborTable.swift`, `Ping.swift`, `TCPSweep.swift`, `SubnetMath.swift` |
| resolver | `work/resolver` | `Sources/NetScopeKit/NameResolver.swift`, `BonjourNDI.swift`, `NetBIOS.swift`, `DeviceModels.swift` |
| portsvc | `work/portsvc` | `Sources/NetScopeKit/PortScanner.swift`, `PortCatalog.swift`, `Vendors.swift`, `SearchQuery.swift`, `ExportWriter.swift`, `HostStore.swift`, `PublicInfoClient.swift`, `Resources/oui.json` |
| ui-main | `work/ui-main` | `Sources/NetScope/NetScopeApp.swift`, `AppState.swift`, `ContentView.swift`, `HostTable.swift`, `ToolbarBar.swift`, `StatusBar.swift`, `MenuCommands.swift`, `DemoService.swift` |
| ui-detail | `work/ui-detail` | `Sources/NetScope/InspectorView.swift`, `ScanConfigSheet.swift`, `ColumnsSheet.swift`, `AboutSheet.swift`, `HelpSheet.swift` |
| tooling | `work/tooling` | `scripts/make-icon.swift`, `scripts/build-app.sh`, `scripts/make-dmg.sh`, `scripts/snapshot.sh`, `Artwork/`, `Support/Info.plist` |
| docs | `work/docs` | `README.md`, `PARITY.md`, `CHANGELOG.md`, `docs/architecture.md` |

Each agent works only inside its own sandbox package. Parent copies the files into the tree
afterwards; therefore **no file may be written twice by two agents**, and no agent may edit the
shared files.

## Product requirements (all agents: read this)

Feature parity with LanScan (App Store id472226235):

1. Discover every device in the local subnet by ARP + TCP sweep; IPv4 and IPv6 (link-local,
   temporary, global), interface auto-detection.
2. Columns: IPv4, IPv6 local, IPv6 global, MAC, Hostname, Ping, Vendor, Identification (NDI),
   Ports, Last seen, Comments, SMB name/domain, DNS name, mDNS name.
3. Ping state: green = ICMP echo answered, amber = no ICMP but present (ARP/NDP/open port),
   red = silent. Latency in the details pane, tooltip on every dot.
4. Names from DNS (reverse), mDNS/Bonjour and SMB/NetBIOS; editable custom name and comments
   persisted across launches, keyed by MAC.
5. Vendor from the IEEE OUI table (MAC) plus NDI brand/model from Bonjour TXT records
   (`_device-info`, `_airplay`, `_raop`, `_googlecast`, `_ipp`, `_hap`, `_companion-link`).
6. TCP port scan: common, top-1000, 1–1024, all 65535, custom list. Progress and cancellation.
7. Search with `-exclusion` and `"exact phrase"`, live filtering.
8. Sortable table, show/hide and reorder columns (persisted), row selection.
9. Export CSV / TSV / PSV of the visible columns.
10. Saved scan ranges, interface picker, arbitrary start/end range, single address.
11. Public IP / ISP / country footer for the local network (best effort, offline-safe).
12. Dark-first professional UI; light mode must not be broken.

## Design language

- macOS window, `.hiddenTitleBar`, custom 62 pt toolbar, monospaced addresses, 24 pt rows,
  336 pt inspector with a 1 pt divider, 28 pt status bar. Everything aligned to that grid.
- Palette from `Theme`. No stock `NavigationSplitView` sidebar; the window is table + inspector.
- SF Symbols only, no emoji in chrome. Dense, calm, "pro network tool" — think LanScan's
  layout with the polish of a paid Mac app: subtle gradients, hairline separators, soft
  status halos, generous whitespace in the inspector, no heavy borders.
- Every control needs a tooltip, a keyboard shortcut where it makes sense, and a sensible
  disabled state.

## Definition of done per agent

- `swift build` clean, `swift test` green where the agent owns a testable library.
- No force-unwrapped optionals on network input, no crashes on empty/malformed data.
- UI agents: render PNG snapshots (`--snapshot <path>`) of every new surface with demo data,
  look at them with the vision tool, iterate until they are visually clean. Report the PNG
  paths in the final answer.
- Report: files written, public API signatures, what was verified how, known gaps.
