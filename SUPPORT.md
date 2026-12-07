# Support

## Getting help

- **Documentation:** [README](README.md) for installation and features,
  [user guide](docs/user-guide.md) for a walkthrough,
  [architecture](docs/architecture.md) for the internals,
  [testing](docs/testing.md) for the test setup.
- **Questions and ideas:** open a
  [discussion or issue](https://github.com/zopyx/mac-lanscan/issues).
- **Bugs:** please use the bug report template and include the scan's phase text, the macOS
  version and the network type.
- **Security:** never in a public issue — see [SECURITY.md](SECURITY.md).

## Troubleshooting the usual suspects

| Symptom | Cause | What to do |
|---|---|---|
| Scan returns no devices | Local network permission denied | System Settings → Privacy & Security → Local Network → enable NetScope, then rescan |
| Every device is red | ICMP blocked and no TCP port in the discovery list answered | Widen the port preset, or check that the Mac is on the same subnet |
| MAC and vendor columns are empty | The kernel ARP/NDP cache is unreadable or empty — normal on virtualised NICs and some VPN interfaces | Scan from a physical Wi-Fi/Ethernet interface; see [Limitations](README.md#limitations) |
| Names stay empty | No DNS, mDNS or SMB responder on the network | Enable "Resolve names" in the scan configuration; `.local` names require Bonjour |
| Only some IPv6 addresses appear | Neighbours only enter the NDP cache after traffic | Scan with port probing enabled so traffic is generated for every host |
| Scan is slow | A large custom range or the "All 65535" port preset | Use the subnet preset and "Common ports" for everyday scans |

## Feature requests

Describe the device or network where NetScope falls short, not only the feature. Discovery and
identification heuristics are driven by real device behaviour — a captured Bonjour TXT record or
an `arp -an` excerpt is worth more than a specification.

## Commercial support

NetScope is provided as-is under the MIT License. There is no commercial support offering.
