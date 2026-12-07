import XCTest
@testable import NetScopeKit

/// Regression tests for the two shared-model defects found during integration:
/// netmask prefix counting and the locally-administered MAC bit.
final class AddressRegressionTests: XCTestCase {

    func testPrefixLengthCountsMaskBits() {
        let cases: [(String, Int)] = [
            ("255.255.255.0", 24),
            ("255.255.0.0", 16),
            ("255.255.255.255", 32),
            ("0.0.0.0", 0),
            ("255.255.255.128", 25),
            ("255.255.255.254", 31),
            ("255.0.0.0", 8),
        ]
        for (mask, expected) in cases {
            XCTAssertEqual(IPv4Address(mask)?.prefixLength, expected, "netmask \(mask)")
        }
    }

    func testSubnetCIDRUsesTheRealPrefix() {
        let iface = InterfaceInfo(name: "en0", displayName: "Wi-Fi",
                                  ipv4: "192.168.0.168", netmask: "255.255.255.0")
        XCTAssertEqual(iface.subnetCIDR, "192.168.0.0/24")
    }

    func testLocallyAdministeredBitIsReadFromTheOctet() {
        // 0x74 = 0111 0100 → globally unique (AVM, Fritz!Box)
        XCTAssertFalse(MACAddress.isLocallyAdministered("74:42:7f:68:64:c3"))
        // 0x76 = 0111 0110 → locally administered
        XCTAssertTrue(MACAddress.isLocallyAdministered("76:42:7f:68:64:c3"))
        // 0x02 → locally administered, the usual virtual NIC prefix
        XCTAssertTrue(MACAddress.isLocallyAdministered("02:00:00:00:00:00"))
        XCTAssertTrue(MACAddress.isLocallyAdministered("aa:bb:cc:dd:ee:ff"))
        XCTAssertFalse(MACAddress.isLocallyAdministered("f0:18:98:12:34:56"))
        XCTAssertFalse(MACAddress.isLocallyAdministered("not-a-mac"))
    }

    func testVendorLookupStillResolvesTheAVMPrefix() async {
        // The bug above made every 74:… address look randomised; keep the real lookup green.
        let vendor = await Vendors.shared.vendor(forMAC: "74:42:7f:68:64:c3")
        XCTAssertEqual(vendor?.isEmpty, false, "AVM prefix must resolve through the OUI table")
        let randomised = await Vendors.shared.vendor(forMAC: "02:00:00:00:00:00")
        XCTAssertNil(randomised)
    }
}
