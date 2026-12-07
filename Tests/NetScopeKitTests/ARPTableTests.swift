import XCTest
@testable import NetScopeKit

final class ARPTableTests: XCTestCase {
    // MARK: - arp -an fixture

    private let arpFixture = """
    ? (192.168.0.1) at 74:42:7f:68:64:c3 on en0 ifscope [ethernet]
    ? (192.168.0.2) at (incomplete) on en0 ifscope [ethernet]
    ? (192.168.0.3) at a:b:c:d:e:f on en1 ifscope [ethernet]
    ? (192.168.0.4) at ff:ff:ff:ff:ff:ff on en0 ifscope permanent [ethernet]
    ? (192.168.0.5) at 0:0:0:0:0:0 on en0 ifscope permanent [ethernet]
    ? (192.168.0.6) at 74:42:7F:68:64:C4 on en0 ifscope [ethernet]
    this line is not arp output at all
    """

    func testARPLineParser() {
        let entries = ARPTable.parseARPLines(arpFixture)
        XCTAssertEqual(entries.count, 6, "every well-formed arp line must produce one entry")

        XCTAssertEqual(entries[0].ip, "192.168.0.1")
        XCTAssertEqual(entries[0].mac, "74:42:7f:68:64:c3")
        XCTAssertEqual(entries[0].interface, "en0")

        XCTAssertEqual(entries[1].ip, "192.168.0.2")
        XCTAssertNil(entries[1].mac, "(incomplete) must be kept with an unknown MAC")
        XCTAssertEqual(entries[1].interface, "en0")

        XCTAssertEqual(entries[2].ip, "192.168.0.3")
        XCTAssertEqual(entries[2].mac, "0a:0b:0c:0d:0e:0f", "single digit octets are normalised")
        XCTAssertEqual(entries[2].interface, "en1")

        XCTAssertEqual(entries[3].ip, "192.168.0.4")
        XCTAssertNil(entries[3].mac, "broadcast MACs never identify a host")

        XCTAssertEqual(entries[4].ip, "192.168.0.5")
        XCTAssertNil(entries[4].mac, "all-zero MACs are unknown")

        XCTAssertEqual(entries[5].ip, "192.168.0.6")
        XCTAssertEqual(entries[5].mac, "74:42:7f:68:64:c4", "MACs are lower-cased and colon separated")
    }

    func testARPLineParserSkipsEmptyAndMalformed() {
        XCTAssertTrue(ARPTable.parseARPLines("").isEmpty)
        XCTAssertTrue(ARPTable.parseARPLines("\n\n").isEmpty)
        XCTAssertTrue(ARPTable.parseARPLines("? (no address) at 74:42:7f:68:64:c3 on en0").isEmpty)
        XCTAssertNil(ARPTable.parseARPLines("? (192.168.0.1) at 74:42").first?.mac,
                     "a truncated MAC must not be invented")

        // No " on <if>" part: the entry is still useful, the interface stays empty.
        let withoutInterface = ARPTable.parseARPLines("? (192.168.0.1) at 74:42:7f:68:64:c3")
        XCTAssertEqual(withoutInterface.count, 1)
        XCTAssertEqual(withoutInterface.first?.interface, "")
        XCTAssertEqual(withoutInterface.first?.mac, "74:42:7f:68:64:c3")
    }

    func testARPEntriesAreUniqueAndSorted() {
        let duplicates = """
        ? (192.168.0.9) at aa:bb:cc:dd:ee:01 on en0 ifscope [ethernet]
        ? (192.168.0.9) at (incomplete) on en0 ifscope [ethernet]
        ? (192.168.0.10) at aa:bb:cc:dd:ee:02 on en0 ifscope [ethernet]
        ? (192.168.0.2) at aa:bb:cc:dd:ee:03 on en0 ifscope [ethernet]
        """
        let entries = ARPTable.sorted(ARPTable.deduplicated(ARPTable.parseARPLines(duplicates)))
        XCTAssertEqual(entries.map(\.ip), ["192.168.0.2", "192.168.0.9", "192.168.0.10"])
        XCTAssertEqual(entries[1].mac, "aa:bb:cc:dd:ee:01", "the resolved row wins over the shadow row")
    }

