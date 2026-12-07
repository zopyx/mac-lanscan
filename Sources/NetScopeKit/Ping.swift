import Darwin
import Foundation

// MARK: - Public model

public struct PingReply: Sendable, Hashable {
    public let address: String
    public let latencyMS: Double

    public init(address: String, latencyMS: Double) {
        self.address = address
        self.latencyMS = latencyMS
    }
}

/// ICMP echo through the system `/sbin/ping` / `/sbin/ping6` binaries.
///
/// No root and no raw sockets are used: the binaries are launched as child processes, which
/// is the only unprivileged ICMP path on macOS (a `SOCK_DGRAM` ICMP socket is refused for
/// unprivileged users). A maximum number of children runs at the same time; every child is
/// always reaped, and cancellation terminates it.
public actor PingEngine {
    /// Upper bound of concurrently running `ping` processes.
    public nonisolated let maxConcurrent: Int
    /// Path of the IPv4 ping binary. The IPv6 sibling (`ping6`) is derived automatically.
    public nonisolated let path: String

    private var active = 0
    private var waiters: [(id: UInt64, continuation: CheckedContinuation<Bool, Never>)] = []
    private var nextWaiterID: UInt64 = 0

    public init(maxConcurrent: Int = 8, path: String = "/sbin/ping") {
        self.maxConcurrent = max(1, maxConcurrent)
        self.path = path
    }

    /// The ping binaries are installed with the privileges they need; nothing has to be
    /// requested from the user. Kept in the API so the UI can state it in one place.
    public nonisolated static func requiresPrivileges() -> Bool { false }

    /// Sends a single ICMP echo request. Returns `nil` when the host did not answer, when the
    /// address is not a numeric IP address, or when the task was cancelled.
    public func ping(_ address: String, timeoutMilliseconds: Int = 700) async -> PingReply? {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isPingable(trimmed) else { return nil }
        let timeout = max(50, timeoutMilliseconds)

        guard await acquire() else { return nil }
        defer { release() }
        if Task.isCancelled { return nil }

        let executable = Self.executable(for: trimmed, path: path)
        let arguments = Self.arguments(for: trimmed, timeoutMilliseconds: timeout)
        // ping(8)'s own -t accepts whole seconds only, so a dead host would always cost ~1.07 s
        // regardless of the requested timeout. The watchdog therefore enforces the real budget;
        // ping flushes each reply line immediately, so a reply that arrived is never lost.
        let hardTimeout: TimeInterval = Double(timeout) / 1000 + 0.30

        guard let result = await ChildProcess.run(executable, arguments, timeout: hardTimeout) else { return nil }
        if Task.isCancelled { return nil }
        guard let latency = Self.parseLatency(result.output) else { return nil }
        return PingReply(address: trimmed, latencyMS: latency)
    }

    /// Pings all addresses with the engine's concurrency limit. `onReply` is called once per
    /// address — with `nil` when the host stayed silent, so progress counters stay correct.
    public func pingAll(_ addresses: [String],
                        timeoutMilliseconds: Int = 700,
                        onReply: @escaping @Sendable (PingReply?) -> Void) async {
        await withTaskGroup(of: Void.self) { group in
            for address in addresses {
                group.addTask { [weak self] in
                    guard let self else { return }
                    let reply = await self.ping(address, timeoutMilliseconds: timeoutMilliseconds)
                    onReply(reply)
                }
            }
        }
    }

    // MARK: - Command construction (internal, unit tested)

    static func isIPv6(_ address: String) -> Bool {
        let base = address.split(separator: "%", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? address
        return base.contains(":") && AddressRange.isValidIPv6(base)
    }

    static func isPingable(_ address: String) -> Bool {
        guard !address.isEmpty, !address.hasPrefix("-") else { return false }
        if IPv4Address(address) != nil { return true }
        let parts = address.split(separator: "%", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count <= 2, AddressRange.isValidIPv6(String(parts[0])) else { return false }
        if parts.count == 2 {
            let zone = parts[1]
            guard !zone.isEmpty, zone.count <= 32,
                  zone.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" }) else { return false }
        }
        return true
    }

    static func executable(for address: String, path: String) -> String {
        guard isIPv6(address) else { return path }
        if path.hasSuffix("/ping") { return String(path.dropLast(4)) + "ping6" }
        return "/sbin/ping6"
    }

    static func arguments(for address: String, timeoutMilliseconds: Int) -> [String] {
        let timeout = max(50, timeoutMilliseconds)
        if isIPv6(address) {
            // ping6 has no per-packet wait flag (its -W is a node-information query), the
            // caller's watchdog bounds the run.
            return ["-c", "1", "-n", address]
        }
        return ["-c", "1", "-n", "-W", "\(timeout)", "-t", "1", address]
    }

    /// Extracts `time=0.123 ms` (and `time<1 ms`) from ping output. The statistics line
    /// (`round-trip min/avg/max = …`) does not contain `time` and is therefore never matched.
    static func parseLatency(_ output: String) -> Double? {
        for line in output.split(whereSeparator: \.isNewline) {
            guard let range = line.range(of: "time") else { continue }
            var rest = line[range.upperBound...]
            if rest.hasPrefix("=") || rest.hasPrefix("<") {
                rest = rest.dropFirst()
            } else {
                continue
            }
            let number = rest.prefix(while: { $0.isNumber || $0 == "." })
            guard !number.isEmpty, let value = Double(number), value >= 0, value < 600_000 else { continue }
            return value
        }
        return nil
    }

    // MARK: - Concurrency gate

    private func acquire() async -> Bool {
        if Task.isCancelled { return false }
        if active < maxConcurrent {
            active += 1
            return true
        }
        let id = nextWaiterID
        nextWaiterID &+= 1
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                waiters.append((id: id, continuation: continuation))
            }
        } onCancel: {
            Task { await self.cancelWaiter(id) }
        }
    }

    private func cancelWaiter(_ id: UInt64) {
        guard let index = waiters.firstIndex(where: { $0.id == id }) else { return }
        let waiter = waiters.remove(at: index)
        waiter.continuation.resume(returning: false)
    }

    private func release() {
        if waiters.isEmpty {
            active = max(0, active - 1)
        } else {
            // Hand the slot over directly; `active` stays unchanged.
            let waiter = waiters.removeFirst()
            waiter.continuation.resume(returning: true)
        }
    }
}

