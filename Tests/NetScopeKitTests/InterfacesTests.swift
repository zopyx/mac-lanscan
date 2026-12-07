import XCTest
@testable import NetScopeKit

final class InterfacesTests: XCTestCase {
    func testEveryInterfaceIsWellFormed() {
        let interfaces = Interfaces.all()
        XCTAssertEqual(interfaces.count, Set(interfaces.map(\.name)).count, "no duplicate interface names")

        for interface in interfaces {
            XCTAssertFalse(interface.name.isEmpty)
            XCTAssertFalse(interface.displayName.isEmpty, "\(interface.name) needs a friendly name")
            if let mac = interface.mac {
                XCTAssertNotNil(MACFormat.normalize(mac), "\(mac) must be colon separated")
                XCTAssertEqual(mac, mac.lowercased())
            }
            if let ipv4 = interface.ipv4 {
                XCTAssertNotNil(IPv4Address(ipv4), "\(ipv4) must be a dotted quad")
            }
            if let netmask = interface.netmask {
                XCTAssertNotNil(IPv4Address(netmask))
            }
            for address in interface.ipv6Global {
                XCTAssertTrue(address.contains(":"))
                XCTAssertFalse(address.contains("%"), "zone ids must not leak into the model")
            }
            if let linkLocal = interface.ipv6LinkLocal {
                XCTAssertTrue(linkLocal.hasPrefix("fe80"), "\(linkLocal) is not link-local")
            }
        }
    }

    func testAtMostOnePrimaryInterface() {
        let primaries = Interfaces.all().filter(\.isPrimary)
        XCTAssertLessThanOrEqual(primaries.count, 1)
        for primary in primaries {
            XCTAssertFalse(primary.isLoopback, "loopback can never be the primary interface")
            XCTAssertNotNil(primary.ipv4, "the default route lives on an IPv4 interface here")
        }
    }

    func testPrimaryInterfaceIsSortedFirst() {
        let interfaces = Interfaces.all()
        guard let first = interfaces.first else { return }
        if interfaces.contains(where: \.isPrimary) {
            XCTAssertTrue(first.isPrimary, "the primary interface is listed first")
        }
    }

    func testLoopbackIsReportedButFlagged() {
        let loopback = Interfaces.all().first { $0.name == "lo0" }
        guard let loopback else { return }   // not every sandbox has a BSD lo0
        XCTAssertTrue(loopback.isLoopback)
        XCTAssertFalse(loopback.isPrimary)
        XCTAssertEqual(loopback.ipv4, "127.0.0.1")
        XCTAssertNil(loopback.mac)
    }

    func testInactiveInterfacesAreHidden() {
        for interface in Interfaces.all() where !interface.isLoopback {
            // Every listed interface must be either IPv4 scannable or a physical en* link.
            XCTAssertTrue(interface.ipv4 != nil || interface.name.hasPrefix("en"),
                          "\(interface.name) is not scannable")
        }
    }

    func testSubnetRangeMatchesPrimaryAddress() throws {
        guard let primary = Interfaces.all().first(where: \.isPrimary),
              let range = SubnetMath.range(for: primary) else { return }
        let mask = try XCTUnwrap(primary.netmask).split(separator: ".").compactMap { Int($0) }
        XCTAssertEqual(mask.count, 4)
        // The start of the range must be inside the same subnet as the interface address.
        let start = try XCTUnwrap(IPv4Address(range.start))
        let address = try XCTUnwrap(IPv4Address(try XCTUnwrap(primary.ipv4)))
        let netmask = try XCTUnwrap(IPv4Address(try XCTUnwrap(primary.netmask)))
        XCTAssertEqual(start.raw & netmask.raw, address.raw & netmask.raw)
    }
}
