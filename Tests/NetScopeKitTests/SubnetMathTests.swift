import XCTest
@testable import NetScopeKit

final class SubnetMathTests: XCTestCase {
    private func makeInterface(ipv4: String?, netmask: String?, isLoopback: Bool = false) -> InterfaceInfo {
        InterfaceInfo(name: "en0", displayName: "Wi-Fi", ipv4: ipv4, netmask: netmask,
                      broadcast: nil, isLoopback: isLoopback)
    }

    func testRangeForSlash24() throws {
        let range = try XCTUnwrap(SubnetMath.range(for: makeInterface(ipv4: "192.168.0.168", netmask: "255.255.255.0")))
        XCTAssertEqual(range.start, "192.168.0.1")
        XCTAssertEqual(range.end, "192.168.0.254")
    }

    func testRangeForSlash16() throws {
        let range = try XCTUnwrap(SubnetMath.range(for: makeInterface(ipv4: "10.1.2.3", netmask: "255.255.0.0")))
        XCTAssertEqual(range.start, "10.1.0.1")
        XCTAssertEqual(range.end, "10.1.255.254")
    }

    func testRangeForPointToPointMasks() throws {
        let slash30 = try XCTUnwrap(SubnetMath.range(for: makeInterface(ipv4: "192.168.5.6", netmask: "255.255.255.252")))
        XCTAssertEqual(slash30.start, "192.168.5.5")
        XCTAssertEqual(slash30.end, "192.168.5.6")

        let slash32 = try XCTUnwrap(SubnetMath.range(for: makeInterface(ipv4: "192.168.5.6", netmask: "255.255.255.255")))
        XCTAssertEqual(slash32.start, "192.168.5.6")
        XCTAssertEqual(slash32.end, "192.168.5.6")
    }

    func testLoopbackIsASingleHost() throws {
        let range = try XCTUnwrap(SubnetMath.range(for: makeInterface(ipv4: "127.0.0.1", netmask: "255.0.0.0", isLoopback: true)))
        XCTAssertEqual(range.start, "127.0.0.1")
        XCTAssertEqual(range.end, "127.0.0.1")
    }

    func testRangeWithoutIPv4IsNil() {
        XCTAssertNil(SubnetMath.range(for: makeInterface(ipv4: nil, netmask: nil)))
        XCTAssertNil(SubnetMath.range(for: makeInterface(ipv4: "not-an-ip", netmask: "255.255.255.0")))
    }

    func testAddressListIsInclusive() throws {
        let addresses = try SubnetMath.addresses(from: "192.168.0.1", to: "192.168.0.4")
        XCTAssertEqual(addresses, ["192.168.0.1", "192.168.0.2", "192.168.0.3", "192.168.0.4"])
    }

    func testAddressListCrossesOctetBoundaries() throws {
        let addresses = try SubnetMath.addresses(from: "192.168.0.254", to: "192.168.1.1")
        XCTAssertEqual(addresses, ["192.168.0.254", "192.168.0.255", "192.168.1.0", "192.168.1.1"])
    }

    func testMalformedInputThrowsInvalidRange() {
        XCTAssertThrowsError(try SubnetMath.addresses(from: "192.168.0.256", to: "192.168.0.10")) { error in
            guard case ScanError.invalidRange(let message) = error else {
                return XCTFail("expected ScanError.invalidRange, got \(error)")
            }
            XCTAssertTrue(message.contains("Ungültiger Adressbereich"))
        }
        XCTAssertThrowsError(try SubnetMath.addresses(from: "", to: "192.168.0.10"))
        XCTAssertThrowsError(try SubnetMath.addresses(from: "192.168.0.1", to: "192.168.0"))
    }

    func testReversedRangeThrowsInvalidRange() {
        XCTAssertThrowsError(try SubnetMath.addresses(from: "192.168.0.20", to: "192.168.0.10")) { error in
            guard case ScanError.invalidRange(let message) = error else {
                return XCTFail("expected ScanError.invalidRange, got \(error)")
            }
            XCTAssertTrue(message.lowercased().contains("hinter") || message.lowercased().contains("greater"))
        }
    }

    func testMaximumSizeIsAcceptedAndOneMoreIsRejected() throws {
        // 10.0.0.1 – 10.1.0.0 is exactly 65536 addresses.
        XCTAssertEqual(SubnetMath.addressCount(from: "10.0.0.1", to: "10.1.0.0"), 65_536)
        let addresses = try SubnetMath.addresses(from: "10.0.0.1", to: "10.1.0.0")
        XCTAssertEqual(addresses.count, 65_536)
        XCTAssertEqual(addresses.first, "10.0.0.1")
        XCTAssertEqual(addresses.last, "10.1.0.0")

        // One address more must not allocate anything.
        XCTAssertEqual(SubnetMath.addressCount(from: "10.0.0.1", to: "10.1.0.1"), 65_537)
        XCTAssertThrowsError(try SubnetMath.addresses(from: "10.0.0.1", to: "10.1.0.1")) { error in
            guard case ScanError.invalidRange(let message) = error else {
                return XCTFail("expected ScanError.invalidRange, got \(error)")
            }
            XCTAssertTrue(message.contains("65536"))
        }
    }

    func testAddressCountRejectsInvalidInput() {
        XCTAssertNil(SubnetMath.addressCount(from: "192.168.0.20", to: "192.168.0.10"))
        XCTAssertNil(SubnetMath.addressCount(from: "nope", to: "192.168.0.10"))
        XCTAssertEqual(SubnetMath.addressCount(from: "192.168.0.1", to: "192.168.0.1"), 1)
    }
}
