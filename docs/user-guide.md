# NetScope user guide

This guide walks through a first scan and then explains each control. It assumes NetScope 1.0.0
on macOS 15 or later.

## 1. Install and first launch

NetScope is delivered as `NetScope.app`. Drag it to `/Applications` (or run it from `build/`
if you built it yourself) and open it.

On the first scan, macOS asks whether NetScope may find and connect to devices on your local
network:

> "NetScope" would like to find and connect to devices on your local network.

Choose **Allow**. The prompt is a system privacy gate introduced in macOS 15, not a NetScope
dialog; the scan cannot see the LAN without it.

If you missed the prompt, or denied it:

1. Open **System Settings → Privacy & Security → Local Network**.
2. Switch NetScope on.
3. Quit NetScope completely (`⌘Q`) and open it again, then scan.

An app rebuilt from source and running from a different path may appear as a second entry in
that list. Enable the new one and remove the stale entry if you like.

## 2. The window

```
┌─────────────────────────────────────────────────────────────────────┐
│ toolbar: Scan · interface · range · search · ports · inspector     │ 62 pt
├───────────────────────────────────────────────┬─────────────────────┤
│ host table                                    │ inspector           │
│ IPv4  Hostname  Ping  Vendor  ID  Ports  Seen │ addresses, names,   │ 336 pt
│ …                                             │ vendor, NDI, ports, │
│                                               │ notes               │
├───────────────────────────────────────────────┴─────────────────────┤
│ status bar: counts · progress · public IP / ISP / country           │ 28 pt
└─────────────────────────────────────────────────────────────────────┘
```

The table is the primary surface. The inspector follows the selection. The status bar shows
what the current scan is doing and, optionally, information about the network as seen from the
outside.

## 3. Choosing an interface and range

The interface picker in the toolbar lists every interface that has an address, with the primary
service (Wi-Fi, Ethernet, Thunderbolt Bridge, iPhone USB) pre-selected. Loopback appears at the
bottom of the list and is not selected by default.

Next to it, **File → Scan Range…** opens the scan setup sheet, which offers:

| Option | Meaning |
|---|---|
| **This subnet** | The subnet of the selected interface, network and broadcast excluded |
| **Custom range** | Start and end address, inclusive, for example `192.168.1.1` to `192.168.1.254` |
| **Single host** | One address, useful with a full port scan |

