import XCTest
@testable import NetScopeKit

final class PingTests: XCTestCase {
    func testLatencyParsing() {
        XCTAssertEqual(PingEngine.parseLatency("64 bytes from 192.168.0.1: icmp_seq=0 ttl=64 time=4.123 ms"), 4.123)
        XCTAssertEqual(PingEngine.parseLatency("64 bytes from 192.168.0.1: icmp_seq=0 ttl=64 time=0.062 ms"), 0.062)
        XCTAssertEqual(PingEngine.parseLatency("16 bytes from ::1, icmp_seq=0 hlim=64 time=0.078 ms"), 0.078)
        XCTAssertEqual(PingEngine.parseLatency("64 bytes from 10.0.0.1: time<1 ms"), 1.0)
        XCTAssertEqual(PingEngine.parseLatency("""
        PING 192.168.0.1 (192.168.0.1): 56 data bytes
        64 bytes from 192.168.0.1: icmp_seq=0 ttl=64 time=12.500 ms
        """), 12.5)
    }

    func testLatencyParsingIgnoresStatistics() {
        let noReply = """
        PING 192.168.0.77 (192.168.0.77): 56 data bytes

        --- 192.168.0.77 ping statistics ---
        1 packets transmitted, 0 packets received, 100.0% packet loss
        """
        XCTAssertNil(PingEngine.parseLatency(noReply))
        XCTAssertNil(PingEngine.parseLatency("round-trip min/avg/max/stddev = 4.123/4.123/4.123/0.000 ms"))
        XCTAssertNil(PingEngine.parseLatency(""))
    }

    func testIPv4Arguments() {
        XCTAssertEqual(PingEngine.arguments(for: "192.168.0.1", timeoutMilliseconds: 700),
                       ["-c", "1", "-n", "-W", "700", "-t", "1", "192.168.0.1"])
        XCTAssertEqual(PingEngine.arguments(for: "192.168.0.1", timeoutMilliseconds: 10),
                       ["-c", "1", "-n", "-W", "50", "-t", "1", "192.168.0.1"],
                       "timeouts are clamped to a sane lower bound")
    }

    func testIPv6ArgumentsAndBinary() {
        XCTAssertEqual(PingEngine.arguments(for: "::1", timeoutMilliseconds: 700), ["-c", "1", "-n", "::1"])
        XCTAssertEqual(PingEngine.executable(for: "::1", path: "/sbin/ping"), "/sbin/ping6")
        XCTAssertEqual(PingEngine.executable(for: "fe80::1%en0", path: "/sbin/ping"), "/sbin/ping6")
        XCTAssertEqual(PingEngine.executable(for: "192.168.0.1", path: "/sbin/ping"), "/sbin/ping")
        XCTAssertEqual(PingEngine.executable(for: "192.168.0.1", path: "/usr/local/bin/ping.exe"),
                       "/usr/local/bin/ping.exe", "a custom path is left untouched for IPv4")
    }

    func testAddressValidation() {
        XCTAssertTrue(PingEngine.isPingable("192.168.0.1"))
        XCTAssertTrue(PingEngine.isPingable("::1"))
        XCTAssertTrue(PingEngine.isPingable("fe80::1%en0"))
        XCTAssertFalse(PingEngine.isPingable(""))
        XCTAssertFalse(PingEngine.isPingable("example.com"))
        XCTAssertFalse(PingEngine.isPingable("-c"))
        XCTAssertFalse(PingEngine.isPingable("192.168.0.1; rm -rf /"))
        XCTAssertFalse(PingEngine.isPingable("fe80::1%bad zone"))
        XCTAssertFalse(PingEngine.isPingable("fe80::1%"))
        XCTAssertFalse(PingEngine.isIPv6("192.168.0.1"))
        XCTAssertTrue(PingEngine.isIPv6("::1"))
    }

    func testRequiresPrivilegesIsFalse() {
        XCTAssertFalse(PingEngine.requiresPrivileges())
    }

    func testInvalidAddressReturnsNilWithoutLaunching() async {
        let engine = PingEngine(maxConcurrent: 2)
        let start = Date()
        let reply = await engine.ping("not-an-address", timeoutMilliseconds: 700)
        XCTAssertNil(reply)
        XCTAssertLessThan(Date().timeIntervalSince(start), 0.1)
    }
}
