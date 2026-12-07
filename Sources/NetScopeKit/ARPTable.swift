import Darwin
import Foundation

// MARK: - Public model

/// One neighbour discovered in the kernel ARP cache (IPv4).
/// `mac` is `nil` for incomplete / unresolved / multicast entries — the host is present on
/// the link but its hardware address is not known yet.
public struct ARPEntry: Sendable, Hashable {
    public let ip: String
    public let mac: String?
    public let interface: String

    public init(ip: String, mac: String? = nil, interface: String = "") {
        self.ip = ip
        self.mac = mac
        self.interface = interface
    }
}

public enum ARPTable {
    /// Snapshot of the IPv4 neighbour cache.
    ///
    /// Primary path is `sysctl(NET_RT_FLAGS, AF_INET, RTF_LLINFO)` which needs no privileges and
    /// no process launch. When the kernel table yields no usable hardware address (some virtual
    /// machines leave the ARP cache completely empty) the setuid-free `/usr/sbin/arp -an` output
    /// is parsed as a fallback. An empty result is normal and must be handled by callers.
    ///
    /// Thread-safe: no shared mutable state, every call takes a fresh snapshot.
    public static func entries() -> [ARPEntry] {
        let kernel = RouteMessages.records(family: AF_INET, filter: .neighbours(AF_INET))
            .compactMap { record -> ARPEntry? in
                guard record.family == AF_INET, let ip = record.ip, !ip.isEmpty, ip != "0.0.0.0" else { return nil }
                return ARPEntry(ip: ip, mac: record.mac, interface: record.interface)
            }

        if kernel.contains(where: { $0.mac != nil }) {
            return sorted(deduplicated(kernel))
        }

        // Kernel table is empty or only holds unresolved shadows — ask arp(8).
        let output = ChildProcess.runSync("/usr/sbin/arp", ["-an"], timeout: 3)?.output ?? ""
        let parsed = parseARPLines(output)
        if kernel.isEmpty { return sorted(deduplicated(parsed)) }
        return sorted(deduplicated(kernel + parsed))
    }

    // MARK: - arp(8) parser (internal, unit tested)

    /// Parses `arp -an` output:
    /// `? (192.168.0.1) at 74:42:7f:68:64:c3 on en0 ifscope [ethernet]`
    /// `? (192.168.0.2) at (incomplete) on en0 ifscope [ethernet]`
    /// Incomplete entries are kept with `mac == nil`; unparsable lines are ignored.
    static func parseARPLines(_ text: String) -> [ARPEntry] {
        var entries: [ARPEntry] = []
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = String(rawLine)
            guard let open = line.firstIndex(of: "("),
                  let close = line.firstIndex(of: ")"),
                  open < close else { continue }

            let ip = String(line[line.index(after: open)..<close]).trimmingCharacters(in: .whitespaces)
            guard let address = IPv4Address(ip), address.description == ip else { continue }

            var mac: String? = nil
            var interface = ""

            if let atRange = line.range(of: " at ") {
                let afterAt = line[atRange.upperBound...]
                let token: Substring
                if let onRange = afterAt.range(of: " on ") {
                    token = afterAt[..<onRange.lowerBound]
                    let afterOn = afterAt[onRange.upperBound...]
                    interface = String(afterOn.prefix(while: { !$0.isWhitespace }))
                } else {
                    token = afterAt
                }
                if let normalised = MACFormat.normalize(String(token)), MACFormat.isUsable(normalised) {
                    mac = normalised
                }
            }

            entries.append(ARPEntry(ip: ip, mac: mac, interface: interface))
        }
        return entries
    }

    // MARK: - Helpers

    static func deduplicated(_ entries: [ARPEntry]) -> [ARPEntry] {
        var byKey: [String: ARPEntry] = [:]
        var order: [String] = []
        for entry in entries {
            let key = entry.ip + "|" + entry.interface
            if let existing = byKey[key] {
                // Prefer the row that knows the hardware address.
                if existing.mac == nil, entry.mac != nil { byKey[key] = entry }
            } else {
                byKey[key] = entry
                order.append(key)
            }
        }
        return order.compactMap { byKey[$0] }
    }

    static func sorted(_ entries: [ARPEntry]) -> [ARPEntry] {
        entries.sorted { lhs, rhs in
            let l = IPv4Address(lhs.ip)?.raw ?? 0
            let r = IPv4Address(rhs.ip)?.raw ?? 0
            if l != r { return l < r }
            return lhs.interface < rhs.interface
        }
    }
}

