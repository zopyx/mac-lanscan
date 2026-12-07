import XCTest
@testable import NetScopeKit

final class PortCatalogTests: XCTestCase {

    func testTop1000Shape() {
        let ports = PortCatalog.top1000
        XCTAssertEqual(ports.count, 1000)
        XCTAssertEqual(Set(ports).count, 1000, "top1000 must not contain duplicates")
        XCTAssertEqual(ports, ports.sorted(), "top1000 must be ascending")
        XCTAssertTrue(ports.allSatisfy { (1...65535).contains($0) })
        XCTAssertTrue(ports.contains(80))
        XCTAssertTrue(ports.contains(443))
        XCTAssertTrue(ports.contains(22))
    }

    func testCommonIsSane() {
        let common = PortCatalog.common
        XCTAssertFalse(common.isEmpty)
        XCTAssertEqual(Set(common).count, common.count)
        XCTAssertEqual(common, common.sorted())
        for expected in [22, 53, 80, 443, 445, 554, 62078, 9100, 32400] {
            XCTAssertTrue(common.contains(expected), "common should contain \(expected)")
        }
    }

    func testPresetExpansion() {
        XCTAssertEqual(PortCatalog.ports(for: .common), PortCatalog.common)
        XCTAssertEqual(PortCatalog.ports(for: .top1000), PortCatalog.top1000)

        let full = PortCatalog.ports(for: .fullRange)
        XCTAssertEqual(full.count, 1024)
        XCTAssertEqual(full.first, 1)
        XCTAssertEqual(full.last, 1024)

        let all = PortCatalog.ports(for: .all)
        XCTAssertEqual(all.count, 65535)
        XCTAssertEqual(all.first, 1)
        XCTAssertEqual(all.last, 65535)

        let custom = PortCatalog.ports(for: .custom([443, 22, 22, 0, 70000, 80]))
        XCTAssertEqual(custom, [22, 80, 443], "custom ports are filtered, deduplicated and sorted")
        XCTAssertEqual(PortCatalog.ports(for: .custom([])), [])
    }

    func testServiceNames() {
        XCTAssertEqual(PortCatalog.name(for: 22), "ssh")
        XCTAssertEqual(PortCatalog.name(for: 53), "domain")
        XCTAssertEqual(PortCatalog.name(for: 80), "http")
        XCTAssertEqual(PortCatalog.name(for: 139), "smb")
        XCTAssertEqual(PortCatalog.name(for: 445), "smb")
        XCTAssertEqual(PortCatalog.name(for: 443), "https")
        XCTAssertEqual(PortCatalog.name(for: 554), "rtsp")
        XCTAssertEqual(PortCatalog.name(for: 62078), "iphone-sync")
        XCTAssertEqual(PortCatalog.name(for: 9100), "jetdirect")
        XCTAssertEqual(PortCatalog.name(for: 32400), "plex")
        XCTAssertEqual(PortCatalog.name(for: 5000), "airplay")
        XCTAssertEqual(PortCatalog.name(for: 7000), "airplay")
        XCTAssertNil(PortCatalog.name(for: 65534))
    }

    func testLabel() {
        XCTAssertEqual(PortCatalog.label(for: 443), "443 · https")
        XCTAssertEqual(PortCatalog.label(for: 22), "22 · ssh")
        XCTAssertEqual(PortCatalog.label(for: 65534), "65534")
    }

    func testEveryTopPortHasAName() {
        for port in PortCatalog.top1000 {
            XCTAssertNotNil(PortCatalog.name(for: port), "missing name for \(port)")
        }
    }
}
