# Feature parity with LanScan

This document compares NetScope 1.0.0 with the feature list published for LanScan
(iwaxx Sarl, Mac App Store id472226235). The LanScan bullets are quoted verbatim from the
App Store description, grouped under the four headings that description uses. They are quoted
for factual comparison only; NetScope is an independent implementation and shares no code,
assets or branding with that product.

Status vocabulary:

- **Implemented** — the capability exists and behaves as described.
- **Differently** — the capability exists but is produced or presented by other means, or
  covers a narrower set of inputs.
- **Not implemented** — the capability is absent.
- **Planned** — specified but not yet in the source tree.

Status was assessed against the 1.0.0 source tree. Of the twelve bullets, nine are implemented,
two are implemented differently, and one is not implemented.

## DISCOVER

| Feature (LanScan) | NetScope status | How it works in NetScope | Notes |
|---|---|---|---|
| "Scans your local network with ARP, or any IP range you choose, from one address to a whole subnet" | Implemented | The kernel ARP cache is dumped through `sysctl(NET_RT_FLAGS, RTF_LLINFO)`; the scan range comes from the selected interface's subnet, an inclusive start–end range, or a single address. Every address in range is also probed over TCP, which primes the ARP cache for hosts that answer with RST or SYN-ACK. | NetScope reads the ARP table, it does not inject ARP requests (that needs root). See [Limitations](README.md#limitations). Ranges are capped at 65,536 addresses; a larger range must be split. |
| "Detects Wi-Fi, Ethernet and virtual interfaces automatically" | Implemented | `getifaddrs` enumerates interfaces with addresses; `SystemConfiguration` identifies the primary service so the active interface is pre-selected and labelled (Wi-Fi, Ethernet, Thunderbolt Bridge, iPhone USB). | Loopback is listed as its own entry. Interfaces with no address at all, and address-less pseudo interfaces (`anpi`, `gif`, `stf`, `utun` without an address), are omitted. `utun` tunnels are labelled "VPN" and `awdl`/`llw` "AirDrop", because scanning them only reaches the tunnel or peer link. |
| "Shows IPv4, link-local and global IPv6 addresses, MAC address and vendor" | Implemented | IPv6 comes from the NDP neighbour table (`AF_INET6`, `RTF_LLINFO`) and is correlated to the IPv4 row by MAC, with link-local and global addresses in separate columns. MAC is normalised to lower-case colon form. Vendor is looked up in the bundled IEEE OUI table (40,647 prefixes). | Global IPv6 is often empty in practice: many hosts use privacy addresses and never appear with one in the neighbour cache. Locally administered (randomised) MACs are shown with a hint and have no vendor. |

## IDENTIFY

| Feature (LanScan) | NetScope status | How it works in NetScope | Notes |
|---|---|---|---|
| "Names from DNS, mDNS (Bonjour) and SMB (Windows)" | Implemented | Reverse DNS via `getaddrinfo` with `NI_NAMEREQD`; mDNS through the `dns_sd` API for `_device-info`, `_airplay`, `_raop`, `_googlecast`, `_ipp`, `_ipps`, `_printer`, `_hap`, `_companion-link`, `_smb`, `_workstation`, `_ssh`, `_http`, `_nfs` and `_afpovertcp`; NetBIOS name service query (NBSTAT, UDP 137) for the SMB name and workgroup. | The three names are kept in separate columns and are never overwritten by each other. Display precedence in the Hostname column is: user name, mDNS, SMB, DNS, identification, vendor. Reverse DNS uses whatever resolver macOS is configured with, including `.local` via mDNS. |
| "Brand and model of the devices that announce it: Apple TV 4K, HomePod, printers, smart TVs, Android phones… (NDI)" | Differently | Implemented for Bonjour/NetBIOS-announcing devices; no model is inferred otherwise. Bonjour TXT records are parsed: Apple `model=`/`am=` identifiers are mapped through a bundled Apple model table, printers contribute their `ty=` (or `usb_mdl`/`product`), Chromecast its `md=`/`fn=`, HomeKit its `md=`/`model=` plus category. When several services describe the same address, the highest-priority record wins (`_device-info`, then `_airplay`, `_raop`, `_googlecast`, `_hap`, printer). | Exactness depends on what the device publishes. Apple devices, printers, Chromecast and HomeKit accessories are named precisely; a device with no model in its TXT record gets an empty Identification cell, not a guess. LanScan presents the same categories as a headline feature and gates it behind a purchase; NetScope has no gate but a smaller model table. |
| "This Mac shows its own model at once" | Differently | The local address is a candidate from the start: the row is flagged `isSelf`, labelled "This Mac", given the interface MAC, both IPv6 addresses, the computer name, the interface vendor and an online state as soon as the candidate list is built, before name resolution runs. NetScope 1.0.0 does not read `hw.model`, so the hardware model string itself is not shown. | The row is immediate and correctly identified as this machine, but the model identifier is a gap. `DeviceModels` already maps Apple hardware identifiers, so closing it is a small follow-up rather than a design change. |