// MARK: - Child process plumbing (shared with NeighborTable)

/// Runs a short-lived child process, always reaping it, optionally capturing stdout.
/// Cancellation and timeouts terminate the child; no zombie is left behind because
/// `Process` waits for the child on its own monitor thread and we only ever leave the
/// continuation after `terminationHandler` fired.
enum ChildProcess {
    final class Output: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()

        func store(_ value: Data) {
            lock.lock()
            data = value
            lock.unlock()
        }

        var value: Data {
            lock.lock()
            defer { lock.unlock() }
            return data
        }
    }

    /// Async variant. Returns `nil` when the binary is missing or could not be started.
    static func run(_ path: String, _ arguments: [String],
                    timeout: TimeInterval) async -> (status: Int32, output: String)? {
        guard FileManager.default.isExecutableFile(atPath: path) else { return nil }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        let collected = Output()
        let reader = DispatchGroup()
        reader.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            collected.store(data)
            reader.leave()
        }

        let gate = Gate(process: process)
        let result: (Int32, String)? = await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<(Int32, String)?, Never>) in
                process.terminationHandler = { finished in
                    gate.markExited()
                    _ = reader.wait(timeout: .now() + 2)
                    let text = String(decoding: collected.value, as: UTF8.self)
                    gate.resume(continuation, (finished.terminationStatus, text))
                }
                do {
                    try process.run()
                } catch {
                    try? pipe.fileHandleForWriting.close()
                    _ = reader.wait(timeout: .now() + 1)
                    gate.resume(continuation, nil)
                    return
                }
                gate.didLaunch()

                let identifier = process.processIdentifier
                Task.detached(priority: .utility) {
                    let deadline = DispatchTime.now() + max(0.05, timeout)
                    while DispatchTime.now() < deadline {
                        if gate.hasExited { return }
                        try? await Task.sleep(nanoseconds: 20_000_000)
                    }
                    if gate.hasExited { return }
                    gate.terminate()
                    try? await Task.sleep(nanoseconds: 150_000_000)
                    if !gate.hasExited, identifier > 0 {
                        kill(identifier, SIGKILL)
                    }
                }
            }
        } onCancel: {
            gate.terminate()
        }
        return result
    }

    /// Synchronous variant, used by the `arp -an` fallback that is called from a sync API.
    static func runSync(_ path: String, _ arguments: [String],
                        timeout: TimeInterval) -> (status: Int32, output: String)? {
        guard FileManager.default.isExecutableFile(atPath: path) else { return nil }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        let collected = Output()
        let reader = DispatchGroup()
        reader.enter()
        DispatchQueue.global(qos: .utility).async {
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            collected.store(data)
            reader.leave()
        }

        do {
            try process.run()
        } catch {
            try? pipe.fileHandleForWriting.close()
            _ = reader.wait(timeout: .now() + 1)
            return nil
        }

        let deadline = Date().addingTimeInterval(max(0.05, timeout))
        while process.isRunning, Date() < deadline {
            usleep(5_000)
        }
        if process.isRunning {
            process.terminate()
            let grace = Date().addingTimeInterval(0.2)
            while process.isRunning, Date() < grace { usleep(5_000) }
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
        process.waitUntilExit()
        _ = reader.wait(timeout: .now() + 2)
        return (process.terminationStatus, String(decoding: collected.value, as: UTF8.self))
    }

    /// Resume-once guard plus the process handle used by cancellation/timeouts.
    final class Gate: @unchecked Sendable {
        private let lock = NSLock()
        private let process: Process
        private var resumed = false
        private var exited = false
        private var launched = false
        private var cancelRequested = false

        init(process: Process) {
            self.process = process
        }

        func resume(_ continuation: CheckedContinuation<(Int32, String)?, Never>,
                    _ value: (Int32, String)?) {
            lock.lock()
            if resumed {
                lock.unlock()
                return
            }
            resumed = true
            lock.unlock()
            continuation.resume(returning: value)
        }

        func markExited() {
            lock.lock()
            exited = true
            lock.unlock()
        }

        var hasExited: Bool {
            lock.lock()
            defer { lock.unlock() }
            return exited
        }

        func didLaunch() {
            lock.lock()
            launched = true
            let cancelled = cancelRequested
            lock.unlock()
            if cancelled { terminate() }
        }

        func terminate() {
            lock.lock()
            cancelRequested = true
            let shouldSignal = launched && !exited
            let target = process
            lock.unlock()
            if shouldSignal, target.isRunning {
                target.terminate()
            }
        }
    }
}