    // MARK: - MAC formatting

    func testMACFormatting() {
        XCTAssertEqual(MACFormat.normalize("74:42:7f:68:64:c3"), "74:42:7f:68:64:c3")
        XCTAssertEqual(MACFormat.normalize("74:42:7F:68:64:C3"), "74:42:7f:68:64:c3")
        XCTAssertEqual(MACFormat.normalize("7442.7f68.64c3"), "74:42:7f:68:64:c3")
        XCTAssertEqual(MACFormat.normalize("74427F6864C3"), "74:42:7f:68:64:c3")
        XCTAssertEqual(MACFormat.normalize("1:2:3:4:5:6"), "01:02:03:04:05:06")
        XCTAssertNil(MACFormat.normalize("(incomplete)"))
        XCTAssertNil(MACFormat.normalize("74:42:7f:68:64"))
        XCTAssertNil(MACFormat.normalize("74:42:7f:68:64:zz"))
        XCTAssertNil(MACFormat.normalize(""))
    }

    func testMACUsability() {
        XCTAssertTrue(MACFormat.isUsable("02:00:00:00:00:00"))
        XCTAssertFalse(MACFormat.isUsable("00:00:00:00:00:00"))
        XCTAssertFalse(MACFormat.isUsable("ff:ff:ff:ff:ff:ff"))
        XCTAssertFalse(MACFormat.isUsable("01:00:5e:00:00:fb"), "multicast addresses are not hosts")
        XCTAssertEqual(MACFormat.format(bytes: [0x74, 0x42, 0x7f, 0x68, 0x64, 0xc3]), "74:42:7f:68:64:c3")
        XCTAssertNil(MACFormat.format(bytes: [0, 0, 0, 0, 0, 0]))
        XCTAssertNil(MACFormat.format(bytes: [1, 2, 3]))
    }

    // MARK: - sysctl message buffer

    func testStructAlignmentAssumptions() {
        // The message walker relies on these sizes; they match the macOS SDK headers (verified
        // with sizeof() in C).
        XCTAssertEqual(MemoryLayout<rt_msghdr2>.size, 92)
        XCTAssertEqual(MemoryLayout<sockaddr_dl>.size, 20)
    }

    func testRouteMessageParserReadsIPv4Neighbour() throws {
        // RTAX_IFP carries the interface name in a real message; without it the parser
        // falls back to if_indextoname(), which is machine dependent — never assert on that.
        let message = routeMessage([
            (0, sockaddrIn("192.168.0.1")),
            (1, sockaddrDL(name: "en0", mac: [0x74, 0x42, 0x7f, 0x68, 0x64, 0xc3])),
            (4, sockaddrDL(name: "en0", mac: [])),
        ])
        let records = RouteMessages.parse(message, count: message.count, family: AF_INET)
        let record = try XCTUnwrap(records.first)
        XCTAssertEqual(records.count, 1)
        XCTAssertEqual(record.ip, "192.168.0.1")
        XCTAssertEqual(record.mac, "74:42:7f:68:64:c3")
        XCTAssertEqual(record.interface, "en0")
        XCTAssertEqual(record.interfaceIndex, 14)
    }

    func testRouteMessageParserHandlesShadowEntry() throws {
        // macOS keeps "shadow" entries for unresolved neighbours: AF_LINK gateway without a
        // hardware address, interface name carried in RTAX_IFP.
        let message = routeMessage([
            (0, sockaddrIn("192.168.0.2")),
            (1, sockaddrDL(name: "", mac: [])),
            (4, sockaddrDL(name: "en0", mac: [])),
        ])
        let records = RouteMessages.parse(message, count: message.count, family: AF_INET)
        let record = try XCTUnwrap(records.first)
        XCTAssertEqual(record.ip, "192.168.0.2")
        XCTAssertNil(record.mac)
        XCTAssertEqual(record.interface, "en0")
    }

