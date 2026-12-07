import XCTest
@testable import NetScopeKit

/// The table must never show one device twice: an IPv6 neighbour whose MAC was not in
/// the ARP cache is tied to its IPv4 row by the resolved name.
final class ConsolidationTests: XCTestCase {

    func testIPv6OnlyRowMergesIntoIPv4RowByResolvedName() {
        let v4 = NetworkHost(ipv4: "192.168.0.31", mdnsName: "AVR.local",
                             ping: .online, latencyMS: 4, lastSeen: Date())
        let v6 = NetworkHost(ipv6Global: "2a02:8070:8980:7700:807:157:ce9e:75cb",
                             mdnsName: "avr", ping: .noPing, lastHeardVia: .ndp)

        let merged = LiveScanService.consolidate([v4, v6])

        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].ipv4, "192.168.0.31")
        XCTAssertEqual(merged[0].ipv6Global, "2a02:8070:8980:7700:807:157:ce9e:75cb")
        XCTAssertEqual(merged[0].ping, PingState.online, "the better evidence wins")
    }

    func testIPv6OnlyRowMergesByUsableMAC() {
        let mac = "74:42:7f:68:64:c3"
        let v4 = NetworkHost(ipv4: "192.168.0.1", mac: mac, ping: .online)
        let v6 = NetworkHost(ipv6Global: "fe80::1", mac: mac, ping: .noPing)

        let merged = LiveScanService.consolidate([v4, v6])
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].mac, mac)
    }

    func testTwoIPv4HostsWithTheSameNameStaySeparate() {
        let a = NetworkHost(ipv4: "192.168.0.10", mdnsName: "esp-1.local")
        let b = NetworkHost(ipv4: "192.168.0.11", mdnsName: "esp-1.local")

        XCTAssertEqual(LiveScanService.consolidate([a, b]).count, 2,
                       "a shared generic name must not collapse two addressed devices")
    }

    func testVirtualisedMACsAreNotUsedForIdentity() {
        XCTAssertFalse(LiveScanService.usableMAC("02:00:00:00:00:00"))
        XCTAssertFalse(LiveScanService.usableMAC("00:00:00:00:00:00"))
        XCTAssertFalse(LiveScanService.usableMAC(nil))
        XCTAssertFalse(LiveScanService.usableMAC("nonsense"))
        XCTAssertTrue(LiveScanService.usableMAC("74:42:7f:68:64:c3"))

        let a = NetworkHost(ipv4: "192.168.0.168", mac: "02:00:00:00:00:00")
        let b = NetworkHost(ipv6Global: "2a02::1", mac: "02:00:00:00:00:00")
        XCTAssertEqual(LiveScanService.consolidate([a, b]).count, 2,
                       "the hypervisor placeholder is not a device identity")
    }

    func testDuplicateAddressesCollapseToOneRow() {
        let a = NetworkHost(ipv4: "192.168.0.5", ping: .noPing, openPorts: [80])
        let b = NetworkHost(ipv4: "192.168.0.5", ping: .online, openPorts: [443])

        let merged = LiveScanService.consolidate([a, b])
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].openPorts, [80, 443])
        XCTAssertEqual(merged[0].ping, PingState.online)
    }
}
