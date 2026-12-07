import XCTest
import Darwin
@testable import NetScopeKit

final class PortScannerTests: XCTestCase {

    // MARK: - Loopback fixtures (no external network)

    /// A socket that is bound and listening on a loopback address.
    private final class Listener {
        let descriptor: Int32
        let port: Int
        let address: String
        private var closed = false

        init?(family: String) {
            let ipv6 = family == "ipv6"
            let fd = socket(ipv6 ? AF_INET6 : AF_INET, SOCK_STREAM, 0)
            guard fd >= 0 else { return nil }
            var on: Int32 = 1
            _ = setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &on, socklen_t(MemoryLayout<Int32>.size))

            if ipv6 {
                var addr = sockaddr_in6()
                addr.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
                addr.sin6_family = sa_family_t(AF_INET6)
                addr.sin6_port = 0
                addr.sin6_addr = in6addr_loopback
                let rc = withUnsafePointer(to: &addr) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in6>.size))
                    }
                }
                guard rc == 0, listen(fd, 8) == 0 else { close(fd); return nil }
                var bound = sockaddr_in6()
                var length = socklen_t(MemoryLayout<sockaddr_in6>.size)
                let got = withUnsafeMutablePointer(to: &bound) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        getsockname(fd, $0, &length)
                    }
                }
                guard got == 0 else { close(fd); return nil }
                self.descriptor = fd
                self.port = Int(bound.sin6_port.bigEndian)
                self.address = "::1"
            } else {
                var addr = sockaddr_in()
                addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
                addr.sin_family = sa_family_t(AF_INET)
                addr.sin_port = 0
                addr.sin_addr.s_addr = inet_addr("127.0.0.1")
                let rc = withUnsafePointer(to: &addr) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                    }
                }
                guard rc == 0, listen(fd, 8) == 0 else { close(fd); return nil }
                var bound = sockaddr_in()
                var length = socklen_t(MemoryLayout<sockaddr_in>.size)
                let got = withUnsafeMutablePointer(to: &bound) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        getsockname(fd, $0, &length)
                    }
                }
                guard got == 0 else { close(fd); return nil }
                self.descriptor = fd
                self.port = Int(bound.sin_port.bigEndian)
                self.address = "127.0.0.1"
            }
        }

        deinit { closeNow() }

        func closeNow() {
            guard !closed else { return }
            closed = true
            close(descriptor)
        }
    }

    private final class Progress: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [Double] = []

        func record(_ value: Double) {
            lock.lock()
            values.append(value)
            lock.unlock()
        }

        var all: [Double] {
            lock.lock()
            defer { lock.unlock() }
            return values
        }
    }

    // MARK: - Tests

    func testScansLoopbackIPv4() async throws {
        guard let open = Listener(family: "ipv4") else {
            return XCTFail("could not bind a loopback listener")
        }
        // A port that was just released is almost certainly closed.
        guard let squatter = Listener(family: "ipv4") else { return XCTFail("bind failed") }
        let closedPort = squatter.port
        squatter.closeNow()

        let scanner = PortScanner(concurrency: 8)
        let progress = Progress()
        let result = await scanner.scan(address: "127.0.0.1",
                                        ports: [closedPort, open.port],
                                        timeout: 0.5) { progress.record($0) }

        XCTAssertEqual(result, [open.port], "only the listening port is open, results are sorted")
        XCTAssertEqual(progress.all.last, 1.0, "progress must finish at 1.0")
        XCTAssertTrue(progress.all.allSatisfy { $0 >= 0 && $0 <= 1 })
        XCTAssertGreaterThan(progress.all.count, 0)
    }

    func testScansLoopbackIPv6() async throws {
        guard let open = Listener(family: "ipv6") else {
            throw XCTSkip("this host cannot bind ::1")
        }
        let scanner = PortScanner(concurrency: 4)
        let result = await scanner.scan(address: "::1", ports: [open.port], timeout: 0.5) { _ in }
        XCTAssertEqual(result, [open.port])
    }

    func testUnroutableAddressYieldsNothing() async {
        let scanner = PortScanner(concurrency: 4)
        let start = Date()
        let result = await scanner.scan(address: "192.0.2.1", ports: [9], timeout: 0.3) { _ in }
        XCTAssertEqual(result, [])
        XCTAssertLessThan(Date().timeIntervalSince(start), 3.0)
    }

    func testInvalidAddressReturnsEmptyAndCompletesProgress() async {
        let scanner = PortScanner(concurrency: 4)
        let progress = Progress()
        let result = await scanner.scan(address: "not an address", ports: [80]) { progress.record($0) }
        XCTAssertEqual(result, [])
        XCTAssertEqual(progress.all, [1.0])

        let empty = await scanner.scan(address: "127.0.0.1", ports: []) { _ in }
        XCTAssertEqual(empty, [])
    }

    func testLinkLocalScopeSuffixIsAccepted() async {
        // Must resolve (or cleanly fail) without trapping; nothing needs to be open.
        let scanner = PortScanner(concurrency: 2)
        let result = await scanner.scan(address: "fe80::1%en0", ports: [80], timeout: 0.2) { _ in }
        XCTAssertTrue(result.isEmpty || result == [80])
        _ = await scanner.scan(address: "fe80::1%lo0", ports: [80], timeout: 0.2) { _ in }
    }

    func testCancellationIsPrompt() async {
        let scanner = PortScanner(concurrency: 32)
        let progress = Progress()

        let task = Task {
            await scanner.scan(address: "192.168.0.1",
                               ports: Array(1...900),
                               timeout: 2.0) { progress.record($0) }
        }

        try? await Task.sleep(nanoseconds: 150_000_000)
        let cancelStart = Date()
        await scanner.cancel()
        _ = await task.value
        let elapsed = Date().timeIntervalSince(cancelStart)
        XCTAssertLessThan(elapsed, 1.0, "cancel() must unwind the scan promptly (got \(elapsed)s)")
    }

    func testDuplicateAndInvalidPortsAreIgnored() async throws {
        guard let open = Listener(family: "ipv4") else { return XCTFail("bind failed") }
        let scanner = PortScanner(concurrency: 4)
        let result = await scanner.scan(address: open.address,
                                        ports: [open.port, open.port, 0, 70000, -1],
                                        timeout: 0.5) { _ in }
        XCTAssertEqual(result, [open.port])
    }

    // MARK: - Integration (real gateway, skipped when unreachable)

    func testGatewayScanIntegration() async throws {
        let scanner = PortScanner(concurrency: 16)
        let result = await scanner.scan(address: "192.168.0.1", ports: [80, 443, 12345], timeout: 1.0) { _ in }
        if result.isEmpty {
            throw XCTSkip("gateway 192.168.0.1 is unreachable from this host")
        }
        XCTAssertEqual(result, [80, 443], "expected exactly 80 and 443, got \(result)")
    }
}
