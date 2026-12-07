import Foundation
import Darwin

/// Unprivileged TCP port scanner.
///
/// Each probe is a non-blocking `connect(2)` followed by `poll(2)` in short
/// slices, so a scan never blocks a thread longer than ~50 ms and honours
/// `cancel()` promptly. File descriptors are always closed, `SO_NOSIGPIPE` is
/// set on every socket (a peer that resets the connection must not kill us).
///
/// The actor is re-entrant while it awaits the task group, which is what lets
/// `cancel()` land on a running scan.
public actor PortScanner {

    /// Maximum number of probes in flight at once.
    private let concurrency: Int

    /// Token of the scan currently running, if any.
    private var activeToken: ScanToken?

    public init(concurrency: Int = 256) {
        self.concurrency = max(1, min(concurrency, 2048))
    }

    /// Scans `ports` on `address` (an IPv4 or IPv6 literal, optionally with a
    /// `%en0` scope suffix) and returns the open ports in ascending order.
    ///
    /// `onProgress` receives `completed / total` in `0...1`. It is coalesced to
    /// at most ~200 updates for large port lists and always ends at 1.0.
    /// Cancelling returns the ports found so far.
    public func scan(address: String,
                     ports: [Int],
                     timeout: TimeInterval = 0.8,
                     onProgress: @escaping @Sendable (Double) -> Void) async -> [Int] {
        activeToken?.cancel()
        let token = ScanToken()
        activeToken = token
        defer { if activeToken === token { activeToken = nil } }

        guard let target = PortTarget(address: address) else {
            onProgress(1)
            return []
        }

        // Deduplicate, validate and sort so progress is deterministic.
        var seen = Set<Int>()
        var portList: [Int] = []
        portList.reserveCapacity(ports.count)
        for port in ports where (1...65535).contains(port) {
            if seen.insert(port).inserted { portList.append(port) }
        }
        portList.sort()

        let total = portList.count
        guard total > 0 else {
            onProgress(1)
            return []
        }

        let timeoutMilliseconds = Int32((min(max(timeout, 0.001), 120) * 1000).rounded())
        let window = min(concurrency, total)
        let reportEvery = max(1, total / 200)

        var open: [Int] = []
        var completed = 0
        var lastReported = -1

        await withTaskGroup(of: ProbeResult.self) { group in
            var next = 0
            while next < window {
                let port = portList[next]
                next += 1
                group.addTask {
                    await PortScanner.probe(target: target, port: port,
                                            timeoutMilliseconds: timeoutMilliseconds, token: token)
                }
            }

            while let result = await group.next() {
                completed += 1
                if result.isOpen { open.append(result.port) }

                if token.isCancelled {
                    // Stop feeding; let in-flight probes (each ≤ 50 ms) drain.
                    next = total
                } else if next < total {
                    let port = portList[next]
                    next += 1
                    group.addTask {
                        await PortScanner.probe(target: target, port: port,
                                                timeoutMilliseconds: timeoutMilliseconds, token: token)
                    }
                }

                if completed == total || completed - lastReported >= reportEvery {
                    lastReported = completed
                    onProgress(Double(completed) / Double(total))
                }
            }
        }

        if completed < total {
            onProgress(Double(completed) / Double(total))
        }
        return open.sorted()
    }

    /// Aborts the running scan. In-flight probes return within ~50 ms.
    public func cancel() {
        activeToken?.cancel()
    }

    // MARK: - Probing

    /// GCD queue rather than the cooperative pool: a blocking `poll(2)` must
    /// not starve Swift concurrency threads.
    private static let probeQueue = DispatchQueue(label: "de.zopyx.netscope.portscan",
                                                  qos: .userInitiated,
                                                  attributes: .concurrent)

    private static func probe(target: PortTarget,
                              port: Int,
                              timeoutMilliseconds: Int32,
                              token: ScanToken) async -> ProbeResult {
        await withCheckedContinuation { (continuation: CheckedContinuation<ProbeResult, Never>) in
            probeQueue.async {
                let isOpen = connectProbe(target: target, port: port,
                                          timeoutMilliseconds: timeoutMilliseconds, token: token)
                continuation.resume(returning: ProbeResult(port: port, isOpen: isOpen))
            }
        }
    }

    private static func connectProbe(target: PortTarget,
                                     port: Int,
                                     timeoutMilliseconds: Int32,
                                     token: ScanToken) -> Bool {
        var storage = target.storage
        let family = Int32(storage.ss_family)
        guard family == AF_INET || family == AF_INET6 else { return false }

        withUnsafeMutablePointer(to: &storage) { pointer in
            switch family {
            case AF_INET:
                pointer.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { sin in
                    sin.pointee.sin_port = in_port_t(UInt16(port)).bigEndian
                }
            default:
                pointer.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { sin6 in
                    sin6.pointee.sin6_port = in_port_t(UInt16(port)).bigEndian
                }
            }
        }

        let descriptor = socket(family, SOCK_STREAM, 0)
        guard descriptor >= 0 else { return false }
        defer { close(descriptor) }

        var on: Int32 = 1
        _ = setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))

        let flags = fcntl(descriptor, F_GETFL, 0)
        if flags >= 0 {
            _ = fcntl(descriptor, F_SETFL, flags | O_NONBLOCK)
        }

        let result: Int32 = withUnsafePointer(to: &storage) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { address in
                connect(descriptor, address, target.length)
            }
        }

        if result == 0 { return true }
        guard errno == EINPROGRESS else { return false }

        let slice: Int32 = 50
        var waited: Int32 = 0
        while waited < timeoutMilliseconds {
            if token.isCancelled { return false }

            var descriptorSet = pollfd(fd: descriptor, events: Int16(POLLOUT), revents: 0)
            let step = min(slice, timeoutMilliseconds - waited)
            let ready = poll(&descriptorSet, 1, step)

            if ready > 0 {
                var error: Int32 = 0
                var length = socklen_t(MemoryLayout<Int32>.size)
                guard getsockopt(descriptor, SOL_SOCKET, SO_ERROR, &error, &length) == 0 else {
                    return false
                }
                return error == 0
            }
            if ready == 0 {
                waited += step
                continue
            }
            if errno == EINTR { continue }
            return false
        }
        return false
    }
}

// MARK: - Helpers

private struct ProbeResult: Sendable {
    let port: Int
    let isOpen: Bool
}

/// A resolved numeric endpoint. The sockaddr bytes are immutable after init.
private struct PortTarget: @unchecked Sendable {
    var storage: sockaddr_storage
    var length: socklen_t

    init?(address: String) {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        var hints = addrinfo()
        hints.ai_flags = AI_NUMERICHOST | AI_NUMERICSERV
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM

        var info: UnsafeMutablePointer<addrinfo>?
        let status = getaddrinfo(trimmed, "0", &hints, &info)
        guard status == 0, let first = info else { return nil }
        defer { freeaddrinfo(first) }

        var resolved = sockaddr_storage()
        let size = Int(first.pointee.ai_addrlen)
        guard size > 0, size <= MemoryLayout<sockaddr_storage>.size,
              let source = first.pointee.ai_addr else { return nil }

        withUnsafeMutableBytes(of: &resolved) { destination in
            destination.copyBytes(from: UnsafeRawBufferPointer(start: source, count: size))
        }
        self.storage = resolved
        self.length = first.pointee.ai_addrlen
    }
}

/// Cancellation flag shared between the actor and blocking probe threads.
private final class ScanToken: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }
}
