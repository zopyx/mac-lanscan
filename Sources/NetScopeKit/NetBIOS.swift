import Foundation
import Darwin

// MARK: - NetBIOS name service (NBSTAT, UDP/137)

public struct NetBIOSNameEntry: Sendable, Hashable {
    /// 15 character NetBIOS name, trimmed.
    public var name: String
    /// Resource code byte, e.g. 0x00 for the workstation/workgroup name, 0x20 for file server.
    public var suffix: UInt8
    /// True for group names (the NetBIOS "group" flag, bit 15 of the flags word).
    public var isGroup: Bool

    public init(name: String, suffix: UInt8, isGroup: Bool) {
        self.name = name
        self.suffix = suffix
        self.isGroup = isGroup
    }
}

public struct NetBIOSNames: Sendable, Hashable {
    public var workstation: String?
    public var workgroup: String?
    public var entries: [NetBIOSNameEntry]

    public init(workstation: String? = nil, workgroup: String? = nil, entries: [NetBIOSNameEntry] = []) {
        self.workstation = workstation
        self.workgroup = workgroup
        self.entries = entries
    }

    public var isEmpty: Bool { workstation == nil && workgroup == nil && entries.isEmpty }
}

/// Minimal NetBIOS node status implementation: one NBSTAT query per attempt over UDP/137.
///
/// Packet layout (all big endian):
///   header  : txid, flags 0x0000, QDCOUNT 1, ANCOUNT/NSCOUNT/ARCOUNT 0
///   question: 0x20, 32 bytes of first-level encoded "*" + 15 NUL bytes, 0x00, QTYPE 0x0021, QCLASS 0x0001
///   answer  : 18 byte name entries, 15 char name + suffix + flags (0x8000 = group)
public enum NetBIOSNameService {

    public static let defaultTimeout: TimeInterval = 0.7
    public static let defaultRetries = 1
    public static let port: UInt16 = 137

    /// Queries `address` (IPv4 literal) for its NetBIOS name table. Returns nil on timeout
    /// or when the reply cannot be parsed. Never blocks longer than
    /// `timeout * (retries + 1)` and never runs on the caller's thread.
    public static func query(address: String,
                             timeout: TimeInterval = defaultTimeout,
                             retries: Int = defaultRetries) async -> NetBIOSNames? {
        guard isIPv4(address) else { return nil }
        let attempts = max(1, retries + 1)
        var last: NetBIOSNames?
        for attempt in 0..<attempts {
            if Task.isCancelled { break }
            let transactionID = UInt16.random(in: 1...UInt16.max)
            let result: NetBIOSNames? = await BlockingRunner.run {
                sendAndReceive(address: address, timeout: timeout, transactionID: transactionID)
            }
            if let result, !result.isEmpty { return result }
            if result != nil { last = result }
            if attempt + 1 < attempts {
                try? await Task.sleep(nanoseconds: 30_000_000)
            }
        }
        return last
    }

    // MARK: Packet building

    public static func queryPacket(transactionID: UInt16) -> [UInt8] {
        var bytes: [UInt8] = [
            UInt8(transactionID >> 8), UInt8(transactionID & 0xFF),
            0x00, 0x00,             // flags: query
            0x00, 0x01,             // QDCOUNT
            0x00, 0x00,             // ANCOUNT
            0x00, 0x00,             // NSCOUNT
            0x00, 0x00,             // ARCOUNT
            0x20,                   // label length 32
        ]
        // Second level encoding of "*" followed by 15 NUL bytes.
        var raw = [UInt8](repeating: 0, count: 16)
        raw[0] = 0x2A
        for byte in raw {
            bytes.append(0x41 + (byte >> 4))
            bytes.append(0x41 + (byte & 0x0F))
        }
        bytes.append(0x00)          // root label
        bytes.append(contentsOf: [0x00, 0x21])  // QTYPE NBSTAT
        bytes.append(contentsOf: [0x00, 0x01])  // QCLASS IN
        return bytes
    }

    // MARK: Packet parsing

