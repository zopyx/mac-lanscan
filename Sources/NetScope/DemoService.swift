import Foundation
import NetScopeKit

/// Demo implementation of `ScanServicing` used by `--demo`, the snapshots and the self test.
///
/// It streams a realistic household / small-office network so every surface (ping states,
/// vendors, IPv6, ports, comments) can be exercised without touching the real network.
actor DemoService: ScanServicing {
    static let shared = DemoService()

    // MARK: Interfaces

    static let sampleInterfaces: [InterfaceInfo] = [
        InterfaceInfo(name: "en0", displayName: "Wi-Fi",
                      ipv4: "192.168.0.168", netmask: "255.255.255.0", broadcast: "192.168.0.255",
                      ipv6LinkLocal: "fe80::102e:6bb3:8f1d:2a44",
                      ipv6Global: ["2a02:8070:8980:7700:3542:2f92:a091:34b3"],
                      mac: "58:10:1d:40:92:aa", isPrimary: true),
        InterfaceInfo(name: "en5", displayName: "USB 10/100/1000 LAN",
                      ipv4: "169.254.44.12", netmask: "255.255.0.0", broadcast: "169.254.255.255",
                      mac: "58:10:1d:40:92:ae"),
        InterfaceInfo(name: "lo0", displayName: "Loopback",
                      ipv4: "127.0.0.1", netmask: "255.0.0.0", broadcast: "127.255.255.255",
                      mac: nil, isLoopback: true),
    ]

    static let samplePublicInfo = PublicNetworkInfo(
        ipv4: "5.56.218.158",
        ipv6: "2a02:8070:8980:7700:3542:2f92:a091:34b3",
        isp: "Vodafone GmbH",
        organization: "Vodafone Deutschland GmbH",
        country: "Germany",
        countryCode: "DE",
        city: "Munich",
        asn: "AS3209")

    // MARK: Host fixture

    static let sampleHosts: [NetworkHost] = buildSampleHosts()

    private static func buildSampleHosts() -> [NetworkHost] {
        let now = Date()

        func host(_ ipv4: String,
                  _ mac: String,
                  _ vendor: String,
                  identification: String? = nil,
                  dnsName: String? = nil,
                  mdnsName: String? = nil,
                  smbName: String? = nil,
                  ping: PingState,
                  latency: Double? = nil,
                  ports: [Int] = [],
                  comments: String? = nil,
                  lastSeen seconds: TimeInterval = 30,
                  global: String? = nil,
                  isSelf: Bool = false,
                  services: [String] = []) -> NetworkHost {
            NetworkHost(ipv4: ipv4,
                        ipv6LinkLocal: linkLocal(for: mac),
                        ipv6Global: global,
                        mac: mac,
                        name: nil,
                        dnsName: dnsName,
                        mdnsName: mdnsName,
                        smbName: smbName,
                        smbDomain: nil,
                        vendor: vendor,
                        identification: identification,
                        ping: ping,
                        latencyMS: ping == .online ? latency : nil,
                        openPorts: ports,
                        comments: comments,
                        lastSeen: now.addingTimeInterval(-seconds),
                        lastHeardVia: ping == .online ? .ping : (ping == .noPing ? .arp : .none),
                        isSelf: isSelf,
                        services: services,
                        interfaceName: "en0")
        }

        return [
            host("192.168.0.1", "74:42:7f:68:64:c3", "AVM Audiovisuelles Marketing",
                 identification: "FRITZ!Box 7590", dnsName: "fritz.box",
                 ping: .online, latency: 1.2, ports: [53, 80, 443, 49000],
                 comments: "Router and gateway", lastSeen: 3, global: "2a02:8070:8980:7700:7642:7fff:fe68:64c3",
                 services: ["_http._tcp", "_https._tcp"]),
            host("192.168.0.9", "00:24:6d:01:08:65", "Weinzierl Engineering GmbH",
                 identification: "KNX IP Interface 730", ping: .online, latency: 2.4, ports: [3671],
                 comments: "KNX gateway – basement", lastSeen: 12),
            host("192.168.0.12", "00:0a:b3:02:76:16", "Fa. GIRA",
                 identification: "Gira X1", ping: .online, latency: 3.1, ports: [80, 443], lastSeen: 18),
            host("192.168.0.13", "00:0a:b3:35:20:bf", "Fa. GIRA",
                 identification: "Gira TKS-IP-Gateway", ping: .online, latency: 4.9, ports: [80], lastSeen: 26),
            host("192.168.0.15", "00:24:6d:02:ad:6d", "Weinzierl Engineering GmbH",
                 identification: "KNX IP Router 752", ping: .noPing, ports: [3671], lastSeen: 42),
            host("192.168.0.17", "40:d6:3c:78:52:2c", "Equitech Industrial(DongGuan)",
                 identification: "Energy meter", ping: .noPing, lastSeen: 65),
            host("192.168.0.18", "94:3c:c6:72:e2:9b", "Espressif Inc.",
                 identification: "ESP32-S3 module", ping: .online, latency: 8.7, ports: [80], lastSeen: 8),
            host("192.168.0.31", "f0:86:20:99:34:1c", "Arcadyan Corporation",
                 identification: "Arcadia set-top box", ping: .noPing, lastSeen: 120),
            host("192.168.0.33", "c8:69:cd:38:57:26", "Apple, Inc.",
                 identification: "Apple TV 4K", ping: .noPing, ports: [7000, 7100], lastSeen: 15,
                 services: ["_airplay._tcp", "_raop._tcp"]),
            host("192.168.0.34", "00:04:13:93:94:c3", "snom technology GmbH",
                 identification: "snom D785", dnsName: "snom-d785", ping: .online, latency: 12.0,
                 ports: [80, 443, 5060], lastSeen: 20),
            host("192.168.0.45", "6c:63:f8:6c:a8:20", "Ubiquiti Inc",
                 identification: "UniFi U6-Pro", ping: .online, latency: 5.2, ports: [22, 443], lastSeen: 9),
            host("192.168.0.46", "1c:6a:1b:ee:97:19", "Ubiquiti Inc",
                 identification: "UniFi Switch 8", ping: .online, latency: 5.8, ports: [22, 80], lastSeen: 9),
            host("192.168.0.47", "1c:6a:1b:ee:3b:be", "Ubiquiti Inc",
                 identification: "UniFi AP AC-Pro", ping: .noPing, lastSeen: 35),
            host("192.168.0.49", "a8:9c:6c:5e:ed:b8", "Ubiquiti Inc",
                 identification: "UniFi U6-Lite", ping: .online, latency: 6.0, ports: [22], lastSeen: 11),
            host("192.168.0.51", "d0:cf:13:0a:ea:f4", "Espressif Inc.",
                 identification: "ESP32-C6 sensor", ping: .online, latency: 9.3, ports: [80], lastSeen: 22),
            host("192.168.0.68", "1c:63:49:85:2a:2d", "Texas Instruments",
                 identification: "CC2652 Zigbee coordinator", ping: .online, latency: 11.5, lastSeen: 16),
            host("192.168.0.70", "dc:a6:32:ee:1c:11", "Raspberry Pi Trading Ltd",
                 identification: "Raspberry Pi 4 Model B", dnsName: "raspberrypi",
                 ping: .online, latency: 1.8, ports: [22, 80], lastSeen: 5),
            host("192.168.0.82", "58:63:56:23:72:51", "FN-LINK TECHNOLOGY LIMITED",
                 identification: "Smart plug", ping: .noPing, lastSeen: 48),
            host("192.168.0.86", "88:a2:9e:24:82:30", "Raspberry Pi (Trading) Ltd",
                 identification: "Home Assistant Green", dnsName: "homeassistant",
                 ping: .online, latency: 2.2, ports: [22, 443, 8123],
                 comments: "Home Assistant – runs the house", lastSeen: 4),
            host("192.168.0.123", "26:86:85:2a:2d:e3", "Espressif Inc.",
                 identification: "ESP32-CAM", ping: .offline, lastSeen: 2_700),
            host("192.168.0.126", "94:3c:c6:72:e2:98", "Espressif Inc.",
                 identification: "ESP32-S3 module", ping: .online, latency: 10.1, ports: [80], lastSeen: 28),
            host("192.168.0.147", "08:66:98:12:0b:5a", "Apple, Inc.",
                 identification: "HomePod mini", ping: .noPing, ports: [7000], lastSeen: 14,
                 services: ["_airplay._tcp", "_raop._tcp"]),
            host("192.168.0.153", "a0:85:e3:68:b6:5c", "Espressif Inc.",
                 identification: "ESP32-WROOM", ping: .noPing, lastSeen: 90),
            host("192.168.0.162", "ec:71:db:98:d9:18", "Reolink Innovation Limited",
                 identification: "Reolink RLC-810A", dnsName: "reolink-cam-1",
                 ping: .online, latency: 7.4, ports: [80, 554, 9000],
                 comments: "Garden camera", lastSeen: 6),
            host("192.168.0.168", "58:10:1d:40:92:aa", "Apple, Inc.",
                 identification: "MacBook Pro 14″ (M3 Pro)", dnsName: "macbook-pro",
                 ping: .online, latency: 0.4, ports: [22, 5900],
                 comments: "This Mac", lastSeen: 2,
                 global: "2a02:8070:8980:7700:3542:2f92:a091:34b3", isSelf: true,
                 services: ["_ssh._tcp", "_rfb._tcp"]),
            host("192.168.0.174", "70:3e:ac:11:07:2d", "Apple, Inc.",
                 identification: "iPhone 15 Pro", ping: .online, latency: 3.4, lastSeen: 7,
                 services: ["_companion-link._tcp"]),
            host("192.168.0.181", "90:dd:5d:12:44:8f", "Apple, Inc.",
                 identification: "Apple TV 4K", ping: .noPing, ports: [7000, 7100], lastSeen: 19),
            host("192.168.0.193", "00:80:77:31:01:07", "Brother Industries",
                 identification: "Brother HL-L2350DW", dnsName: "BRN8007773101",
                 ping: .online, latency: 5.6, ports: [515, 631, 9100],
                 comments: "Printer – study", lastSeen: 33, services: ["_ipp._tcp", "_pdl-datastream._tcp"]),
            host("192.168.0.201", "00:11:32:6e:9a:2b", "Synology Incorporated",
                 identification: "Synology DS920+", dnsName: "diskstation",
                 ping: .online, latency: 1.1, ports: [22, 139, 445, 5000, 5001],
                 comments: "NAS – Time Machine and media", lastSeen: 3,
                 global: "2a02:8070:8980:7700:211:32ff:fe6e:9a2b",
                 services: ["_smb._tcp", "_afpovertcp._tcp"]),
            host("192.168.0.233", "8c:85:90:0f:7a:11", "Samsung Electronics",
                 identification: "Samsung Smart TV", ping: .noPing, ports: [8001, 8002], lastSeen: 150),
        ]
    }

    /// FE80::/64 address in modified EUI-64 form, derived from the MAC.
    private static func linkLocal(for mac: String) -> String? {
        let digits = mac.filter(\.isHexDigit)
        guard digits.count == 12 else { return nil }
        var bytes: [UInt8] = []
        var index = digits.startIndex
        while index < digits.endIndex {
            let next = digits.index(index, offsetBy: 2)
            guard let byte = UInt8(digits[index..<next], radix: 16) else { return nil }
            bytes.append(byte)
            index = next
        }
        bytes[0] ^= 0x02
        return String(format: "fe80::%02x%02x:%02xff:fe%02x:%02x%02x",
                      bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5])
    }

    // MARK: ScanServicing

    private var isCancelled = false

    func interfaces() async -> [InterfaceInfo] { Self.sampleInterfaces }

    func publicNetworkInfo() async -> PublicNetworkInfo? { Self.samplePublicInfo }

    func scan(configuration: ScanConfiguration,
              onEvent: @escaping @Sendable (ScanEvent) -> Void) async throws {
        isCancelled = false
        let range = configuration.rangeDescription
        onEvent(.started(total: 254, range: range))
        onEvent(.phase("Reading ARP cache"))
        try? await Task.sleep(for: .milliseconds(220))
        guard !isCancelled else { onEvent(.finished(count: 0)); return }

        let hosts = Self.sampleHosts
        let phases = ["ARP sweep", "ICMP probe", "Resolving names", "Bonjour discovery", "Port scan"]

        for (index, host) in hosts.enumerated() {
            if isCancelled {
                onEvent(.phase("Stopped"))
                onEvent(.finished(count: index))
                return
            }
            try? await Task.sleep(for: .milliseconds(60))
            onEvent(.host(host))
            if index % 5 == 0 {
                onEvent(.phase(phases[(index / 5) % phases.count]))
            }
            let completed = min(254, Int((Double(index + 1) / Double(hosts.count)) * 242) + 12)
            onEvent(.progress(completed: completed, total: 254))
        }

        onEvent(.phase("Finishing"))
        try? await Task.sleep(for: .milliseconds(120))
        onEvent(.progress(completed: 254, total: 254))
        onEvent(.finished(count: hosts.count))
    }

    func scanPorts(hostAddress: String, ports: [Int]) async -> [Int] {
        try? await Task.sleep(for: .milliseconds(350))
        guard let host = Self.sampleHosts.first(where: { $0.ipv4 == hostAddress }) else { return [] }
        let candidates = Self.portList(for: .common)
        let wanted = ports.isEmpty ? candidates : ports
        return host.openPorts.filter { wanted.contains($0) }.sorted()
    }

    func cancelScan() async {
        isCancelled = true
    }

    static func portList(for preset: PortPreset) -> [Int] {
        switch preset {
        case .common:
            return [22, 53, 80, 139, 443, 445, 515, 548, 554, 631, 3671, 5000, 5001,
                    5060, 5900, 7000, 7100, 8001, 8123, 9100, 49000]
        case .top1000, .fullRange:
            return Array(1...1024)
        case .all:
            return Array(1...65535)
        case .custom(let ports):
            return ports
        }
    }
}