Saved ranges appear in the scan setup sheet (see [section 11](#11-saved-ranges)).
A scan is capped at 65,536 addresses; larger ranges must be split into several scans.

Start a scan with the **Scan** button, `⌘↩`, or `⌘R`, which starts a scan or stops a running
one. The status bar shows the phase and a progress rail; `⌘.` stops the scan. Stopping keeps
the hosts found so far.

## 4. Reading the table

Every row is one IPv4 address, with any IPv6 addresses for the same MAC attached to it. A device
with one IPv4 address and several IPv6 addresses is one row; a device that holds two IPv4
addresses appears twice, once per address.

| Column | What it shows | Notes |
|---|---|---|
| IPv4 | Dotted quad | Empty for IPv6-only devices |
| IPv6 local | `fe80::…` link-local address | Truncated in the cell; full value in the inspector |
| IPv6 global | Routable or ULA address | Often empty; see troubleshooting |
| MAC | Hardware address, lower-case colon form | Randomised (locally administered) addresses have no vendor |
| Hostname | Best available name | User name > mDNS > SMB > DNS > identification > vendor |
| Ping | State dot | See [section 5](#5-ping-states) |
| Vendor | IEEE registrant for the MAC prefix | Empty for locally administered MACs |
| Identification | Brand and model (NDI) | From Bonjour; empty when the device announces nothing |
| Ports | Open ports found in the last port scan | Four shown, remainder as `+N` |
| Last seen | When the device was last proven present | Relative, absolute after 24 hours |
| Comments | Your note | Editable in the inspector and from the row's context menu |
| SMB name | NetBIOS name | Domain in the inspector |
| DNS name | Reverse-DNS name | The raw PTR answer |
| mDNS name | Bonjour hostname, e.g. `appletv.local` | From A/AAAA records |

Sort by clicking a header; click again to reverse. The sort order applies to export as well.

## 5. Ping states

| Dot | State | Meaning |
|---|---|---|
| Green | Responds to ping | An ICMP echo reply arrived. Latency in the inspector. |
| Amber | Present, ping blocked | No ICMP reply, but the device is in the ARP/NDP table or answered on a TCP port. It is there; it just does not answer ping. |
| Red | No response | No ICMP reply and no other evidence in this scan. The device may be asleep, firewalled with DROP rules, or gone. |
| Grey | Not checked | The row has not been probed yet, or probing was disabled. |

Amber is normal. macOS, Windows with the firewall on, printers and most IoT devices do not
answer ICMP. Hover a dot to see the evidence that produced the state (`Ping`, `ARP`, `NDP`,
`TCP`).

## 6. Editing names and comments

Select a host and edit **Name** and **Comments** in the inspector, then confirm the edit. The
change is written to the state file immediately and re-applied on every scan.

- A custom name wins over every discovered name and survives rescans, relaunches and DHCP lease
  changes, because annotations are keyed by MAC address.
- Clearing the name restores the discovered name; clearing the comment removes it.
- Double-clicking a row opens its details in the inspector; the row's context menu offers
  **Edit Name…** and **Add Comment…**.
- Annotations for devices that are currently absent remain in the state file; the host reappears
  with its name when it returns.

## 7. Port scanning

Two ways to scan ports:

1. **During a scan** — enable **Port scan** in the scan setup sheet and pick a preset. Every
   host found in the scan gets the same preset.
2. **On demand** — select a host and use **Scan → Scan Ports for Selection**, then choose a
   preset. Only that host is scanned.

| Preset | Ports |
|---|---|
| Common | 68 curated ports (file sharing, web, mail, printers, screen sharing, common IoT) |
| Top 1000 | The 1000 most frequently open ports |
| 1 – 1024 | Every privileged port |
| All 65535 | Every port; slow on Wi-Fi, minutes per silent host |
| Custom | A list of port numbers, deduplicated and sorted |

The scanner supports a custom port list (`PortPreset.custom`); the 1.0.0 setup sheet exposes the
four predefined presets, so a custom list currently requires the API rather than the UI.

A full-range scan against a host that silently drops packets takes as long as the timeout allows
per port; lower the timeout in the scan setup sheet if you need speed more than certainty.

An on-demand scan replaces the Ports column for that host with the fresh result. Ports found
during a full scan are merged across that run, and shown together.

## 8. Searching

Type in the search field (`⌘F`) to filter live.

| Query | Result |
|---|---|
| `apple` | Hosts whose name, vendor, model, address, MAC or comment contains "apple" |
| `apple tv` | Hosts matching both terms |
| `-printer` | Everything except hosts matching "printer" |
| `"living room"` | Hosts containing the exact phrase |
| `-printer -"guest"` | Both exclusions |

Matching ignores case and diacritics. There are no field qualifiers in 1.0.0. Clearing the field
restores the full list. Search applies to the table and to export.

## 9. Columns

**View → Columns** lists every column; toggle visibility there. The order can be changed by
dragging in the columns sheet. The layout is stored in the app's preferences and restored on
the next launch.

Hidden columns are excluded from export, which is how you produce a narrow CSV without
post-processing. Reset to the default layout from the same sheet.

## 10. Exporting

**File → Export CSV…** (`⌘E`) writes CSV; **File → Export As** offers TSV and PSV. All three
write the current view:

- one row per host that passes the current search,
- in the current sort order,
- with only the visible columns, in display order.

Choose CSV, TSV or PSV in the save panel. The file is UTF-8 without BOM, LF line endings, ISO
8601 dates, ports joined with `, ` inside their cell. CSV quoting follows RFC 4180, so commas
and quotes inside comments are safe.

## 11. Saved ranges

**File → Scan Range…** opens the scan setup sheet. Configure a range there, then use **Save
range** to store it under a name. Saved ranges are listed in the sheet; pick one to restore all
of its settings, then scan.

Ranges are stored in `state.json`. Deleting one does not affect annotations.

## 12. Public IP footer

The status bar can show the public IP, ISP, country and ASN of the current network. It is
fetched on the first scan and cached in memory for ten minutes; click it to copy the address.
The footer is optional and can be switched off in the app's settings.

Two requests are involved: `api64.ipify.org` for the address and `ipapi.co` for the ISP and
country. Neither carries scan data. With the footer off, NetScope makes no request outside your
LAN. See the privacy table in [architecture.md](architecture.md#privacy-and-network-egress).

## 13. Scan setup

**File → Scan Range…** opens the setup sheet that applies to the next scan:

| Setting | Effect |
|---|---|
| Interface | Which interface and subnet to scan |
| This subnet / Custom range / Single host | Range mode; custom range takes start and end, single host takes one address |
| Resolve names | Reverse DNS, Bonjour and NetBIOS (turn off for a pure address sweep) |
| Identify devices | Bonjour TXT parsing for brand and model (NDI) |
| Scan TCP ports | Whether a scan also scans ports, and with which preset |
| Timeout | Per-probe timeout in milliseconds; lower is faster, higher is more reliable on Wi-Fi |
| Saved ranges | Store the current setup or load a stored one |

## 14. Keyboard shortcuts

`⌘R` starts a scan or stops a running one, `⌘↩` starts, `⌘.` stops, `⌘F` focuses search, `⌘A`
selects all, `⌘C` copies the selected IPv4 address, `⌘E` exports CSV, `⌥⌘I` toggles the details
pane, `⌘?` opens help. The full table is in the [README](../README.md#keyboard-shortcuts).

## 15. Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| **Scan finishes with zero hosts** | Local Network permission not granted, or the wrong interface selected | System Settings → Privacy & Security → Local Network → enable NetScope → relaunch. Check the interface picker shows the interface carrying your subnet. |
| Zero hosts on a VPN | The primary interface is a `utun` tunnel that does not carry the LAN | Pick the physical interface (`en0`) explicitly, or disconnect the VPN. |
| **All dots red** | Hosts block ICMP and did not answer any of the ten discovery ports | Red means no evidence at all. Check `arp -an` in Terminal — if the MAC is there, the host should be amber on the next scan. Otherwise the device is asleep, dropping packets, or not on this segment. |
| Some known devices never appear | They silently drop the ten discovery probes and are not in the ARP cache | Make the device talk — open its admin page, print to it, or port-scan its known address — then scan again. Discovery does not widen with the port preset; the preset only applies to hosts already found. |
| **Vendor column empty** | Locally administered (randomised) MAC, or a prefix newer than the bundled table | Nothing to fix for randomised MACs; rebuild to refresh `oui.json` for new prefixes. |
| **Names missing** | Reverse DNS not configured for the subnet, mDNS blocked, NetBIOS disabled | Check with `dig -x <ip>` and `dns-sd -B _airplay._tcp local.`. Verify "Resolve names" is on. Many devices simply publish no name. |
| **IPv6 columns empty** | No IPv6 on the network, privacy addresses, or the device does not announce over Bonjour | Expected in most home networks. `ndp -an` shows what the kernel actually knows. |
| **Scans are slow** | Full port preset, high timeout, or Wi-Fi with many silent hosts | Use Common or Top 1000 during discovery and port-scan individual hosts on demand; lower the timeout. |
| **Identification empty** | The device announces no model over Bonjour or NetBIOS | Expected; the vendor column still identifies the maker. |
| **Permission prompt never appears** | The app was launched before, or the bundle changed | Toggle NetScope off and on in Local Network settings, or relaunch after moving the app to a stable path. |
| **Two NetScope entries in Local Network** | A rebuilt bundle at a different path | Enable the current one; remove the old app. |
| **Export is missing columns** | Columns are hidden | View → Columns, or accept that export follows the view. |

## 16. Your data

| Path | Contents |
|---|---|
| `~/Library/Application Support/NetScope/state.json` | Annotations (name, comments, first/last seen), saved ranges, last scan configuration |
| macOS preferences for `de.zopyx.netscope` | Column visibility and order, inspector visibility |

The file is plain JSON and safe to inspect, copy to another Mac, or put under version control.
NetScope writes it atomically; a file that cannot be decoded is copied to `state.corrupt.json`
and the app starts with empty annotations rather than overwriting your data.

To reset the app completely, quit it and delete that folder. Scans themselves are not stored:
NetScope shows the network as it is now, not a history.