// MARK: - Shared plumbing (used by Interfaces.swift and NeighborTable.swift too)

/// Formats MAC addresses coming from the kernel or from `arp`/`ndp` text output.
enum MACFormat {
    /// Accepts `a:b:c:d:e:f`, `aa:bb:cc:dd:ee:ff`, `aabb.ccdd.eeff`, `aabbccddeeff`
    /// (any case) and returns the lower-case colon form.
    static func normalize(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\"", with: "")
        guard !trimmed.isEmpty else { return nil }

        var octets: [String] = []
        if trimmed.contains(":") || trimmed.contains("-") {
            let separators = CharacterSet(charactersIn: ":-")
            let parts = trimmed.components(separatedBy: separators)
            guard parts.count == 6 else { return nil }
            for part in parts {
                guard part.count >= 1, part.count <= 2, let value = UInt8(part, radix: 16) else { return nil }
                octets.append(String(format: "%02x", value))
            }
        } else {
            let compact = trimmed.replacingOccurrences(of: ".", with: "")
            guard compact.count == 12 else { return nil }
            let chars = Array(compact.lowercased())
            for index in stride(from: 0, to: 12, by: 2) {
                let pair = String(chars[index...index + 1])
                guard UInt8(pair, radix: 16) != nil else { return nil }
                octets.append(pair)
            }
        }
        return octets.joined(separator: ":")
    }

    /// All-zero, broadcast and multicast addresses never identify a host.
    static func isUsable(_ mac: String) -> Bool {
        let octets = mac.split(separator: ":").compactMap { UInt8($0, radix: 16) }
        guard octets.count == 6 else { return false }
        if octets.allSatisfy({ $0 == 0 }) { return false }
        if octets.allSatisfy({ $0 == 0xFF }) { return false }
        if octets[0] & 0x01 != 0 { return false }   // multicast / broadcast bit
        return true
    }

    static func format(bytes: [UInt8]) -> String? {
        guard bytes.count == 6 else { return nil }
        let text = bytes.map { String(format: "%02x", $0) }.joined(separator: ":")
        return isUsable(text) ? text : nil
    }
}

/// IPv6 text formatting (RFC 5952 style compression) for addresses read out of sockaddrs.
enum Ipv6Format {
    static func string(_ bytes: [UInt8]) -> String? {
        guard bytes.count == 16 else { return nil }
        var bytes = bytes
        // The kernel routing table stores link-local destinations with the interface scope id
        // embedded in the second 16-bit word (`fe80:000e::…`). A valid link-local address always
        // has zero there, so clearing it restores the address the interface actually carries.
        if isLinkLocal(bytes), bytes[2] != 0 || bytes[3] != 0 {
            bytes[2] = 0
            bytes[3] = 0
        }
        var groups: [UInt16] = []
        for index in stride(from: 0, to: 16, by: 2) {
            groups.append(UInt16(bytes[index]) << 8 | UInt16(bytes[index + 1]))
        }
        // IPv4-mapped ::ffff:a.b.c.d
        if groups[0...4].allSatisfy({ $0 == 0 }), groups[5] == 0xffff {
            return "::ffff:\(bytes[12]).\(bytes[13]).\(bytes[14]).\(bytes[15])"
        }

        var bestStart = -1
        var bestLength = 0
        var runStart = -1
        var runLength = 0
        for (index, group) in groups.enumerated() {
            if group == 0 {
                if runStart < 0 { runStart = index; runLength = 0 }
                runLength += 1
                if runLength > bestLength { bestLength = runLength; bestStart = runStart }
            } else {
                runStart = -1
                runLength = 0
            }
        }
        if bestLength < 2 { bestStart = -1 }

        var output = ""
        var index = 0
        while index < 8 {
            if index == bestStart {
                output += "::"
                index += bestLength
                continue
            }
            if !output.isEmpty, !output.hasSuffix(":") { output += ":" }
            output += String(groups[index], radix: 16)
            index += 1
        }
        return output.isEmpty ? "::" : output
    }

    static func isLinkLocal(_ bytes: [UInt8]) -> Bool {
        bytes.count == 16 && bytes[0] == 0xfe && (bytes[1] & 0xc0) == 0x80
    }

    static func isMulticast(_ bytes: [UInt8]) -> Bool {
        bytes.count == 16 && bytes[0] == 0xff
    }
}