    /// Parses a NBSTAT response. Tolerates compression pointers, a missing question section
    /// and truncated entries; returns nil only when the header itself is unusable.
    public static func parseResponse(_ data: [UInt8]) -> NetBIOSNames? {
        guard data.count >= 12 else { return nil }
        let questionCount = Int(be16(data, 4))
        let answerCount = Int(be16(data, 6))
        guard questionCount < 64, answerCount < 256 else { return nil }

        var offset = 12
        for _ in 0..<questionCount {
            guard let next = skipName(data, offset), next + 4 <= data.count else { return nil }
            offset = next + 4
        }

        var entries: [NetBIOSNameEntry] = []
        for _ in 0..<answerCount {
            guard let afterName = skipName(data, offset), afterName + 10 <= data.count else { break }
            let type = be16(data, afterName)
            let rdLength = Int(be16(data, afterName + 8))
            let rdataStart = afterName + 10
            let rdataEnd = rdataStart + rdLength
            guard rdataEnd <= data.count else { break }

            if type == 0x0021, rdLength >= 1 {
                var cursor = rdataStart
                let entryCount = Int(data[cursor])
                cursor += 1
                for _ in 0..<entryCount {
                    guard cursor + 18 <= rdataEnd else { break }
                    let name = decodeName(data, cursor)
                    let suffix = data[cursor + 15]
                    let flags = be16(data, cursor + 16)
                    cursor += 18
                    guard !name.isEmpty else { continue }
                    entries.append(NetBIOSNameEntry(name: name,
                                                    suffix: suffix,
                                                    isGroup: (flags & 0x8000) != 0))
                }
            }
            offset = rdataEnd
        }

        guard !entries.isEmpty else { return nil }
        return names(from: entries)
    }

    /// Picks the workstation (unique, suffix 0x00) and workgroup (group, suffix 0x00).
    public static func names(from entries: [NetBIOSNameEntry]) -> NetBIOSNames {
        let workstation = entries.first { !$0.isGroup && $0.suffix == 0x00 }?.name
            ?? entries.first { !$0.isGroup && $0.suffix == 0x20 }?.name
        let workgroup = entries.first { $0.isGroup && $0.suffix == 0x00 }?.name
        return NetBIOSNames(workstation: workstation, workgroup: workgroup, entries: entries)
    }

    // MARK: Socket

    static func sendAndReceive(address: String, timeout: TimeInterval, transactionID: UInt16) -> NetBIOSNames? {
        var socketAddress = sockaddr_in()
        socketAddress.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        socketAddress.sin_family = sa_family_t(AF_INET)
        socketAddress.sin_port = port.bigEndian
        guard address.withCString({ inet_pton(AF_INET, $0, &socketAddress.sin_addr) }) == 1 else {
            return nil
        }

        let descriptor = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard descriptor >= 0 else { return nil }
        defer { close(descriptor) }

        var timevalValue = timeval(tv_sec: 0,
                                   tv_usec: suseconds_t(max(0.05, timeout) * 1_000_000))
        setsockopt(descriptor, SOL_SOCKET, SO_RCVTIMEO, &timevalValue,
                   socklen_t(MemoryLayout<timeval>.size))

        let packet = queryPacket(transactionID: transactionID)
        let sent = packet.withUnsafeBytes { buffer -> Int in
            withUnsafePointer(to: socketAddress) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { addressPointer in
                    sendto(descriptor, buffer.baseAddress, buffer.count, 0, addressPointer,
                           socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
        guard sent == packet.count else { return nil }

        var pollDescriptor = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
        let milliseconds = Int32(max(50, timeout * 1000))
        let ready = poll(&pollDescriptor, 1, milliseconds)
        guard ready > 0, (pollDescriptor.revents & Int16(POLLIN)) != 0 else { return nil }

        var buffer = [UInt8](repeating: 0, count: 2048)
        let received = recv(descriptor, &buffer, buffer.count, 0)
        guard received >= 12 else { return nil }
        guard be16(buffer, 0) == transactionID else { return nil }
        return parseResponse(Array(buffer[0..<received]))
    }

    // MARK: Helpers

    static func be16(_ data: [UInt8], _ offset: Int) -> UInt16 {
        guard offset + 1 < data.count else { return 0 }
        return (UInt16(data[offset]) << 8) | UInt16(data[offset + 1])
    }

    /// Advances past a (possibly compressed) DNS name, returning the offset after it.
    static func skipName(_ data: [UInt8], _ start: Int) -> Int? {
        var offset = start
        var labels = 0
        while offset < data.count {
            let length = data[offset]
            if length & 0xC0 == 0xC0 {
                return offset + 2 <= data.count ? offset + 2 : nil
            }
            if length == 0 { return offset + 1 }
            offset += Int(length) + 1
            labels += 1
            if labels > 127 { return nil }
        }
        return nil
    }

    static func decodeName(_ data: [UInt8], _ offset: Int) -> String {
        var bytes: [UInt8] = []
        for index in 0..<15 {
            let byte = data[offset + index]
            if byte >= 0x20 && byte < 0x7F { bytes.append(byte) }
        }
        let raw = String(decoding: bytes, as: UTF8.self)
        return raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func isIPv4(_ address: String) -> Bool {
        var value = in_addr()
        return address.withCString({ inet_pton(AF_INET, $0, &value) }) == 1
    }
}
