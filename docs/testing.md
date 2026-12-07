# Testing

NetScope is verified at three levels: unit tests over the logic in `NetScopeKit`, a handful of
socket-level cases that need a live stack, and visual review of rendered snapshots. `swift test`
runs the unit suites.

## Running the tests

```sh
swift test                            # all suites
swift test --filter SearchQueryTests  # one suite
swift test --filter testQuotedPhrase  # one case
swift test --parallel                 # suites in parallel
swift test -c release                 # optimised build
```

Requirements: macOS 15+, Swift 6 toolchain. No fixtures are downloaded, no entitlements are
needed, and a machine without a LAN connection runs the suite green (the one gateway probe
skips itself, see below).

## What is unit-tested

The suites live in `Tests/NetScopeKitTests/` and exercise `NetScopeKit` without a window and
without touching the user's data.

| Suite | Covers |
|---|---|
| `ExportWriterTests` | Header order equals the requested column order; RFC 4180 quoting for delimiters, quotes and newlines; inner quotes doubled; TSV and PSV delimiters; ping wording; unknown column ids export empty; an empty host list still writes a header. |
| `HostStoreTests` | Encode → decode round-trip across store instances; an IPv4-keyed annotation is found after the MAC is learned; lenient decoding of unknown fields and missing values; a corrupt file is backed up and ignored; saved ranges and last configuration; `clearAll`; `touch` does not overwrite a user name; concurrent writes leave exactly one file. |
| `PortCatalogTests` | Top-1000 shape (count, uniqueness), common preset sanity, preset expansion, service names, labels, every top-1000 port has a name. |
| `PortScannerTests` | Loopback IPv4 and IPv6 scans, unroutable address yields nothing, invalid address returns empty and still completes progress, link-local scope suffix accepted, prompt cancellation, duplicate and invalid ports ignored. |
| `PublicInfoClientTests` | Merging of both endpoints; IPv4 from ipify fills a missing field; only ipapi succeeding; both failing returns nil; garbage bodies return nil; successful result is cached; ISP name parsing. |
| `SearchQueryTests` | Empty query matches all; terms are conjunctive; exclusion; quoted phrase; quoted exclusion; MAC, port, address and vendor matching; case and diacritic folding; unterminated quote tolerated; equality. |
| `VendorsTests` | The bundled `oui.json` loads; known prefix resolves; locally administered MAC returns nil; malformed and unknown input; prefix suggestions; the shared instance is stable. |
| `SmokeTests` | The shared model surface compiles and links against the library. |

Coverage gaps, tracked as work rather than asserted here: `Address`/`SubnetMath` arithmetic,
`DeviceModels`, `BonjourNDI` TXT parsing, `NetBIOS` packet parsing, and `HostStore` schema
migration beyond the version-1 shape.

## What needs a live stack

These cannot be made meaningful with fixtures and are either part of the unit suites with an
explicit skip, or verified manually:

| Area | How it is checked |
|---|---|
| TCP connect to a real listener | `PortScannerTests` binds loopback listeners and asserts open/closed results on `127.0.0.1` and `::1`. |
| A host on the actual LAN | `PortScannerTests.testGatewayScanIntegration` probes `192.168.0.1` and calls `XCTSkip` when the gateway is unreachable or answers nothing. |
| Interface enumeration | Manual: `ifconfig`, then compare with the interface picker. |
| ARP/NDP decoding against the running kernel | Manual: `arp -an`, `ndp -an`, then compare with the table. |
| ICMP latency and timeouts | Manual: `ping -c 1`, compare with the inspector. |
| Reverse DNS, Bonjour, NetBIOS | Manual: `dig -x`, `dns-sd -B`, see the reproduction steps below. |

A separate gated live suite (`NETSCOPE_LIVE_TESTS=1`) is planned; until it exists, the manual
procedure in the next section is the record for these areas, and no release is tagged without
running it on a real network.

## The hermetic rule

Unit tests must be reproducible on a locked-down machine, in CI, and on a Mac with no LAN.
Concretely:

1. **No external network.** Loopback is allowed for socket tests; nothing sends traffic to a LAN
   or internet address except the gateway probe, which skips when unreachable.
2. **No user state.** `HostStore` is constructed with an explicit directory under
   `FileManager.default.temporaryDirectory`, unique per test. No test reads or writes
   `~/Library/Application Support/NetScope/`.
3. **No reliance on installed tools.** Unit tests do not launch `/sbin/ping` or `/usr/sbin/arp`;
   their parsers are internal and are tested with recorded output strings.
4. **No wall-clock assertions.** Relative strings ("3h ago") are not asserted; fixed dates are
   compared through their ISO 8601 rendering.
5. **No sleeps for synchronisation.** Tests await values or continuations; a timeout exists only
   to fail fast, never to make a test pass.
6. **Deterministic fixtures.** Fixed dates, fixed MAC addresses, fixed host lists, fixed column
   order.

## Reproducing a scan manually

When a scan result looks wrong, compare NetScope against the underlying tools. Run these in
order on the same Mac, same interface:

