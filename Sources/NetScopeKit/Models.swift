import Foundation

// MARK: - Address / link state

public enum PingState: String, Codable, Hashable, Sendable, CaseIterable {
    /// ICMP echo reply received
    case online
    /// No ICMP reply and no other sign of life
    case offline
    /// No ICMP reply, but the device is present on the link (ARP / NDP / open port)
    case noPing
    case unknown

    public var label: String {
        switch self {
        case .online: return "Responds to ping"
        case .offline: return "No response"
        case .noPing: return "Present, ping blocked"
        case .unknown: return "Not checked"
        }
    }
}

public enum LastHeardVia: String, Codable, Hashable, Sendable {
    case ping, arp, ndp, port, mdns, none

    public var label: String {
        switch self {
        case .ping: return "Ping"
        case .arp: return "ARP"
        case .ndp: return "NDP"
        case .port: return "TCP"
        case .mdns: return "mDNS"
        case .none: return "—"
        }
    }
}

// MARK: - Interfaces

public struct InterfaceInfo: Identifiable, Hashable, Sendable, Codable {
    public var id: String { name }
    public var name: String            // "en0"
    public var displayName: String     // "Wi-Fi"
    public var ipv4: String?
    public var netmask: String?
    public var broadcast: String?
    public var ipv6LinkLocal: String?
    public var ipv6Global: [String]
    public var mac: String?
    public var isPrimary: Bool
    public var isLoopback: Bool

    public init(name: String, displayName: String, ipv4: String? = nil, netmask: String? = nil,
                broadcast: String? = nil, ipv6LinkLocal: String? = nil, ipv6Global: [String] = [],
                mac: String? = nil, isPrimary: Bool = false, isLoopback: Bool = false) {
        self.name = name
        self.displayName = displayName
        self.ipv4 = ipv4
        self.netmask = netmask
        self.broadcast = broadcast
        self.ipv6LinkLocal = ipv6LinkLocal
        self.ipv6Global = ipv6Global
        self.mac = mac
        self.isPrimary = isPrimary
        self.isLoopback = isLoopback
    }
}

public extension InterfaceInfo {
    /// "192.168.0.0/24" when the mask is known.
    var subnetCIDR: String? {
        guard let ipv4, let netmask,
              let addr = IPv4Address(ipv4), let mask = IPv4Address(netmask) else { return nil }
        return "\(IPv4Address.string(from: (addr & mask).raw))/\(mask.prefixLength)"
    }
}

// MARK: - Hosts

public struct NetworkHost: Identifiable, Hashable, Sendable, Codable {
    /// Stable identity: MAC when known, else address.
    public var id: String {
        if let mac, !mac.isEmpty { return "mac:" + mac }
        if let ipv4, !ipv4.isEmpty { return "ipv4:" + ipv4 }
        if let ipv6Global, !ipv6Global.isEmpty { return "ipv6:" + ipv6Global }
        return "ll:" + (ipv6LinkLocal ?? "unknown")
    }

    public var ipv4: String?
    public var ipv6LinkLocal: String?
    public var ipv6Global: String?
    public var mac: String?
    /// User supplied name (wins over every discovered name).
    public var name: String?
    public var dnsName: String?
    public var mdnsName: String?
    public var smbName: String?
    public var smbDomain: String?
    public var vendor: String?
    /// Brand + model, e.g. "Apple TV 4K" (LanScan calls this NDI).
    public var identification: String?
    public var ping: PingState
    public var latencyMS: Double?
    public var openPorts: [Int]
    public var comments: String?
    public var lastSeen: Date?
    public var lastHeardVia: LastHeardVia
    public var isSelf: Bool
    /// Bonjour service types seen for the device, e.g. ["_airplay._tcp"].
    public var services: [String]
    public var interfaceName: String?

    public init(ipv4: String? = nil, ipv6LinkLocal: String? = nil, ipv6Global: String? = nil,
                mac: String? = nil, name: String? = nil, dnsName: String? = nil, mdnsName: String? = nil,
                smbName: String? = nil, smbDomain: String? = nil, vendor: String? = nil,
                identification: String? = nil, ping: PingState = .unknown, latencyMS: Double? = nil,
                openPorts: [Int] = [], comments: String? = nil, lastSeen: Date? = nil,
                lastHeardVia: LastHeardVia = .none, isSelf: Bool = false, services: [String] = [],
                interfaceName: String? = nil) {
        self.ipv4 = ipv4
        self.ipv6LinkLocal = ipv6LinkLocal
        self.ipv6Global = ipv6Global
        self.mac = mac
        self.name = name
        self.dnsName = dnsName
        self.mdnsName = mdnsName
        self.smbName = smbName
        self.smbDomain = smbDomain
        self.vendor = vendor
        self.identification = identification
        self.ping = ping
        self.latencyMS = latencyMS
        self.openPorts = openPorts
        self.comments = comments
        self.lastSeen = lastSeen
        self.lastHeardVia = lastHeardVia
        self.isSelf = isSelf
        self.services = services
        self.interfaceName = interfaceName
    }
}

public extension NetworkHost {
    /// Name shown in the Hostname column.
    var displayName: String {
        if let name, !name.isEmpty { return name }
        if let mdnsName, !mdnsName.isEmpty { return mdnsName }
        if let smbName, !smbName.isEmpty { return smbName }
        if let dnsName, !dnsName.isEmpty { return dnsName }
        if let identification, !identification.isEmpty { return identification }
        if let vendor, !vendor.isEmpty { return vendor }
        if isSelf { return "This Mac" }
        return ""
    }

