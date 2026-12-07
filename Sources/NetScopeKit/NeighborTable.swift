import Darwin
import Foundation

// MARK: - Public model

/// One neighbour discovered in the IPv6 Neighbor Discovery cache.
/// `mac` is `nil` when the kernel only knows the address (link-layer unresolved).
public struct NDPEntry: Sendable, Hashable {
    public let address: String
    public let mac: String?
    public let interface: String

    public init(address: String, mac: String? = nil, interface: String = "") {
        self.address = address
        self.mac = mac
        self.interface = interface
    }
}

public enum NeighborTable {
    /// Snapshot of the IPv6 neighbour cache, primary path
    /// `sysctl(NET_RT_FLAGS, AF_INET6, RTF_LLINFO)`, fallback `ndp -an`.
    ///
    /// Multicast addresses, the unspecified address, our own addresses and the loopback
    /// interface are filtered out — they are never scan results. Entries whose hardware
    /// address is unknown are dropped as well (NDP is used for MAC discovery here).
    /// An empty result is normal (virtual machines often keep the cache empty).
    public static func entries() -> [NDPEntry] {
        let own = localIPv6Addresses()

        let fromKernel = RouteMessages.records(family: AF_INET6, filter: .neighbours(AF_INET6))
            .compactMap { record -> NDPEntry? in
                guard record.family == AF_INET6, let address = record.ip else { return nil }
                guard let mac = record.mac else { return nil }
                guard !own.contains(address) else { return nil }
                guard !isNoise(address: address, interface: record.interface) else { return nil }
                return NDPEntry(address: address, mac: mac, interface: record.interface)
            }

        if !fromKernel.isEmpty { return sorted(fromKernel) }

        let output = ChildProcess.runSync("/usr/sbin/ndp", ["-an"], timeout: 3)?.output ?? ""
        let parsed = parseNDPLines(output, ownAddresses: own)
        return sorted(parsed)
    }

    /// Multicasts ff02::1 to every node on the link so the kernel fills its neighbour cache.
    /// The exit status of ping6 is irrelevant (many hosts simply do not answer).
    public static func solicit(interface: String, timeoutMilliseconds: Int) async {
        guard isPlausibleInterfaceName(interface) else { return }
        let timeout = max(200, timeoutMilliseconds)
        _ = await ChildProcess.run(
            "/sbin/ping6",
            ["-c", "2", "-i", "1", "ff02::1%" + interface],
            timeout: Double(timeout) / 1000 + 0.5
        )
    }

    // MARK: - ndp(8) parser (internal, unit tested)

    /// Parses `ndp -an`:
    /// `Neighbor Linklayer Address  Netif Expire St Flgs Prbs`
    /// `fe80::1%en0  74:42:7f:68:64:c3  en0 23s      S  R`
    /// `fe80::2%en0  (incomplete)       en0 expired  I  R`
    static func parseNDPLines(_ text: String, ownAddresses: Set<String> = []) -> [NDPEntry] {
        var entries: [NDPEntry] = []
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            let columns = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard columns.count >= 3 else { continue }

            let addressColumn = columns[0]
            guard addressColumn.contains(":"), !addressColumn.hasPrefix("Neighbor") else { continue }
            let address = stripZone(addressColumn)
            guard let bytes = ipv6Bytes(address), !Ipv6Format.isMulticast(bytes) else { continue }
            if bytes.allSatisfy({ $0 == 0 }) { continue }

            let interface = columns[2]
            if interface == "lo0" { continue }
            if ownAddresses.contains(address) { continue }

            // Column 1 is the link-layer address, or a marker such as "(incomplete)".
            var mac: String? = nil
            if let normalised = MACFormat.normalize(columns[1]), MACFormat.isUsable(normalised) {
                mac = normalised
            }
            guard let mac else { continue }
            entries.append(NDPEntry(address: address, mac: mac, interface: interface))
        }
        return entries
    }

    static func stripZone(_ address: String) -> String {
        guard let percent = address.firstIndex(of: "%") else { return address }
        return String(address[address.startIndex..<percent])
    }

    // MARK: - Helpers

    private static func isNoise(address: String, interface: String) -> Bool {
        if interface == "lo0" { return true }
        guard let bytes = ipv6Bytes(address) else { return true }
        if Ipv6Format.isMulticast(bytes) { return true }
        if bytes.allSatisfy({ $0 == 0 }) { return true }
        if bytes[0..<15].allSatisfy({ $0 == 0 }), bytes[15] == 1 { return true }
        return false
    }

    private static func ipv6Bytes(_ address: String) -> [UInt8]? {
        var storage = in6_addr()
        guard address.withCString({ inet_pton(AF_INET6, $0, &storage) }) == 1 else { return nil }
        return withUnsafeBytes(of: storage) { Array($0.prefix(16)) }
    }

    private static func localIPv6Addresses() -> Set<String> {
        var result: Set<String> = []
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return result }
        defer { freeifaddrs(first) }
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = cursor {
            defer { cursor = entry.pointee.ifa_next }
            guard let address = entry.pointee.ifa_addr,
                  Int32(address.pointee.sa_family) == AF_INET6 else { continue }
            let sin6 = UnsafeRawPointer(address).assumingMemoryBound(to: sockaddr_in6.self).pointee
            let bytes = withUnsafeBytes(of: sin6.sin6_addr) { Array($0.prefix(16)) }
            if let text = Ipv6Format.string(bytes) { result.insert(text) }
        }
        return result
    }

    private static func isPlausibleInterfaceName(_ name: String) -> Bool {
        guard !name.isEmpty, name.count <= 32 else { return false }
        return name.allSatisfy { $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" || $0 == "_" }
    }

    private static func sorted(_ entries: [NDPEntry]) -> [NDPEntry] {
        var seen = Set<String>()
        var unique: [NDPEntry] = []
        for entry in entries where seen.insert(entry.address + "|" + entry.interface).inserted {
            unique.append(entry)
        }
        return unique.sorted { lhs, rhs in
            if lhs.address != rhs.address { return lhs.address < rhs.address }
            return lhs.interface < rhs.interface
        }
    }
}
