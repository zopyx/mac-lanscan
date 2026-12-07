import XCTest
@testable import NetScopeKit

final class TCPSweepTests: XCTestCase {
    func testInvalidAddressesAreRejectedWithoutTouchingTheNetwork() async {
        let sweeper = TCPSweeper(concurrency: 4)
        let start = Date()
        for address in ["", "localhost", "192.168.0.999", "-1", "192.168.0.1/24", "fe80::-1"] {
            let latency = await sweeper.probe(address: address, port: 80, timeout: 0.2)
            XCTAssertNil(latency, "\(address) is not a connectable address")
        }
        XCTAssertLessThan(Date().timeIntervalSince(start), 0.2)
    }

    func testInvalidPortsAreRejected() async {
        let sweeper = TCPSweeper(concurrency: 4)
        for port in [0, -1, 65_536, 100_000] {
            let latency = await sweeper.probe(address: "192.168.0.1", port: port, timeout: 0.2)
            XCTAssertNil(latency)
        }
    }

    func testSweepWithEmptyInputReturnsEmptyDictionary() async {
        let sweeper = TCPSweeper(concurrency: 4)
        let result = await sweeper.sweep(addresses: [], ports: [80], timeout: 0.1) { _, _, _ in }
        XCTAssertTrue(result.isEmpty)
        let noPorts = await sweeper.sweep(addresses: ["192.168.0.1"], ports: [], timeout: 0.1) { _, _, _ in }
        XCTAssertTrue(noPorts.isEmpty)
    }

    func testDefaultConcurrencyIsBounded() async {
        XCTAssertEqual(TCPSweeper().concurrency, 192)
        XCTAssertEqual(TCPSweeper(concurrency: 0).concurrency, 1)
        XCTAssertEqual(TCPSweeper(concurrency: 10_000).concurrency, 4096)
    }

    func testCancellingAnIdleSweeperIsHarmless() async {
        let sweeper = TCPSweeper(concurrency: 2)
        await sweeper.cancel()
        await sweeper.cancel()
        // A cancelled sweeper must not wedge: the next probe still answers quickly (port 1 on
        // loopback is refused immediately).
        let start = Date()
        let latency = await sweeper.probe(address: "127.0.0.1", port: 1, timeout: 0.3)
        XCTAssertNil(latency)
        XCTAssertLessThan(Date().timeIntervalSince(start), 0.3)
    }
}