    /// What the identification column shows, falling back to the services hint.
    var identificationText: String {
        if let identification, !identification.isEmpty { return identification }
        if let vendor, !vendor.isEmpty { return vendor }
        return ""
    }

    var portSummary: String {
        guard !openPorts.isEmpty else { return "" }
        let head = openPorts.prefix(4).map(String.init).joined(separator: ", ")
        return openPorts.count > 4 ? "\(head) +\(openPorts.count - 4)" : head
    }

    var lastSeenText: String {
        guard let lastSeen else { return "" }
        let delta = Date().timeIntervalSince(lastSeen)
        if delta < 5 { return "now" }
        if delta < 60 { return "\(Int(delta))s ago" }
        if delta < 3600 { return "\(Int(delta / 60))m ago" }
        if delta < 86_400 { return "\(Int(delta / 3600))h ago" }
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f.string(from: lastSeen)
    }
}

// MARK: - Scan configuration

public enum PortPreset: Codable, Hashable, Sendable {
    case common                 // the usual suspects
    case top1000                // 1000 most common
    case fullRange              // 1...1024
    case all                    // 1...65535
    case custom([Int])

    public var label: String {
        switch self {
        case .common: return "Common ports"
        case .top1000: return "Top 1000"
        case .fullRange: return "1 – 1024"
        case .all: return "All 65535"
        case .custom(let ports): return "Custom (\(ports.count))"
        }
    }
}

public struct ScanConfiguration: Codable, Hashable, Sendable {
    public var interfaceName: String?
    public var startAddress: String?
    public var endAddress: String?
    public var resolvesNames: Bool
    public var identifiesDevices: Bool
    public var portScanEnabled: Bool
    public var portPreset: PortPreset
    public var timeoutMilliseconds: Int

    public init(interfaceName: String? = nil, startAddress: String? = nil, endAddress: String? = nil,
                resolvesNames: Bool = true, identifiesDevices: Bool = true,
                portScanEnabled: Bool = true, portPreset: PortPreset = .common,
                timeoutMilliseconds: Int = 700) {
        self.interfaceName = interfaceName
        self.startAddress = startAddress
        self.endAddress = endAddress
        self.resolvesNames = resolvesNames
        self.identifiesDevices = identifiesDevices
        self.portScanEnabled = portScanEnabled
        self.portPreset = portPreset
        self.timeoutMilliseconds = timeoutMilliseconds
    }

    public var rangeDescription: String {
        guard let s = startAddress, let e = endAddress else { return "Automatic" }
        return "Scan from \(s) to \(e)"
    }
}

public struct SavedRange: Identifiable, Hashable, Sendable, Codable {
    public var id: UUID
    public var name: String
    public var configuration: ScanConfiguration

    public init(id: UUID = UUID(), name: String, configuration: ScanConfiguration) {
        self.id = id
        self.name = name
        self.configuration = configuration
    }
}

// MARK: - Events

public enum ScanEvent: Sendable {
    case started(total: Int, range: String)
    case phase(String)
    case progress(completed: Int, total: Int)
    case host(NetworkHost)
    /// The authoritative list after rows were merged (e.g. an IPv6 neighbour folded into
    /// the IPv4 row of the same device). Consumers must replace, not append.
    case replace([NetworkHost])
    case finished(count: Int)
}

// MARK: - Public network info

public struct PublicNetworkInfo: Codable, Hashable, Sendable {
    public var ipv4: String?
    public var ipv6: String?
    public var isp: String?
    public var organization: String?
    public var country: String?
    public var countryCode: String?
    public var city: String?
    public var asn: String?

    public init(ipv4: String? = nil, ipv6: String? = nil, isp: String? = nil, organization: String? = nil,
                country: String? = nil, countryCode: String? = nil, city: String? = nil, asn: String? = nil) {
        self.ipv4 = ipv4
        self.ipv6 = ipv6
        self.isp = isp
        self.organization = organization
        self.country = country
        self.countryCode = countryCode
        self.city = city
        self.asn = asn
    }
}

// MARK: - Service boundary (implemented by Live and Demo services)

public protocol ScanServicing: Sendable {
    func interfaces() async -> [InterfaceInfo]
    func scan(configuration: ScanConfiguration,
              onEvent: @escaping @Sendable (ScanEvent) -> Void) async throws
    func scanPorts(hostAddress: String, ports: [Int]) async -> [Int]
    func publicNetworkInfo() async -> PublicNetworkInfo?
    func cancelScan() async
}

// MARK: - Annotations (user edits, persisted)

public struct HostAnnotation: Codable, Hashable, Sendable {
    public var name: String?
    public var comments: String?
    public var firstSeen: Date?
    public var lastSeen: Date?
    public var lastHeardVia: LastHeardVia
    public var vendorCache: String?
    public var identificationCache: String?

    public init(name: String? = nil, comments: String? = nil, firstSeen: Date? = nil,
                lastSeen: Date? = nil, lastHeardVia: LastHeardVia = .none,
                vendorCache: String? = nil, identificationCache: String? = nil) {
        self.name = name
        self.comments = comments
        self.firstSeen = firstSeen
        self.lastSeen = lastSeen
        self.lastHeardVia = lastHeardVia
        self.vendorCache = vendorCache
        self.identificationCache = identificationCache
    }
}

// MARK: - Errors

public enum ScanError: LocalizedError, Sendable {
    case noInterfaceAvailable
    case invalidRange(String)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .noInterfaceAvailable: return "No active network interface was found."
        case .invalidRange(let reason): return reason
        case .cancelled: return "Scan cancelled."
        }
    }
}