/// Reads the BSD routing table (`NET_RT_DUMP` / `NET_RT_FLAGS`). Shared by the ARP cache,
/// the NDP cache and the primary-interface detection in `Interfaces`.
///
/// The wire format is a sequence of `rt_msghdr2` messages; the sockaddrs that follow the
/// fixed header are addressed through the `rtm_addrs` bit mask (bit *i* = `RTAX` index *i*)
/// and each one is padded to a four byte boundary. Sizes come from `MemoryLayout`, never
/// from hard-coded numbers.
enum RouteMessages {
    enum Filter {
        case all
        case neighbours(Int32)   // NET_RT_FLAGS with RTF_LLINFO
    }

    struct Record {
        var family: Int32 = 0
        var ip: String?
        var mac: String?
        var interface: String = ""
        var interfaceIndex: Int32 = 0
        var flags: Int32 = 0
        var netmaskIsZero: Bool = false
    }

    // POSIX constants that are not reliably imported into Swift.
    static let rtfLLInfo: Int32 = 0x400
    static let rtfGateway: Int32 = 0x2

    private static let rtaxDst = 0
    private static let rtaxGateway = 1
    private static let rtaxNetmask = 2
    private static let rtaxIfp = 4
    private static let rtaxMax = 8

    static func records(family: Int32, filter: Filter) -> [Record] {
        var mib: [Int32]
        switch filter {
        case .all:
            mib = [CTL_NET, PF_ROUTE, 0, family, NET_RT_DUMP]
        case .neighbours:
            mib = [CTL_NET, PF_ROUTE, 0, family, NET_RT_FLAGS, rtfLLInfo]
        }

        var size = 0
        guard sysctl(&mib, u_int(mib.count), nil, &size, nil, 0) == 0, size > 0 else { return [] }

        var buffer = [UInt8](repeating: 0, count: size)
        var written = size
        let status = buffer.withUnsafeMutableBytes { raw -> Int32 in
            sysctl(&mib, u_int(mib.count), raw.baseAddress, &written, nil, 0)
        }
        guard status == 0, written > 0 else { return [] }
        return parse(buffer, count: min(written, buffer.count), family: family)
    }

    /// Pure parser, exposed for the unit tests (feed it a synthetic message buffer).
    static func parse(_ buffer: [UInt8], count: Int, family: Int32) -> [Record] {
        var records: [Record] = []
        let headerSize = MemoryLayout<rt_msghdr2>.size
        var offset = 0
        while offset + headerSize <= count {
            guard let header = read(rt_msghdr2.self, buffer, offset) else { break }
            let messageLength = Int(header.rtm_msglen)
            guard messageLength >= headerSize, offset + messageLength <= count else { break }
            if let record = parseMessage(buffer, base: offset, length: messageLength,
                                         header: header, family: family) {
                records.append(record)
            }
            offset += messageLength
        }
        return records
    }

    // MARK: Message parsing

    private static func parseMessage(_ buffer: [UInt8], base: Int, length: Int,
                                     header: rt_msghdr2, family: Int32) -> Record? {
        let offsets = sockaddrOffsets(buffer, base: base, length: length, addrs: header.rtm_addrs)
        guard !offsets.isEmpty else { return nil }

        var record = Record()
        record.family = family
        record.interfaceIndex = Int32(header.rtm_index)
        record.flags = Int32(header.rtm_flags)

        if let offset = offsets[rtaxIfp] {
            record.interface = sockaddrName(buffer, offset)
        }
        if record.interface.isEmpty {
            record.interface = interfaceName(index: Int32(header.rtm_index))
        }

        if let offset = offsets[rtaxDst] {
            let sockFamily = buffer.count > offset + 1 ? Int32(buffer[offset + 1]) : 0
            switch sockFamily {
            case AF_INET: record.ip = ipv4String(buffer, offset)
            case AF_INET6: record.ip = ipv6String(buffer, offset)
            default: break
            }
        }
        if let offset = offsets[rtaxGateway] {
            let sockFamily = buffer.count > offset + 1 ? Int32(buffer[offset + 1]) : 0
            if sockFamily == AF_LINK {
                record.mac = sockaddrMAC(buffer, offset)
            } else if record.ip == nil {
                switch sockFamily {
                case AF_INET: record.ip = ipv4String(buffer, offset)
                case AF_INET6: record.ip = ipv6String(buffer, offset)
                default: break
                }
            }
        }
        if let offset = offsets[rtaxNetmask] {
            record.netmaskIsZero = maskIsZero(buffer, offset)
        }
        return record
    }

