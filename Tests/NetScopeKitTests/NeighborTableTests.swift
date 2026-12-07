import XCTest
@testable import NetScopeKit

final class NeighborTableTests: XCTestCase {
    private let ndpFixture = """
    Neighbor                                Linklayer Address  Netif Expire    St Flgs Prbs
    fe80::4b2:3d40:71d3:3343%en0            74:42:7f:68:64:c3  en0 23s        S  R
    fe80::1%en0                             (incomplete)       en0 expired    I  R
    ff02::1%en0                             33:33:00:00:00:01  en0 permanent  R
    fe80::aaaa:bbbb:cccc:dddd%awdl0         2:0:0:0:0:0        awdl0 permanent R
    ::1%lo0                                 00:00:00:00:00:00  lo0 permanent  R
    2a02:8070:8980:7700::1                  aa:bb:cc:dd:ee:ff  en0 1s         S  R
    """

    func testNDPParser() {
        let entries = NeighborTable.parseNDPLines(ndpFixture)
        XCTAssertEqual(entries.count, 3, "incomplete, multicast, all-zero and loopback rows are dropped")

        XCTAssertEqual(entries[0].address, "fe80::4b2:3d40:71d3:3343", "zone ids are stripped")
        XCTAssertEqual(entries[0].mac, "74:42:7f:68:64:c3")
        XCTAssertEqual(entries[0].interface, "en0")

        XCTAssertEqual(entries[1].address, "fe80::aaaa:bbbb:cccc:dddd")
        XCTAssertEqual(entries[1].mac, "02:00:00:00:00:00")
        XCTAssertEqual(entries[1].interface, "awdl0")

        XCTAssertEqual(entries[2].address, "2a02:8070:8980:7700::1")
        XCTAssertEqual(entries[2].interface, "en0")
    }

    func testNDPParserRespectsOwnAddresses() {
        let entries = NeighborTable.parseNDPLines(ndpFixture, ownAddresses: ["fe80::4b2:3d40:71d3:3343"])
        XCTAssertFalse(entries.contains { $0.address == "fe80::4b2:3d40:71d3:3343" })
        XCTAssertEqual(entries.count, 2)
    }

    func testNDPParserHandlesGarbage() {
        XCTAssertTrue(NeighborTable.parseNDPLines("").isEmpty)
        XCTAssertTrue(NeighborTable.parseNDPLines("Neighbor Linklayer Address Netif Expire").isEmpty)
        XCTAssertTrue(NeighborTable.parseNDPLines("fe80::1%en0\n").isEmpty, "too few columns")
        XCTAssertTrue(NeighborTable.parseNDPLines("::%en0 aa:bb:cc:dd:ee:ff en0 1s S R").isEmpty)
    }

    func testZoneStripping() {
        XCTAssertEqual(NeighborTable.stripZone("fe80::1%en0"), "fe80::1")
        XCTAssertEqual(NeighborTable.stripZone("fe80::1"), "fe80::1")
        XCTAssertEqual(NeighborTable.stripZone("%en0"), "")
    }

    func testIPv6Formatting() {
        // fe80::1
        var linkLocal = [UInt8](repeating: 0, count: 16)
        linkLocal[0] = 0xfe
        linkLocal[1] = 0x80
        linkLocal[15] = 0x01
        XCTAssertEqual(Ipv6Format.string(linkLocal), "fe80::1")
        XCTAssertTrue(Ipv6Format.isLinkLocal(linkLocal))

        // All zero
        XCTAssertEqual(Ipv6Format.string([UInt8](repeating: 0, count: 16)), "::")
        // Loopback
        var loopback = [UInt8](repeating: 0, count: 16)
        loopback[15] = 1
        XCTAssertEqual(Ipv6Format.string(loopback), "::1")
        // IPv4 mapped
        let mapped: [UInt8] = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xff, 0xff, 192, 168, 0, 1]
        XCTAssertEqual(Ipv6Format.string(mapped), "::ffff:192.168.0.1")
        // Embedded scope id (macOS route table form fe80:000e::…) is normalised
        var scoped: [UInt8] = [0xfe, 0x80, 0x00, 0x0e, 0, 0, 0, 0, 0x04, 0xb2, 0x3d, 0x40, 0x71, 0xd3, 0x33, 0x43]
        XCTAssertEqual(Ipv6Format.string(scoped), "fe80::4b2:3d40:71d3:3343")
        // A global address that happens to have a non-zero second group keeps it
        scoped[0] = 0x2a
        XCTAssertEqual(Ipv6Format.string(scoped), "2a80:e::4b2:3d40:71d3:3343")
        XCTAssertNil(Ipv6Format.string([1, 2, 3]))
    }

    func testLiveNeighborTableDoesNotCrash() {
        let entries = NeighborTable.entries()
        XCTAssertEqual(entries.count, Set(entries.map { $0.address + $0.interface }).count)
        for entry in entries {
            XCTAssertFalse(entry.address.contains("%"), "zone ids must be stripped")
            XCTAssertFalse(entry.address.hasPrefix("ff"), "multicast entries must be filtered")
        }
    }
}