## MONITOR

| Feature (LanScan) | NetScope status | How it works in NetScope | Notes |
|---|---|---|---|
| "Green, red or yellow dot: answers ping, doesn't, or is present without ping" | Implemented | Green = ICMP echo reply; amber = no ICMP reply but the host is evidenced by an ARP/NDP entry or an open TCP port; red = no evidence at all. The state carries the evidence that produced it (`LastHeardVia`), shown in the inspector and in the dot's tooltip. | Amber is the normal state for firewalled macOS and Windows hosts, printers and IoT devices. A host that has just gone to sleep keeps its last-known state until the next scan. |
| "Last Seen: when each device is last heard" | Implemented | Each successful probe updates `lastSeen` and the evidence type. The column renders relative time ("now", "42s ago", "3h ago") and an absolute date after 24 hours. First and last seen are persisted per MAC, so the value survives a relaunch even if the device is currently absent. | Timestamps are wall-clock and are not adjusted when the system clock changes; the inspector shows the absolute timestamp. |
| "TCP port scan of any device: most common 1000, all 65535 or your own list" | Implemented | Connect-scan presets: common (68 curated ports), top 1000, 1–1024, all 65535, and a custom list of ports (deduplicated, sorted, out-of-range values dropped). Runs during a scan or on demand for the selected host, with progress and cancellation. | Implemented as `connect(2)`, not a SYN scan: no root, but also no stealth and no half-open detection. No UDP, no service-version probing. A full 65,535-port scan against a silent host takes minutes on Wi-Fi. |

## ORGANIZE

| Feature (LanScan) | NetScope status | How it works in NetScope | Notes |
|---|---|---|---|
| "Your own names, comments and URLs for each device, synced with iCloud between your Macs" | Not implemented (local JSON store) | Custom name and comments are editable in the inspector and persisted in `~/Library/Application Support/NetScope/state.json`, keyed by normalised MAC address so a new DHCP lease keeps the annotation. There is no per-device URL field and no iCloud sync. | Deliberate: no iCloud entitlement, no account, no network dependency for stored data. The JSON file is human-readable, can be copied between Macs by hand, and is safe to put under version control. |
| "Details pane, search with -exclusions and \"exact phrases\"" | Implemented | A 336 pt inspector shows the primary IPv4 and IPv6 addresses, all names, vendor, identification, latency, open ports, last seen, interface and the annotation fields. Search filters live with AND-combined terms, `-term` exclusion and `"exact phrase"` quoting. | Search covers names, vendor, identification, addresses, MAC, comments, ports and services. No field qualifiers in 1.0.0. |
| "Show, hide and reorder columns, export to CSV, TSV or PSV" | Implemented | **View → Columns** toggles visibility; the columns sheet reorders by drag. Visibility is stored in `UserDefaults` as a view preference. Export writes the visible columns in display order, in the current sort order, as CSV (RFC 4180), TSV or PSV. | Export is UTF-8 without BOM, LF line endings, ISO 8601 dates, ports joined with `, `; RFC 4180 quoting applies to all three formats. Hidden columns are excluded, which is the point of exporting "the view". |

## What LanScan does better

- **iCloud sync.** Names, comments and URLs follow you between Macs. NetScope stores them
  locally only; moving them means copying a file.
- **A per-device URL field.** Useful for linking a device to its admin page or asset record.
  NetScope has name and comments only.