```sh
# 1. What does the kernel know right now?
arp -an
ndp -an

# 2. Is the target reachable at all?
/sbin/ping -c 1 -W 700 192.168.1.50

# 3. Does it answer on any port NetScope probes?
nc -z -G 1 192.168.1.50 80 443 22 445 62078

# 4. What does it announce?
dns-sd -B _airplay._tcp local.
dns-sd -B _googlecast._tcp local.
dns-sd -L "Living Room" _airplay._tcp local.    # then read the TXT record

# 5. What does reverse DNS say?
dig -x 192.168.1.50 +short
```

Expected mapping to the UI:

| Observation | NetScope column |
|---|---|
| `arp -an` has the IP with a MAC | host appears, Ping amber at minimum, Vendor filled |
| `ndp -an` has a link-local entry | IPv6 local column |
| `ping` replies | Ping green, latency in inspector |
| `nc -z` succeeds | port in the Ports column |
| `dns-sd` shows the service | Hostname (mDNS), Identification, Bonjour services in inspector |
| `dig -x` returns a name | DNS name column |

If `arp -an` is empty for the whole subnet, the scan cannot find silent hosts — that is the
documented unprivileged limitation, not a bug. Prime the cache with a port sweep, then re-read.

The debug binary can exercise the non-network paths from a terminal:

```sh
.build/debug/NetScope --self-test                          # parser and demo-service self-check
.build/debug/NetScope --snapshot build/snapshots/probe.png # demo data, no network
```

## Snapshot verification

Every UI surface is rendered off-screen and inspected before release. `--snapshot` and
`--snapshot-light` use the deterministic `DemoService` fixtures; `--snapshot-live` and
`--snapshot-live-light` run a real scan first, which is how the window shots in
`docs/screenshots/` are produced. `--snapshot-about` renders the About window with the bundled
icon.
The data set is fixed — online, ping-blocked and offline hosts, long and short names, IPv4 and
IPv6, several vendors and port sets — so column widths and truncation are exercised.

```sh
scripts/snapshot.sh
```

`scripts/snapshot.sh` builds the app (unless `--no-build`), then runs the binary once per
appearance. Each flag renders one variant and exits; the process never opens a window and never
scans.

```sh
.build/release/NetScope --snapshot       build/snapshots/dark.png    # dark, demo hosts
.build/release/NetScope --snapshot-light build/snapshots/light.png   # light, demo hosts
.build/release/NetScope --snapshot-empty build/snapshots/empty.png   # empty state
.build/release/NetScope --snapshot-scanning build/snapshots/scan.png # progress state
.build/release/NetScope --self-test                                   # parser self-check
```

The script writes `dark.png` and `light.png`; copy them to `window-dark.png` / `window-light.png`
for the README. The renderer draws the main window (table + inspector + status bar) at 2× into
the given path and prints `snapshot <w>x<h> @2x → <path>`. Because it uses `DemoService`, the
result is deterministic and does not need the local-network permission. The script exits 0 with
a warning if the binary does not implement the snapshot flags, so it cannot break a build.

Review checklist for each snapshot:

- No clipped or truncated text in headers or cells; ellipsis only where intended.
- Ping dots aligned on the text baseline, all three colours legible in both appearances.
- Inspector fields aligned, no wrapped values colliding with the divider.
- Toolbar controls at consistent height, disabled states visibly distinct.
- Light mode is not an inverted dark mode: separators, text and dots keep their contrast.

Snapshots are release artifacts, not fixtures; they are regenerated rather than compared pixel
by pixel, because font rasterisation differs between macOS versions.

## Known environment quirks

| Symptom | Cause | Handling |
|---|---|---|
| ARP table is empty on a VM | Virtualised NICs (VMware, Parallels, UTM) often use host-side NAT that never populates the guest ARP cache | `ARPTable` falls back to parsing `/usr/sbin/arp -an` when the kernel table has no usable MAC; if that is empty too, only hosts answering TCP are found. |
| Ping column all red, ports open | `/sbin/ping` missing, not setuid, or blocked by a local firewall | `PingEngine` returns no reply; hosts with TCP evidence stay amber. Check `ls -l /sbin/ping`. |
| First scan returns zero hosts | Local Network permission not granted | See the user guide; no automated test can grant it. |
| Global IPv6 column empty | Privacy extensions, router not advertising, or no IPv6 | Expected; only announced addresses are shown. |
| Port scan much slower on Wi-Fi than Ethernet | Per-connection timeout dominates when hosts silently drop SYNs | Expected; the timeout is configurable. |
| Snapshot differs in size between machines | Display scale, font fallback | Rendered at 2× and reviewed by eye, not compared byte for byte. |
| Gateway probe skips on CI | The test assumes `192.168.0.1` is the local gateway | It calls `XCTSkip`, so the suite stays green; it is a manual signal, not a gate. |

## Not covered by automated tests

- Visual layout beyond the snapshot review.
- The local-network TCC prompt, which cannot be automated.
- Bundle creation, ad-hoc signing and Gatekeeper behaviour (`scripts/build-app.sh` is verified by
  running it, not by `swift test`).
- NDI accuracy against real consumer hardware, verified manually on a known network and recorded
  in the release checklist.
