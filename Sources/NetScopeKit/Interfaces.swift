import Darwin
import Foundation
import SystemConfiguration

/// Enumerates the local network interfaces through `getifaddrs(3)`.
///
/// Nothing here needs privileges. The primary interface (the one carrying the IPv4 default
/// route) is detected without launching a process: the SystemConfiguration dynamic store is
/// asked first, the routing table is consulted second.
public enum Interfaces {
    public static func all() -> [InterfaceInfo] {
        var builders: [String: Builder] = [:]
        var order: [String] = []

        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return [] }
        defer { freeifaddrs(first) }

        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = cursor {
            defer { cursor = entry.pointee.ifa_next }

            let name = String(cString: entry.pointee.ifa_name)
            let flags = Int32(bitPattern: entry.pointee.ifa_flags)

            if builders[name] == nil {
                builders[name] = Builder(name: name)
                order.append(name)
            }
            guard var builder = builders[name] else { continue }

            builder.isUp = builder.isUp || (flags & IFF_UP != 0)
            builder.isRunning = builder.isRunning || (flags & IFF_RUNNING != 0)
            builder.isLoopback = builder.isLoopback || (flags & IFF_LOOPBACK != 0)

            if let address = entry.pointee.ifa_addr {
                switch Int32(address.pointee.sa_family) {
                case AF_LINK:
                    if builder.mac == nil, let mac = linkLayerMAC(address) {
                        builder.mac = mac
                    }
                case AF_INET:
                    if builder.ipv4 == nil, let ipv4 = ipv4Text(address) {
                        builder.ipv4 = ipv4
                        if let mask = entry.pointee.ifa_netmask, let text = ipv4Text(mask) {
                            builder.netmask = text
                        }
                        if flags & IFF_BROADCAST != 0, let broadcast = entry.pointee.ifa_dstaddr, let text = ipv4Text(broadcast) {
                            builder.broadcast = text
                        }
                    }
                case AF_INET6:
                    if let parsed = ipv6Address(address) {
                        builder.absorbIPv6(parsed, flags: flags)
                    }
                default:
                    break
                }
            }
            builders[name] = builder
        }

        let names = localizedNames()
        let primary = primaryInterfaceName(fallback: builders)

        var result: [InterfaceInfo] = []
        for name in order {
            guard let builder = builders[name] else { continue }
            let isLoopback = builder.isLoopback
            let isActive = builder.isUp && builder.isRunning
            let hasAddress = builder.ipv4 != nil || builder.linkLocal != nil || !builder.globals.isEmpty
            // Loopback is reported (flagged) even though it is never a scan target. Active
            // interfaces with an IPv4 address are always listed; IPv6-only pseudo interfaces
            // (utun*, awdl*, llw*, gif*, stf*, anpi*, ap*) are not scan targets and only add
            // noise to the interface picker.
            let isScannable = builder.ipv4 != nil || name.hasPrefix("en")
            guard isLoopback || (isActive && hasAddress && isScannable) else { continue }

            let display = names[name] ?? Self.fallbackDisplayName(for: name, isLoopback: isLoopback)
            result.append(InterfaceInfo(
                name: name,
                displayName: display,
                ipv4: builder.ipv4,
                netmask: builder.netmask,
                broadcast: builder.broadcast,
                ipv6LinkLocal: isLoopback ? nil : builder.linkLocal,
                ipv6Global: isLoopback ? [] : preferredGlobals(builder.globals),
                mac: isLoopback ? nil : builder.mac,
                isPrimary: name == primary,
                isLoopback: isLoopback
            ))
        }

        result.sort { lhs, rhs in
            if lhs.isPrimary != rhs.isPrimary { return lhs.isPrimary }
            if (lhs.ipv4 != nil) != (rhs.ipv4 != nil) { return lhs.ipv4 != nil }
            if lhs.isLoopback != rhs.isLoopback { return !lhs.isLoopback }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
        return result
    }

    // MARK: - Accumulation

    private struct GlobalAddress {
        let address: String
        /// First 64 bits as hex — the key used to drop duplicate addresses of one prefix.
        let prefix: String
        let temporary: Bool
    }

    private struct Builder {
        let name: String
        var ipv4: String?
        var netmask: String?
        var broadcast: String?
        var linkLocal: String?
        var globals: [GlobalAddress] = []
        var mac: String?
        var isUp = false
        var isRunning = false
        var isLoopback = false

        init(name: String) {
            self.name = name
        }

        mutating func absorbIPv6(_ parsed: ParsedIPv6, flags: Int32) {
            if Ipv6Format.isMulticast(parsed.bytes) { return }
            if parsed.isUnspecified || parsed.isLoopback { return }
            if parsed.isLinkLocal {
                if linkLocal == nil { linkLocal = parsed.text }
                return
            }
            guard !globals.contains(where: { $0.address == parsed.text }) else { return }
            globals.append(GlobalAddress(address: parsed.text,
                                         prefix: Interfaces.prefixKey(parsed.bytes),
                                         temporary: flags & Self.in6Temporary != 0))
        }

        // IN6_IFF_TEMPORARY from <netinet6/in6_var.h>. On current macOS the other IN6_IFF_*
        // bits are no longer reported in `ifa_flags` (they collide with the IFF_* bits), so the
        // temporary flag is only a tiebreaker and de-duplication happens per /64 prefix.
        static let in6Temporary: Int32 = 0x0080
    }

    private struct ParsedIPv6 {
        let text: String
        let bytes: [UInt8]
        let isLinkLocal: Bool
        let isUnspecified: Bool
        let isLoopback: Bool
    }

    // MARK: - sockaddr readers

