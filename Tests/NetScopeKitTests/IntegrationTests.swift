import XCTest
@testable import NetScopeKit

/// Local, thread-safe collector for values produced by `@Sendable` callbacks.
final class ReplyCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [PingReply?] = []

    func append(_ reply: PingReply?) {
        lock.lock()
        storage.append(reply)
        lock.unlock()
    }

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return storage.count
    }

    var replies: [PingReply] {
        lock.lock()
        defer { lock.unlock() }
        return storage.compactMap { $0 }
    }
}

final class IntegrationTests: XCTestCase {
    private func skipOnCI() throws {
        try XCTSkipIf(ProcessInfo.processInfo.environment["CI"] != nil,
                      "integration test — needs a real network stack")
    }

    func testPingLoopback() async throws {
        try skipOnCI()
        let engine = PingEngine(maxConcurrent: 2)
        let answer = await engine.ping("127.0.0.1", timeoutMilliseconds: 700)
        let reply = try XCTUnwrap(answer, "127.0.0.1 must answer ICMP echo")
        XCTAssertEqual(reply.address, "127.0.0.1")
        XCTAssertGreaterThanOrEqual(reply.latencyMS, 0)
        XCTAssertLessThan(reply.latencyMS, 1000)
    }

    func testTCPProbeGateway() async throws {
        try skipOnCI()
        let sweeper = TCPSweeper(concurrency: 8)
        let measured = await sweeper.probe(address: "192.168.0.1", port: 80, timeout: 1.0)
        let latency = try XCTUnwrap(measured, "the gateway must accept TCP on 80")
        XCTAssertGreaterThanOrEqual(latency, 0)
        XCTAssertLessThan(latency, 1000)
    }

    func testDiscoverySweepFindsGateway() async throws {
        try skipOnCI()
        let sweeper = TCPSweeper(concurrency: 64)
        let result = await sweeper.sweep(addresses: ["192.168.0.1", "192.168.0.254"],
                                         ports: [80, 443, 22], timeout: 0.6) { _, _, _ in }
        XCTAssertEqual(result["192.168.0.1"]?.sorted(), [80, 443])
    }

    func testPingAllReportsEveryAddress() async throws {
        try skipOnCI()
        let engine = PingEngine(maxConcurrent: 4)
        let collector = ReplyCollector()
        let addresses = ["127.0.0.1", "::1", "192.168.0.1"]
        await engine.pingAll(addresses, timeoutMilliseconds: 700) { reply in
            collector.append(reply)
        }
        XCTAssertEqual(collector.count, addresses.count, "one callback per address, failures included")
        XCTAssertGreaterThanOrEqual(collector.replies.count, 2)
    }

    func testPingIPv6LoopbackUsesPing6() async throws {
        try skipOnCI()
        let engine = PingEngine(maxConcurrent: 2)
        let answer = await engine.ping("::1", timeoutMilliseconds: 700)
        let reply = try XCTUnwrap(answer)
        XCTAssertEqual(reply.address, "::1")
    }
}
