import Darwin
import Foundation

/// TCP connect scanner built on non-blocking `connect(2)` + `poll(2)`.
///
/// Sockets are multiplexed in batches of `concurrency`; no thread is blocked per probe, so a
/// `/24` × 7 port discovery sweep costs a handful of `poll` calls. `SO_NOSIGPIPE` is set on
/// every socket, every descriptor is closed on every path and a failed connect is a plain
/// "closed" answer (`EHOSTUNREACH`, `ECONNREFUSED`, `ENETUNREACH` … are not errors).
public actor TCPSweeper {
    /// Maximum number of sockets connected at the same time (one batch).
    public nonisolated let concurrency: Int

    private var active: [Operation] = []
    private static let workQueue = DispatchQueue(label: "org.netscope.tcp-sweeper", qos: .userInitiated,
                                                 attributes: .concurrent)

    public init(concurrency: Int = 192) {
        self.concurrency = max(1, min(concurrency, 4096))
    }

    /// Cancels every probe/sweep currently running. Their sockets are closed and the calls
    /// return what they have collected so far. New calls are unaffected.
    public func cancel() {
        let running = active
        active.removeAll()
        for operation in running { operation.cancel() }
    }

    /// Connects once. Returns the connect latency in milliseconds, or `nil` when the port is
    /// closed, filtered or the timeout expired.
    public func probe(address: String, port: Int, timeout: TimeInterval = 0.6) async -> Double? {
        guard let endpoint = Endpoint(address: address, port: port) else { return nil }
        let operation = Operation()
        active.append(operation)
        defer { finish(operation) }

        let results = await withTaskCancellationHandler {
            await Self.runBatchAsync([endpoint], timeout: max(0.05, timeout), operation: operation)
        } onCancel: {
            operation.cancel()
        }
        return results.first?.latencyMS
    }

    /// Scans the cartesian product of addresses and ports. Calls `onOpenPort` for every open
    /// port as soon as its batch resolved and returns the open ports per address, sorted.
    ///
    /// The product is generated batch by batch, so even 65 535 ports × 254 addresses only ever
    /// holds `concurrency` sockets and endpoints in memory.
    @discardableResult
    public func sweep(addresses: [String], ports: [Int], timeout: TimeInterval,
                      onOpenPort: @escaping @Sendable (String, Int, Double) -> Void) async -> [String: [Int]] {
        let cleanPorts = Array(Set(ports.filter { (1...65_535).contains($0) })).sorted()
        var seenAddresses = Set<String>()
        let cleanAddresses = addresses.filter { seenAddresses.insert($0).inserted }
        guard !cleanPorts.isEmpty, !cleanAddresses.isEmpty else { return [:] }

        let operation = Operation()
        active.append(operation)
        defer { finish(operation) }

        var openPorts: [String: [Int]] = [:]
        var cursor = 0
        let total = cleanAddresses.count * cleanPorts.count
        let effectiveTimeout = max(0.05, timeout)

        while cursor < total {
            if Task.isCancelled || operation.isCancelled { break }
            let upper = min(cursor + concurrency, total)
            var batch: [Endpoint] = []
            batch.reserveCapacity(upper - cursor)
            for position in cursor..<upper {
                let address = cleanAddresses[position / cleanPorts.count]
                let port = cleanPorts[position % cleanPorts.count]
                if let endpoint = Endpoint(address: address, port: port) {
                    batch.append(endpoint)
                }
            }
            cursor = upper
            guard !batch.isEmpty else { continue }

            let resolved = await Self.runBatchAsync(batch, timeout: effectiveTimeout, operation: operation)
            for hit in resolved {
                let endpoint = batch[hit.index]
                openPorts[endpoint.address, default: []].append(endpoint.port)
                onOpenPort(endpoint.address, endpoint.port, hit.latencyMS)
            }
        }

        return openPorts.mapValues { $0.sorted() }
    }

    // MARK: - Bookkeeping

    private func finish(_ operation: Operation) {
        active.removeAll { $0 === operation }
    }

    private struct Hit {
        let index: Int
        let latencyMS: Double
    }

    // MARK: - Endpoint

    private struct Endpoint {
        let address: String
        let port: Int
        let family: Int32
        let storage: sockaddr_storage
        let length: socklen_t

        init?(address: String, port: Int) {
            guard (1...65_535).contains(port) else { return nil }
            let host = address.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !host.isEmpty, !host.hasPrefix("-") else { return nil }

            var storage = sockaddr_storage()
            var length: socklen_t = 0
            var family: Int32 = 0

            if let ipv4 = IPv4Address(host) {
                var sin = sockaddr_in()
                sin.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
                sin.sin_family = sa_family_t(AF_INET)
                sin.sin_port = in_port_t(UInt16(port).bigEndian)
                sin.sin_addr.s_addr = UInt32(bigEndian: ipv4.raw)
                withUnsafeBytes(of: sin) { source in
                    withUnsafeMutableBytes(of: &storage) { destination in
                        destination.copyBytes(from: source)
                    }
                }
                length = socklen_t(MemoryLayout<sockaddr_in>.size)
                family = AF_INET
            } else {
                let parts = host.split(separator: "%", maxSplits: 1, omittingEmptySubsequences: false)
                guard parts.count >= 1, parts.count <= 2 else { return nil }
                var sin6 = sockaddr_in6()
                sin6.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
                sin6.sin6_family = sa_family_t(AF_INET6)
                sin6.sin6_port = in_port_t(UInt16(port).bigEndian)
                let parsed = parts[0].withCString { pointer in
                    inet_pton(AF_INET6, pointer, &sin6.sin6_addr)
                }
                guard parsed == 1 else { return nil }
                if parts.count == 2 {
                    let zone = String(parts[1])
                    guard !zone.isEmpty, zone.count <= 32 else { return nil }
                    sin6.sin6_scope_id = if_nametoindex(zone)
                }
                withUnsafeBytes(of: sin6) { source in
                    withUnsafeMutableBytes(of: &storage) { destination in
                        destination.copyBytes(from: source)
                    }
                }
                length = socklen_t(MemoryLayout<sockaddr_in6>.size)
                family = AF_INET6
            }

            self.address = host
            self.port = port
            self.family = family
            self.storage = storage
            self.length = length
        }
    }

    // MARK: - Blocking engine (runs on the dedicated queue, never on the actor)

    private static func runBatchAsync(_ batch: [Endpoint], timeout: TimeInterval,
                                      operation: Operation) async -> [Hit] {
        await withCheckedContinuation { continuation in
            workQueue.async {
                continuation.resume(returning: runBatch(batch, timeout: timeout, operation: operation))
            }
        }
    }

    private static func runBatch(_ batch: [Endpoint], timeout: TimeInterval,
                                 operation: Operation) -> [Hit] {
        var hits: [Hit] = []
        var pending: [(index: Int, fd: Int32)] = []

        let started = DispatchTime.now().uptimeNanoseconds
        let deadline = started &+ UInt64(max(0.01, timeout) * 1_000_000_000)

        for (index, endpoint) in batch.enumerated() {
            if operation.isCancelled { break }

            let fd = socket(endpoint.family, SOCK_STREAM, 0)
            guard fd >= 0 else { continue }

            var noSigPipe: Int32 = 1
            _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
            _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL, 0) | O_NONBLOCK)

            var storage = endpoint.storage
            let status = withUnsafePointer(to: &storage) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketAddress in
                    connect(fd, socketAddress, endpoint.length)
                }
            }

            if status == 0 {
                hits.append(Hit(index: index, latencyMS: elapsedMilliseconds(since: started)))
                close(fd)
                continue
            }

            switch errno {
            case EINPROGRESS, EALREADY, EINTR:
                pending.append((index: index, fd: fd))
            default:
                // ECONNREFUSED, EHOSTUNREACH, ENETUNREACH, ETIMEDOUT, EACCES … — simply closed.
                close(fd)
            }
        }

        while !pending.isEmpty {
            if operation.isCancelled { break }
            let now = DispatchTime.now().uptimeNanoseconds
            guard now < deadline else { break }

            let remainingMilliseconds = Int32(min(max(Double(deadline - now) / 1_000_000, 1), 100))
            var descriptors = pending.map { pollfd(fd: $0.fd, events: Int16(POLLOUT), revents: 0) }
            let ready = descriptors.withUnsafeMutableBufferPointer { buffer in
                poll(buffer.baseAddress, nfds_t(buffer.count), remainingMilliseconds)
            }

            if ready < 0 {
                if errno == EINTR { continue }
                break
            }
            if ready == 0 { continue }   // slice elapsed, re-check deadline/cancellation

            var stillPending: [(index: Int, fd: Int32)] = []
            for (position, descriptor) in descriptors.enumerated() {
                let entry = pending[position]
                guard descriptor.revents != 0 else {
                    stillPending.append(entry)
                    continue
                }
                var socketError: Int32 = 0
                var size = socklen_t(MemoryLayout<Int32>.size)
                let ok = getsockopt(entry.fd, SOL_SOCKET, SO_ERROR, &socketError, &size)
                if ok == 0, socketError == 0 {
                    hits.append(Hit(index: entry.index, latencyMS: elapsedMilliseconds(since: started)))
                }
                close(entry.fd)
            }
            pending = stillPending
        }

        for entry in pending { close(entry.fd) }
        return hits
    }

    private static func elapsedMilliseconds(since start: UInt64) -> Double {
        let now = DispatchTime.now().uptimeNanoseconds
        guard now >= start else { return 0 }
        return Double(now - start) / 1_000_000
    }
}

/// Per-call cancellation flag, shared between the actor (cancel) and the blocking batch.
private final class Operation: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }
}
