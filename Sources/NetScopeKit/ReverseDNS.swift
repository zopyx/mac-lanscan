import Foundation
import Darwin

// MARK: - Blocking helpers

/// Runs small blocking socket calls on a dedicated thread so callers never block the
/// cooperative pool or the main thread. Every helper is bounded by a timeout.
enum BlockingRunner {

    /// Fire-and-forget blocking work; waits for the closure to finish.
    static func run<T: Sendable>(_ body: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { (continuation: CheckedContinuation<T, Never>) in
            Thread.detachNewThread {
                continuation.resume(returning: body())
            }
        }
    }

    /// Blocking work with a hard deadline. Whichever finishes first wins; the loser is
    /// dropped (its thread is left to die on its own, which is acceptable for the short
    /// socket timeouts used here).
    static func runWithTimeout<T: Sendable>(timeout: TimeInterval,
                                            _ body: @escaping @Sendable () -> T) async -> T? {
        let gate = ResumeGate<T>()
        return await withCheckedContinuation { (continuation: CheckedContinuation<T?, Never>) in
            gate.install(continuation)
            Thread.detachNewThread {
                gate.resume(body())
            }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + max(0.01, timeout)) {
                gate.resume(nil)
            }
        }
    }
}

/// Resumes a continuation exactly once, from whichever thread gets there first.
final class ResumeGate<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T?, Never>?
    private var finished = false

    func install(_ continuation: CheckedContinuation<T?, Never>) {
        lock.lock()
        if finished {
            lock.unlock()
            continuation.resume(returning: nil)
            return
        }
        self.continuation = continuation
        lock.unlock()
    }

    func resume(_ value: T?) {
        lock.lock()
        if finished {
            lock.unlock()
            return
        }
        finished = true
        let continuation = self.continuation
        self.continuation = nil
        lock.unlock()
        continuation?.resume(returning: value)
    }
}

// MARK: - Reverse DNS

/// Best-effort PTR lookup built on `getnameinfo(NI_NAMEREQD)`.
public enum ReverseDNS {

    public static let defaultTimeout: TimeInterval = 1.2

    /// Reverse name for an IPv4/IPv6 literal, or nil when there is none / it times out.
    /// The trailing root dot is stripped and useless answers ("unknown", the address
    /// itself, "localhost") are rejected.
    public static func lookup(address: String,
                              interfaceName: String? = nil,
                              timeout: TimeInterval = defaultTimeout) async -> String? {
        let raw: String?? = await BlockingRunner.runWithTimeout(timeout: timeout) { () -> String? in
            performPTR(address: address, interfaceName: interfaceName)
        }
        guard let name = raw ?? nil else { return nil }
        return clean(name, address: address)
    }

    /// Normalises a raw `getnameinfo` answer. Returns nil for placeholders.
    public static func clean(_ raw: String?, address: String) -> String? {
        guard var name = raw?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        while name.hasSuffix(".") { name.removeLast() }
        guard !name.isEmpty else { return nil }
        if name == address { return nil }
        let lowered = name.lowercased()
        if lowered == "unknown" || lowered == "local" || lowered == "localhost"
            || lowered == "n/a" || lowered == "-" || lowered == "none" { return nil }
        if lowered.hasPrefix("unknown-") { return nil }
        // Some resolvers hand back a bare address in another notation.
        if isAddressLiteral(name) { return nil }
        return name
    }

    static func isAddressLiteral(_ text: String) -> Bool {
        var v4 = in_addr()
        if text.withCString({ inet_pton(AF_INET, $0, &v4) }) == 1 { return true }
        var v6 = in6_addr()
        return text.withCString({ inet_pton(AF_INET6, $0, &v6) }) == 1
    }

    static func performPTR(address: String, interfaceName: String?) -> String? {
        var storage = sockaddr_storage()
        let length: socklen_t

        let host = address.split(separator: "%", maxSplits: 1, omittingEmptySubsequences: false)
        let literal = String(host[0])
        let zone = host.count > 1 ? String(host[1]) : interfaceName

        if literal.contains(":") {
            var addr = in6_addr()
            guard literal.withCString({ inet_pton(AF_INET6, $0, &addr) }) == 1 else { return nil }
            var sa = sockaddr_in6()
            sa.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
            sa.sin6_family = sa_family_t(AF_INET6)
            sa.sin6_addr = addr
            if let zone, !zone.isEmpty {
                let index = if_nametoindex(zone)
                if index > 0 { sa.sin6_scope_id = index }
            }
            length = socklen_t(MemoryLayout<sockaddr_in6>.size)
            withUnsafeBytes(of: sa) { bytes in
                withUnsafeMutableBytes(of: &storage) { dest in
                    dest.copyBytes(from: bytes)
                }
            }
        } else {
            var sa = sockaddr_in()
            sa.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            sa.sin_family = sa_family_t(AF_INET)
            sa.sin_port = 0
            guard literal.withCString({ inet_pton(AF_INET, $0, &sa.sin_addr) }) == 1 else { return nil }
            length = socklen_t(MemoryLayout<sockaddr_in>.size)
            withUnsafeBytes(of: sa) { bytes in
                withUnsafeMutableBytes(of: &storage) { dest in
                    dest.copyBytes(from: bytes)
                }
            }
        }

        var nameBuffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        let result = withUnsafePointer(to: &storage) { pointer -> Int32 in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                getnameinfo(sockaddrPointer, length,
                            &nameBuffer, socklen_t(nameBuffer.count),
                            nil, 0, NI_NAMEREQD)
            }
        }
        guard result == 0 else { return nil }
        return CInterop.string(nameBuffer)
    }
}
