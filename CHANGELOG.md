# Changelog

All notable changes to NetScope are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this
project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

Nothing yet.

## [1.0.0] - 2026-12-07

First public release. Native macOS LAN scanner, Swift 6 / SwiftUI, no third-party
dependencies, unprivileged.

### Added

**Discovery**

- Automatic interface detection for Wi-Fi, Ethernet, bridge and virtual interfaces, with the
  primary service selected and labelled.
- Scan ranges: the interface subnet, an inclusive start–end range, or a single address, capped
  at 65,536 addresses per scan.
- Device discovery from the kernel ARP and NDP tables combined with a TCP connect sweep and
  ICMP echo, so ping-blocked hosts are still found through TCP or neighbour evidence.
- IPv4, IPv6 link-local and IPv6 global addresses, the latter from the neighbour table and from
  Bonjour announcements.
- MAC normalisation and detection of locally administered (randomised) addresses.

**Identification**

- Reverse-DNS, Bonjour/mDNS and NetBIOS/SMB name resolution, each in its own column.
- Vendor lookup from a bundled IEEE OUI table with 40,647 prefixes and 20,160 vendor names.
- Brand and model identification (NDI) from Bonjour TXT records: Apple model identifiers,
  printer `ty`, Chromecast `md`/`fn`, HomeKit category and model. Devices that publish no model
  get an empty identification rather than a guess.
- Self-identification: the Mac running NetScope is flagged and named before probing finishes.

**App shell**

- Column headers are draggable (reorder), resizable (drag the trailing edge, double-click
  or the context menu resets), and never squeeze an address: IPv4, IPv6 and MAC columns have
  a hard minimum equal to the width of their longest value, and the table scrolls
  horizontally when the total exceeds the window.
- Custom 62 pt toolbar with a scan split button, centred range title and progress rail, and a
  search pill; sortable host grid with 24 pt rows, multi-selection and row context menus.
- Inspector with adaptive device glyph, inline editing of custom name and comments, port-scan
  presets, copyable fields and a public-network footer.
- Sheets for scan configuration (interface, range mode, name resolution, NDI, port preset,
  saved ranges), column visibility and order, and keyboard help.
- About window with the bundled icon, version and build stamp, live table statistics,
  documentation/issue/source links, *Copy diagnostics* and *Show data folder*.
- App icon drawn from source (`scripts/make-icon.swift`): dark glass squircle, radar sweep,
  detected device, baked shadow and rim light, ten verified icns slots.

**Correctness**

- One device, one row: an IPv6 neighbour whose MAC is missing from the ARP cache is folded
  into its IPv4 row by resolved name (and by MAC when the MAC is real), instead of appearing
  as a second, address-less entry. Hypervisor placeholder MACs (`02:00:00:00:00:00`,
  `00:00:00:00:00:00`) are never used as identity, and this Mac's own addresses are excluded
  from the neighbour list.

**Monitoring**

- Three-state ping column: green (ICMP reply), amber (present without ICMP, via ARP/NDP, an open
  port or Bonjour), red (no evidence), grey (not checked), with per-row evidence and latency in
  the inspector.
- Last-seen timestamps with relative rendering, plus first-seen persisted per device.
- TCP port scan with presets: common, top 1000, 1–1024, all 65535, and custom lists
  (`22,80`, `8000-8100`), during a scan or on demand for one host.
- Progress reporting and cancellation for discovery and port scanning.

**Organisation**

- Editable custom name and comments per device, persisted across launches and keyed by MAC
  address so DHCP changes keep the annotation.
- Sortable table; show, hide and reorder columns, persisted between launches.
- Live search with AND terms, `-exclusion` and `"exact phrase"` syntax.
- Export of the visible columns, in display and sort order, to CSV (RFC 4180), TSV or PSV.
- Saved scan ranges storing range, interface, timeout and port preset.
- Inspector with addresses, names, vendor, identification, latency, open ports, last seen,
  interface and annotation fields.
- Optional public IP / ISP / country / ASN footer, cached in memory for ten minutes and
  switchable off.
- Dark-first UI with a maintained light appearance; menu commands, keyboard shortcuts and
  tooltips throughout.

**Application**

- Single-file JSON state at `~/Library/Application Support/NetScope/state.json`, written
  atomically, with corrupt-file quarantine and schema versioning.
- Demo service and `--snapshot` mode that render the window to PNG without network access.
- Build tooling: `scripts/build-app.sh` (bundle and ad-hoc sign), `make dmg`, `scripts/snapshot.sh`.

### Changed

- Initial release; no changes since the pre-release builds.

### Known issues

- Without root, ARP requests cannot be injected. A device that silently drops the ten discovery
  probes and is absent from the ARP/NDP cache is not discovered; generating traffic to the device
  puts it in the cache for the next scan.
- NDI is exact only for devices that publish a model over Bonjour; a device that announces
  nothing gets an empty Identification cell, not a guess.
- No iCloud sync and no per-device URL field. Names and comments are local to the Mac.
- Global IPv6 is frequently empty because of privacy extensions and because many devices never
  expose a global address on the local link.
- A full 65,535-port scan is slow against hosts that drop packets silently.
- The app bundle is signed ad hoc. A copy on another Mac is quarantined by Gatekeeper until it is
  signed with a Developer ID and notarised, or the quarantine attribute is removed.
- On macOS 15 and later the first scan needs the Local Network privacy permission; until it is
  granted the scan returns no hosts.

[Unreleased]: https://example.invalid/netscope/compare/1.0.0...HEAD
[1.0.0]: https://example.invalid/netscope/releases/tag/1.0.0