    private static func linkLayerMAC(_ address: UnsafeMutablePointer<sockaddr>) -> String? {
        let dl = UnsafeRawPointer(address).assumingMemoryBound(to: sockaddr_dl.self).pointee
        let length = Int(dl.sdl_len)
        let nameLength = Int(dl.sdl_nlen)
        let addressLength = Int(dl.sdl_alen)
        guard addressLength == 6, length >= 8 + nameLength + addressLength else { return nil }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(6)
        let base = UnsafeRawPointer(address)
        for index in 0..<6 {
            bytes.append(base.load(fromByteOffset: 8 + nameLength + index, as: UInt8.self))
        }
        return MACFormat.format(bytes: bytes)
    }

    private static func ipv4Text(_ address: UnsafeMutablePointer<sockaddr>) -> String? {
        guard Int32(address.pointee.sa_family) == AF_INET else { return nil }
        let sin = UnsafeRawPointer(address).assumingMemoryBound(to: sockaddr_in.self).pointee
        return IPv4Address.string(from: UInt32(bigEndian: sin.sin_addr.s_addr))
    }

    private static func ipv6Address(_ address: UnsafeMutablePointer<sockaddr>) -> ParsedIPv6? {
        guard Int32(address.pointee.sa_family) == AF_INET6 else { return nil }
        let sin6 = UnsafeRawPointer(address).assumingMemoryBound(to: sockaddr_in6.self).pointee
        let bytes = withUnsafeBytes(of: sin6.sin6_addr) { Array($0.prefix(16)) }
        guard bytes.count == 16, let text = Ipv6Format.string(bytes) else { return nil }
        return ParsedIPv6(
            text: text,
            bytes: bytes,
            isLinkLocal: Ipv6Format.isLinkLocal(bytes),
            isUnspecified: bytes.allSatisfy { $0 == 0 },
            isLoopback: bytes[0..<15].allSatisfy { $0 == 0 } && bytes[15] == 1
        )
    }

    // MARK: - IPv6 selection

    private static func prefixKey(_ bytes: [UInt8]) -> String {
        guard bytes.count >= 8 else { return "" }
        return bytes[0..<8].map { String(format: "%02x", $0) }.joined()
    }

    /// One address per /64 prefix. `getifaddrs` lists the preferred address of a prefix first
    /// and the deprecated / temporary duplicates after it; a temporary address only replaces a
    /// temporary pick, never a stable one.
    private static func preferredGlobals(_ candidates: [GlobalAddress]) -> [String] {
        var kept: [GlobalAddress] = []
        for candidate in candidates {
            if let index = kept.firstIndex(where: { $0.prefix == candidate.prefix }) {
                if kept[index].temporary, !candidate.temporary { kept[index] = candidate }
            } else {
                kept.append(candidate)
            }
        }
        return kept.map(\.address)
    }

    // MARK: - Display names

    private static func localizedNames() -> [String: String] {
        guard let interfaces = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] else { return [:] }
        var names: [String: String] = [:]
        for interface in interfaces {
            guard let bsdName = SCNetworkInterfaceGetBSDName(interface) as String? else { continue }
            let type = SCNetworkInterfaceGetInterfaceType(interface) as String?
            if let localized = SCNetworkInterfaceGetLocalizedDisplayName(interface) as String?,
               !localized.isEmpty {
                names[bsdName] = localized
            } else if type == "IEEE80211" {
                names[bsdName] = "Wi-Fi"
            } else if type == "Ethernet" {
                names[bsdName] = "Ethernet"
            }
        }
        return names
    }

    private static func fallbackDisplayName(for name: String, isLoopback: Bool) -> String {
        if isLoopback { return "Loopback" }
        if name.hasPrefix("utun") { return "VPN" }
        if name.hasPrefix("awdl") || name.hasPrefix("llw") { return "AirDrop" }
        if name.hasPrefix("en") { return "Ethernet" }
        return name
    }

    // MARK: - Primary interface

    private static func primaryInterfaceName(fallback builders: [String: Builder]) -> String? {
        if let name = dynamicStorePrimaryInterface() { return name }
        if let name = routingTablePrimaryInterface() { return name }
        // Last resort: the non-loopback interface with an IPv4 address and the widest netmask.
        // (The prefix length is computed from the mask bits directly — the shared
        // `IPv4Address.prefixLength` helper is wrong for netmasks.)
        var bestName: String?
        var bestPrefix = Int.max
        for (name, builder) in builders {
            guard !builder.isLoopback, builder.isUp, builder.ipv4 != nil,
                  let maskText = builder.netmask,
                  let mask = IPv4Address(maskText) else { continue }
            let prefix = mask.raw == 0 ? 0 : 32 - mask.raw.trailingZeroBitCount
            if prefix < bestPrefix {
                bestPrefix = prefix
                bestName = name
            }
        }
        return bestName
    }

    private static func dynamicStorePrimaryInterface() -> String? {
        guard let store = SCDynamicStoreCreate(nil, "NetScope" as CFString, nil, nil) else { return nil }
        for key in ["State:/Network/Global/IPv4", "State:/Network/Global/IPv6"] {
            guard let value = SCDynamicStoreCopyValue(store, key as CFString) as? [String: Any] else { continue }
            if let name = value["PrimaryInterface"] as? String, !name.isEmpty { return name }
        }
        return nil
    }

    private static func routingTablePrimaryInterface() -> String? {
        let records = RouteMessages.records(family: AF_INET, filter: .all)
        for record in records {
            guard record.flags & RouteMessages.rtfGateway != 0,
                  record.netmaskIsZero,
                  record.ip == "0.0.0.0",
                  !record.interface.isEmpty else { continue }
            return record.interface
        }
        return nil
    }
}
