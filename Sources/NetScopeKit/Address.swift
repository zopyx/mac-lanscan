import Foundation

// MARK: - IPv4

public struct IPv4Address: Hashable, Sendable, CustomStringConvertible {
    public let raw: UInt32

    public init(raw: UInt32) { self.raw = raw }

    public init?(_ string: String) {
        let parts = string.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        var value: UInt32 = 0
        for part in parts {
            guard let byte = UInt8(part) else { return nil }
            value = (value << 8) | UInt32(byte)
        }
        self.raw = value
    }

    public var description: String { IPv4Address.string(from: raw) }

    public var octets: (UInt8, UInt8, UInt8, UInt8) {
        (UInt8((raw >> 24) & 0xFF), UInt8((raw >> 16) & 0xFF), UInt8((raw >> 8) & 0xFF), UInt8(raw & 0xFF))
    }

    public static func string(from value: UInt32) -> String {
        "\((value >> 24) & 0xFF).\((value >> 16) & 0xFF).\((value >> 8) & 0xFF).\(value & 0xFF)"
    }

    /// Number of leading one bits in a netmask: 255.255.255.0 → 24, 255.255.255.255 → 32,
    /// 0.0.0.0 → 0. Counts the trailing zeros of the mask, not its leading zeros.
    public var prefixLength: Int {
        raw == 0 ? 0 : 32 - raw.trailingZeroBitCount
    }

    public var isPrivate: Bool {
        let a = (raw >> 24) & 0xFF
        if a == 10 { return true }
        if a == 172, ((raw >> 16) & 0xFF) >= 16, ((raw >> 16) & 0xFF) <= 31 { return true }
        if a == 192, ((raw >> 16) & 0xFF) == 168 { return true }
        if a == 169, ((raw >> 16) & 0xFF) == 254 { return true }   // link-local
        if a == 100, ((raw >> 16) & 0xFF) >= 64, ((raw >> 16) & 0xFF) <= 127 { return true } // CGNAT
        return false
    }

    public static func & (lhs: IPv4Address, rhs: IPv4Address) -> IPv4Address {
        IPv4Address(raw: lhs.raw & rhs.raw)
    }

    public static func + (lhs: IPv4Address, rhs: UInt32) -> IPv4Address {
        IPv4Address(raw: lhs.raw &+ rhs)
    }
}

// MARK: - Subnet

public struct IPv4Subnet: Sendable {
    public let network: IPv4Address
    public let mask: IPv4Address
    public let prefixLength: Int

    public init?(address: String, netmask: String) {
        guard let addr = IPv4Address(address), let mask = IPv4Address(netmask) else { return nil }
        self.network = addr & mask
        self.mask = mask
        self.prefixLength = mask.prefixLength
    }

    public var broadcast: IPv4Address {
        IPv4Address(raw: network.raw | ~mask.raw)
    }

    public var hostCount: Int { Int(broadcast.raw - network.raw - 1) }

    /// Usable host addresses, network and broadcast excluded.
    public var hosts: [String] {
        guard broadcast.raw > network.raw + 1 else { return [] }
        return (network.raw + 1 ..< broadcast.raw).map(IPv4Address.string(from:))
    }

    /// Every address of the subnet including network and broadcast.
    public var allAddresses: [String] {
        guard broadcast.raw > network.raw else { return [] }
        return (network.raw ... broadcast.raw).map(IPv4Address.string(from:))
    }
}

// MARK: - Address range helpers

public enum AddressRange {
    /// Inclusive numeric range between two dotted quads. Returns nil for malformed input
    /// or a reversed range; caps the result so a typo cannot allocate millions of rows.
    public static func addresses(from start: String, to end: String, limit: Int = 65_536) -> [String]? {
        guard let a = IPv4Address(start), let b = IPv4Address(end), a.raw <= b.raw else { return nil }
        let count = Int(b.raw - a.raw) + 1
        guard count <= limit else { return nil }
        return (0..<count).map { IPv4Address.string(from: a.raw + UInt32($0)) }
    }

    /// "192.168.0.1 – 192.168.0.254" or "192.168.0.0/24" → address list.
    public static func addresses(fromCIDR cidr: String, limit: Int = 65_536) -> [String]? {
        let parts = cidr.split(separator: "/")
        guard parts.count == 2, let prefix = Int(parts[1]), prefix >= 0, prefix <= 32,
              let addr = IPv4Address(String(parts[0])) else { return nil }
        let maskRaw: UInt32 = prefix == 0 ? 0 : ~UInt32(0) << (32 - prefix)
        let network = IPv4Address(raw: addr.raw & maskRaw)
        let broadcast = IPv4Address(raw: network.raw | ~maskRaw)
        let count = Int(broadcast.raw - network.raw) + 1
        guard count <= limit else { return nil }
        return (0..<count).map { IPv4Address.string(from: network.raw + UInt32($0)) }
    }

    public static func isValidIPv4(_ string: String) -> Bool { IPv4Address(string) != nil }

    public static func isValidIPv6(_ string: String) -> Bool {
        var addr = in6_addr()
        return string.withCString { inet_pton(AF_INET6, $0, &addr) } == 1
    }
}

// MARK: - MAC formatting

public enum MACAddress {
    /// "74:42:7f:68:64:c3" → "74427F68 64C3"? No: returns the 6 byte OUI prefix in
    /// upper case without separators ("74427F"), or nil when the address is malformed.
    public static func ouiPrefix(_ mac: String) -> String? {
        let digits = mac.uppercased().filter { $0.isHexDigit }
        guard digits.count >= 6 else { return nil }
        return String(digits.prefix(6))
    }

    public static func normalized(_ mac: String) -> String? {
        let digits = mac.uppercased().filter { $0.isHexDigit }
        guard digits.count == 12 else { return nil }
        let pairs = stride(from: 0, to: 12, by: 2).map { i -> String in
            let start = digits.index(digits.startIndex, offsetBy: i)
            let end = digits.index(start, offsetBy: 2)
            return String(digits[start..<end]).lowercased()
        }
        return pairs.joined(separator: ":")
    }

    /// Locally administered (randomised) addresses cannot be looked up in the OUI table.
    /// The bit lives in the first *octet* (0x02), not in the first hex digit: 74:42:… is a
    /// global AVM prefix, while 76:42:… is locally administered.
    public static func isLocallyAdministered(_ mac: String) -> Bool {
        // Requires a complete 12-digit address: a fragment like "not-a-mac" must not be
        // mistaken for the prefix "aa".
        guard let normalized = normalized(mac),
              let firstOctet = UInt8(String(normalized.prefix(2)), radix: 16) else { return false }
        return firstOctet & 0b10 != 0
    }
}