    /// Walks the `rtm_addrs` bit mask and returns the absolute offset of every present sockaddr.
    private static func sockaddrOffsets(_ buffer: [UInt8], base: Int, length: Int,
                                        addrs: Int32) -> [Int: Int] {
        var result: [Int: Int] = [:]
        var cursor = base + MemoryLayout<rt_msghdr2>.size
        let end = base + length
        for index in 0..<rtaxMax {
            guard addrs & (1 << Int32(index)) != 0 else { continue }
            guard cursor + 2 <= end else { break }
            let lengthField = Int(buffer[cursor])
            guard lengthField >= 2, cursor + lengthField <= end else { break }
            result[index] = cursor
            let aligned = (lengthField + 3) & ~3
            cursor += max(aligned, 4)
        }
        return result
    }

    private static func sockaddrName(_ buffer: [UInt8], _ offset: Int) -> String {
        guard let lengthField = byte(buffer, offset) else { return "" }
        guard let nameLength = byte(buffer, offset + 5), nameLength > 0 else { return "" }
        let start = offset + 8
        guard start + Int(nameLength) <= offset + Int(lengthField), start + Int(nameLength) <= buffer.count else { return "" }
        let bytes = Array(buffer[start..<start + Int(nameLength)]).prefix { $0 != 0 }
        return String(decoding: bytes, as: UTF8.self)
    }

    private static func sockaddrMAC(_ buffer: [UInt8], _ offset: Int) -> String? {
        guard let lengthField = byte(buffer, offset) else { return nil }
        guard let nameLength = byte(buffer, offset + 5),
              let addressLength = byte(buffer, offset + 6),
              addressLength == 6 else { return nil }
        let start = offset + 8 + Int(nameLength)
        let end = start + Int(addressLength)
        guard end <= offset + Int(lengthField), end <= buffer.count else { return nil }
        return MACFormat.format(bytes: Array(buffer[start..<end]))
    }

    private static func ipv4String(_ buffer: [UInt8], _ offset: Int) -> String? {
        guard let value = be32(buffer, offset + 4) else { return nil }
        return IPv4Address.string(from: value)
    }

    private static func ipv6String(_ buffer: [UInt8], _ offset: Int) -> String? {
        let start = offset + 8
        guard start + 16 <= buffer.count else { return nil }
        return Ipv6Format.string(Array(buffer[start..<start + 16]))
    }

    private static func maskIsZero(_ buffer: [UInt8], _ offset: Int) -> Bool {
        guard let sockFamily = byte(buffer, offset + 1) else { return true }
        switch Int32(sockFamily) {
        case AF_INET:
            return be32(buffer, offset + 4) == 0
        case AF_INET6:
            let start = offset + 8
            guard start + 16 <= buffer.count else { return true }
            return buffer[start..<start + 16].allSatisfy { $0 == 0 }
        default:
            return true   // sockaddr without payload (sa_len == 6) means 0.0.0.0
        }
    }

    // MARK: Primitive readers

    @inline(__always)
    private static func byte(_ buffer: [UInt8], _ offset: Int) -> UInt8? {
        guard offset >= 0, offset < buffer.count else { return nil }
        return buffer[offset]
    }

    @inline(__always)
    private static func be32(_ buffer: [UInt8], _ offset: Int) -> UInt32? {
        guard offset >= 0, offset + 4 <= buffer.count else { return nil }
        let value = UInt32(buffer[offset]) << 24 | UInt32(buffer[offset + 1]) << 16
            | UInt32(buffer[offset + 2]) << 8 | UInt32(buffer[offset + 3])
        return value
    }

    @inline(__always)
    private static func read<T>(_ type: T.Type, _ buffer: [UInt8], _ offset: Int) -> T? {
        guard offset >= 0, offset + MemoryLayout<T>.size <= buffer.count else { return nil }
        return buffer.withUnsafeBytes { raw in
            raw.loadUnaligned(fromByteOffset: offset, as: T.self)
        }
    }

    private static func interfaceName(index: Int32) -> String {
        guard index > 0 else { return "" }
        var buffer = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
        guard if_indextoname(UInt32(index), &buffer) != nil else { return "" }
        let bytes = buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        return String(decoding: bytes, as: UTF8.self)
    }
}
