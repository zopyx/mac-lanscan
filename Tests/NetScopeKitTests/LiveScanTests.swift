import XCTest
@testable import NetScopeKit

/// End-to-end check of the real scan pipeline against whatever network this Mac is on.
/// Skipped in CI and on machines without an active IPv4 interface.
final class LiveScanTests: XCTestCase {

    func testLiveScanFindsDevices() async throws {
        try XCTSkipIf(ProcessInfo.processInfo.environment["CI"] != nil, "live network test")

        let service = LiveScanService()
        let interfaces = await service.interfaces()
        guard let iface = interfaces.first(where: { $0.isPrimary && $0.ipv4 != nil }) else {
            throw XCTSkip("no primary IPv4 interface")
        }

        var config = ScanConfiguration(interfaceName: iface.name)
        config.resolvesNames = true
        config.portScanEnabled = false
        config.timeoutMilliseconds = 600

        let collector = HostCollector()
        try await service.scan(configuration: config) { event in
            collector.consume(event)
        }

        let hosts = collector.hosts
        print("LIVE SCAN: \(iface.name) \(iface.ipv4 ?? "?")/\(iface.netmask ?? "?") → \(hosts.count) devices")
        for host in hosts.sorted(by: { ($0.ipv4 ?? "") < ($1.ipv4 ?? "") }) {
            let name = host.displayName.isEmpty ? "-" : host.displayName
            print(String(format: "  %-15@ %-8@ %-18@ %@ %@",
                         host.ipv4 ?? "-" as NSString,
                         (host.mac ?? "-") as NSString,
                         name as NSString,
                         host.ping.rawValue as NSString,
                         (host.identification ?? host.vendor ?? "") as NSString))
        }

        XCTAssertGreaterThanOrEqual(hosts.count, 1, "a live LAN must yield at least the gateway or this Mac")
        XCTAssertTrue(hosts.contains { $0.ipv4 == iface.ipv4 }, "the local interface address must be reported")
    }
}

/// Collects streamed hosts off the scan callback without data races.
private final class HostCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String: NetworkHost] = [:]

    func consume(_ event: ScanEvent) {
        guard case .host(let host) = event else { return }
        lock.lock()
        storage[host.id] = host
        lock.unlock()
    }

    var hosts: [NetworkHost] {
        lock.lock(); defer { lock.unlock() }
        return Array(storage.values)
    }
}