    func testRouteMessageParserWalksSeveralMessages() {
        let first = routeMessage([
            (0, sockaddrIn("192.168.0.1")),
            (1, sockaddrDL(name: "en0", mac: [0x74, 0x42, 0x7f, 0x68, 0x64, 0xc3])),
            (4, sockaddrDL(name: "en0", mac: [])),
        ])
        let second = routeMessage([
            (0, sockaddrIn("192.168.0.2")),
            (1, sockaddrDL(name: "en1", mac: [0xaa, 0xbb, 0xcc, 0xdd, 0xee, 0x01])),
            (4, sockaddrDL(name: "en1", mac: [])),
        ])
        let buffer = first + second
        let records = RouteMessages.parse(buffer, count: buffer.count, family: AF_INET)
        XCTAssertEqual(records.map(\.ip), ["192.168.0.1", "192.168.0.2"])
        XCTAssertEqual(records.map(\.interface), ["en0", "en1"])
    }

    func testRouteMessageParserSurvivesTruncatedBuffer() {
        let message = routeMessage([
            (0, sockaddrIn("192.168.0.1")),
            (1, sockaddrDL(name: "en0", mac: [0x74, 0x42, 0x7f, 0x68, 0x64, 0xc3])),
        ])
        for length in [0, 1, 40, MemoryLayout<rt_msghdr2>.size, message.count - 1] {
            let slice = Array(message.prefix(length))
            let records = RouteMessages.parse(slice, count: slice.count, family: AF_INET)
            XCTAssertLessThanOrEqual(records.count, 1, "truncated input must not fabricate records")
        }
    }

    func testLiveARPTableDoesNotCrashOnEmptyCache() {
        // The cache of this host is empty; repeated calls from any thread must stay clean.
        for _ in 0..<3 {
            let entries = ARPTable.entries()
            XCTAssertEqual(entries.count, Set(entries.map { $0.ip + $0.interface }).count)
        }
    }

    // MARK: - Fixture helpers

    private func sockaddrIn(_ ip: String) -> [UInt8] {
        var sin = sockaddr_in()
        sin.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        sin.sin_family = sa_family_t(AF_INET)
        _ = ip.withCString { inet_pton(AF_INET, $0, &sin.sin_addr) }
        return withUnsafeBytes(of: sin) { Array($0) }
    }

    private func sockaddrDL(name: String, mac: [UInt8]) -> [UInt8] {
        let nameBytes = Array(name.utf8)
        let length = 8 + nameBytes.count + mac.count
        var bytes = [UInt8](repeating: 0, count: length)
        bytes[0] = UInt8(length)
        bytes[1] = UInt8(AF_LINK)
        bytes[2] = 0
        bytes[3] = 14                       // sdl_index (en0), big endian
        bytes[4] = 6                        // IFT_ETHER
        bytes[5] = UInt8(nameBytes.count)
        bytes[6] = UInt8(mac.count)
        bytes[7] = 0
        for (index, byte) in nameBytes.enumerated() { bytes[8 + index] = byte }
        for (index, byte) in mac.enumerated() { bytes[8 + nameBytes.count + index] = byte }
        return bytes
    }

    private func routeMessage(_ sockaddrs: [(index: Int, bytes: [UInt8])]) -> [UInt8] {
        var body: [UInt8] = []
        var mask: Int32 = 0
        for entry in sockaddrs {
            mask |= Int32(1) << Int32(entry.index)
            body.append(contentsOf: entry.bytes)
            while body.count % 4 != 0 { body.append(0) }
        }
        var header = rt_msghdr2()
        header.rtm_msglen = UInt16(MemoryLayout<rt_msghdr2>.size + body.count)
        header.rtm_version = UInt8(RTM_VERSION)
        header.rtm_type = UInt8(RTM_GET)
        header.rtm_index = 14
        header.rtm_flags = 0x405
        header.rtm_addrs = mask
        var bytes = withUnsafeBytes(of: header) { Array($0) }
        bytes.append(contentsOf: body)
        return bytes
    }
}