- **NDI breadth.** LanScan identifies more third-party devices, including equipment that never
  announces a model. NetScope's identification is exact only where a Bonjour TXT record provides
  a model.
- **Distribution.** LanScan ships through the App Store with Developer ID signing and
  notarisation. NetScope 1.0.0 is built ad hoc from source; distributing it to other Macs
  requires your own signing identity and notarisation to avoid Gatekeeper prompts.
- **Field maturity.** LanScan has shipped for years and has absorbed the oddities of consumer
  networks. NetScope 1.0.0 is a first release; expect edge cases around captive portals,
  multi-homed Macs and unusual VPN topologies to be less polished.

## What NetScope does differently

- **No in-app purchase, no per-device limits.** LanScan is free with a paid unlock that reveals
  names, IPv6 addresses and NDI beyond four devices. NetScope has no tiers, no unlock and no
  nag.
- **No account or cloud dependency.** Nothing to sign into; the app works offline on an
  isolated LAN.
- **Plain-JSON state.** Annotations and saved ranges live in one readable file that can be
  diffed, backed up or edited; only view preferences go to `UserDefaults`.
- **More port presets.** Common and 1–1024 in addition to top 1000, all 65535 and custom.
- **Ranges beyond a subnet.** Start–end and single-address scans, and saved ranges that carry
  their port preset and timeout.
- **Public network footer.** Public IP, ISP, country and ASN for the current network, optional
  and cached, with no scan data sent.
- **Open source, auditable egress.** One repository, no binary blobs beyond the OUI table, and
  a documented list of every outbound request in
  [docs/architecture.md](docs/architecture.md#privacy-and-network-egress).

## Features present in NetScope but absent from LanScan's list

These are not parity claims; they are additions, listed so the comparison is complete.

| Feature | Where |
|---|---|
| Saved scan ranges with full configuration | scan setup sheet |
| Scan cancellation with progress for sweep and port scan | toolbar, status bar |
| Last-heard evidence per host (`ping`, `ARP`, `NDP`, `TCP`, `mDNS`) | inspector |
| Locally administered MAC detection | vendor column hint |
| Copy IPv4 to clipboard | `⌘C` |
| Public IP / ISP / country footer | status bar |
| Dark and light appearance with generated snapshots | `scripts/snapshot.sh` |

## Notes on this revision

What was checked against the source tree when this document was written:

- `LiveScanService` and every `NetScopeKit` type named above exist and match the described
  behaviour; the menu shortcuts in `MenuCommands` match the README table.
- The app ships with the live service: `NetScopeApp` selects `LiveScanService` and only falls
  back to `DemoService` with `--demo` or `NETSCOPE_DEMO=1`. A release launch scans the local
  subnet automatically and streams real hosts into the table.
- Build tooling is at the repository root (`Makefile`, `scripts/build-app.sh`,
  `scripts/make-dmg.sh`, `scripts/snapshot.sh`, `Support/Info.plist`). `make app` produces
  `build/NetScope.app`; `make dmg` produces a signed disk image with a SHA-256.
- The main window presents every sheet: scan configuration, columns, help and the About window
  (app menu → About NetScope). The About window reports the build stamp, the size of the bundled
  tables, and offers Copy diagnostics and Show data folder.
- `--snapshot-live` / `--snapshot-live-light` render the window from a real scan, which is how
  `docs/screenshots/window-dark.png` and `window-light.png` were produced; `--snapshot-about`
  renders the About window with the bundled icon.
- Still open: there is no UI control to disable the public-IP lookup, and `PortPreset.custom`
  works in the engine but the setup sheet offers only the predefined presets. NDI has no
  inference fallback: identification comes only from Bonjour TXT records, so a device that
  publishes no model shows an empty Identification cell.
- Automated coverage: 143 tests across `AddressRegression`, `ARPTable`, `HostStore`,
  `Interfaces`, `ExportWriter`, `NeighborTable`, `NetScopeKit`, `Ping`, `PortCatalog`,
  `PortScanner`, `PublicInfoClient`, `Resolver`, `SearchQuery`, `SubnetMath`, `TCPSweep`,
  `Vendors` and a live `LiveScanTests`. Six network tests skip under `CI=1`. See
  [docs/testing.md](docs/testing.md#what-is-unit-tested).
