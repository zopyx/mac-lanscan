import Foundation
import dnssd

// MARK: - TXT records

/// Decoder for DNS-SD TXT records (RFC 6763): a sequence of length prefixed "key=value"
/// strings, optionally preceded by the record length byte that DNS-SD hands out.
public enum TXTRecords {

    /// Parses a DNS-SD TXT record buffer (length byte included, as passed to the callback).
    public static func parse(_ record: [UInt8]) -> [String: String] {
        guard !record.isEmpty else { return [:] }
        var bytes = record
        if Int(bytes[0]) == bytes.count - 1 { bytes.removeFirst() }
        var result: [String: String] = [:]
        var index = 0
        while index < bytes.count {
            let length = Int(bytes[index])
            index += 1
            guard length > 0 else { continue }
            guard index + length <= bytes.count else { break }
            let item = Array(bytes[index..<(index + length)])
            index += length
            guard let text = String(bytes: item, encoding: .utf8) else { continue }
            // Reject keys that are not printable ASCII: corrupt records must not leak into the UI.
            guard !text.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F }) else {
                continue
            }
            if let equals = text.firstIndex(of: "=") {
                let key = String(text[text.startIndex..<equals])
                let value = String(text[text.index(after: equals)...])
                if !key.isEmpty { result[key] = value }
            } else if !text.isEmpty {
                result[text] = ""
            }
        }
        return result
    }

    /// Case-insensitive lookup: TXT keys are case-insensitive by specification.
    public static func value(_ txt: [String: String], _ key: String) -> String? {
        if let direct = txt[key] { return direct }
        let lowered = key.lowercased()
        for (candidate, value) in txt where candidate.lowercased() == lowered {
            return value
        }
        return nil
    }
}

// MARK: - Result

/// One resolved Bonjour service instance.
public struct BonjourRecord: Sendable, Hashable {
    /// "_airplay._tcp"
    public var serviceType: String
    /// Service instance name, e.g. "Living Room".
    public var name: String
    /// Host target as announced, e.g. "Living-Room.local." (trailing dot may be present).
    public var hostname: String?
    public var port: UInt16?
    public var txt: [String: String]
    /// Every A/AAAA address the resolver returned for `hostname`.
    public var addresses: [String]
    public var interfaceIndex: UInt32

    public init(serviceType: String, name: String, hostname: String? = nil, port: UInt16? = nil,
                txt: [String: String] = [:], addresses: [String] = [], interfaceIndex: UInt32 = 0) {
        self.serviceType = serviceType
        self.name = name
        self.hostname = hostname
        self.port = port
        self.txt = txt
        self.addresses = addresses
        self.interfaceIndex = interfaceIndex
    }
}

// MARK: - Bonjour browse

/// Async, cancellable Bonjour discovery over the `dns_sd` C API. A single background thread
/// multiplexes every browse / resolve / getaddrinfo socket with `poll()` and is hard bounded
/// by the caller's deadline; nothing touches the main thread.
public enum BonjourNDI {

    public static let serviceTypes: [String] = [
        "_device-info._tcp",
        "_airplay._tcp",
        "_raop._tcp",
        "_googlecast._tcp",
        "_ipp._tcp",
        "_ipps._tcp",
        "_printer._tcp",
        "_hap._tcp",
        "_companion-link._tcp",
        "_smb._tcp",
        "_workstation._tcp",
        "_ssh._tcp",
        "_http._tcp",
        "_nfs._tcp",
        "_afpovertcp._tcp",
    ]

    /// Browses all service types in one round and resolves each instance.
    ///
    /// - Parameters:
    ///   - types: service types, e.g. `_airplay._tcp`.
    ///   - interfaceName: restrict to one interface ("en0"); nil means every interface.
    ///   - timeout: total deadline for browse + resolve + address lookup.
    public static func browse(types: [String] = serviceTypes,
                              interfaceName: String? = nil,
                              timeout: TimeInterval = 2.0) async -> [BonjourRecord] {
        let engine = BonjourEngine(types: types, interfaceName: interfaceName)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<[BonjourRecord], Never>) in
                Thread.detachNewThread {
                    continuation.resume(returning: engine.run(timeout: timeout))
                }
            }
        } onCancel: {
            engine.cancel()
        }
    }
}

// MARK: - Engine

/// Thread confined engine. All mutable state is only touched from the worker thread started
/// by `BonjourNDI.browse`; `cancel()` is the single cross-thread entry point and is guarded.
final class BonjourEngine: @unchecked Sendable {

    final class Op {
        enum Kind { case browse, resolve, address }

        let kind: Kind
        let serviceType: String
        let instanceName: String
        let recordKey: String?
        unowned let engine: BonjourEngine
        var ref: DNSServiceRef?
        var finished = false

        init(kind: Kind, serviceType: String, instanceName: String, recordKey: String?,
             engine: BonjourEngine) {
            self.kind = kind
            self.serviceType = serviceType
            self.instanceName = instanceName
            self.recordKey = recordKey
            self.engine = engine
        }
    }

    private struct Record {
        var serviceType: String
        var name: String
        var hostname: String?
        var port: UInt16?
        var txt: [String: String]
        var addresses: [String]
        var interfaceIndex: UInt32
    }

    private let types: [String]
    private let interfaceIndex: UInt32

    private var records: [String: Record] = [:]
    private var order: [String] = []
    private var refs: [DNSServiceRef] = []
    private var ops: [Op] = []
    private var pending = 0
    private var sawBrowseEvent = false
    private var lastEvent = Date()

    private let cancelLock = NSLock()
    private var cancelled = false

    init(types: [String], interfaceName: String?) {
        self.types = types.isEmpty ? BonjourNDI.serviceTypes : types
        if let interfaceName, !interfaceName.isEmpty {
            self.interfaceIndex = if_nametoindex(interfaceName)
        } else {
            self.interfaceIndex = 0
        }
    }

    func cancel() {
        cancelLock.lock()
        cancelled = true
        cancelLock.unlock()
    }

    private var isCancelled: Bool {
        cancelLock.lock()
        defer { cancelLock.unlock() }
        return cancelled
    }

    // MARK: Run loop

    func run(timeout: TimeInterval) -> [BonjourRecord] {
        startBrowsing()
        let deadline = Date().addingTimeInterval(max(0.2, timeout))

        while !isCancelled {
            let now = Date()
            if now >= deadline { break }
            // Settle early once every resolve/address op is done and the bus has been quiet.
            if pending == 0, sawBrowseEvent, now.timeIntervalSince(lastEvent) >= 0.6 { break }

            var pollDescriptors: [pollfd] = []
            var pollRefs: [DNSServiceRef] = []
            for ref in refs {
                let descriptor = DNSServiceRefSockFD(ref)
                guard descriptor >= 0 else { continue }
                pollDescriptors.append(pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0))
                pollRefs.append(ref)
            }
            guard !pollDescriptors.isEmpty else { break }

            let remaining = deadline.timeIntervalSince(now)
            let slice = Int32(max(20, min(remaining, 0.5) * 1000))
            let ready = poll(&pollDescriptors, UInt32(pollDescriptors.count), slice)
            if ready < 0 {
                if errno == EINTR { continue }
                break
            }
            if ready == 0 { continue }

            for (index, descriptor) in pollDescriptors.enumerated()
            where descriptor.revents & Int16(POLLIN) != 0 {
                guard index < pollRefs.count else { continue }
                DNSServiceProcessResult(pollRefs[index])
            }
        }

        return finish()
    }

    private func startBrowsing() {
        for type in types {
            let op = Op(kind: .browse, serviceType: type, instanceName: "", recordKey: nil,
                        engine: self)
            ops.append(op)
            var ref: DNSServiceRef?
            let error = DNSServiceBrowse(&ref, 0, interfaceIndex, type, "local.",
                                         netscopeBrowseCallback,
                                         Unmanaged.passUnretained(op).toOpaque())
            if error == kDNSServiceErr_NoError, let ref {
                op.ref = ref
                refs.append(ref)
            }
        }
    }

    private func finish() -> [BonjourRecord] {
        for ref in refs { DNSServiceRefDeallocate(ref) }
        refs.removeAll()
        ops.removeAll()
        return order.compactMap { key -> BonjourRecord? in
            guard let record = records[key] else { return nil }
            return BonjourRecord(serviceType: record.serviceType,
                                 name: record.name,
                                 hostname: record.hostname,
                                 port: record.port,
                                 txt: record.txt,
                                 addresses: record.addresses,
                                 interfaceIndex: record.interfaceIndex)
        }
    }

    // MARK: Callbacks (worker thread)

    fileprivate func browseAdded(name: String, serviceType: String, interfaceIndex: UInt32) {
        let key = "\(name)|\(serviceType)|\(interfaceIndex)"
        sawBrowseEvent = true
        lastEvent = Date()
        guard records[key] == nil else { return }
        records[key] = Record(serviceType: serviceType, name: name, hostname: nil, port: nil,
                              txt: [:], addresses: [], interfaceIndex: interfaceIndex)
        order.append(key)
        startResolve(key: key, name: name, serviceType: serviceType, interfaceIndex: interfaceIndex)
    }

    fileprivate func startResolve(key: String, name: String, serviceType: String,
                                  interfaceIndex: UInt32) {
        let op = Op(kind: .resolve, serviceType: serviceType, instanceName: name,
                    recordKey: key, engine: self)
        ops.append(op)
        var ref: DNSServiceRef?
        pending += 1
        let error = name.withCString { serviceName in
            serviceType.withCString { regtype in
                DNSServiceResolve(&ref, 0, interfaceIndex, serviceName, regtype, "local.",
                                  netscopeResolveCallback,
                                  Unmanaged.passUnretained(op).toOpaque())
            }
        }
        if error == kDNSServiceErr_NoError, let ref {
            op.ref = ref
            refs.append(ref)
        } else {
            pending -= 1
        }
    }

    fileprivate func resolved(key: String, hostname: String, port: UInt16,
                              txt: [String: String], interfaceIndex: UInt32) {
        lastEvent = Date()
        guard var record = records[key] else { return }
        record.hostname = hostname
        record.port = port
        record.txt = txt
        records[key] = record
        startAddressLookup(key: key, hostname: hostname, interfaceIndex: interfaceIndex)
    }

    fileprivate func startAddressLookup(key: String, hostname: String, interfaceIndex: UInt32) {
        let op = Op(kind: .address, serviceType: "", instanceName: "",
                    recordKey: key, engine: self)
        ops.append(op)
        var ref: DNSServiceRef?
        pending += 1
        let protocolFlags = DNSServiceProtocol(kDNSServiceProtocol_IPv4 | kDNSServiceProtocol_IPv6)
        let error = hostname.withCString { target in
            DNSServiceGetAddrInfo(&ref, 0, interfaceIndex, protocolFlags, target,
                                  netscopeAddressCallback,
                                  Unmanaged.passUnretained(op).toOpaque())
        }
        if error == kDNSServiceErr_NoError, let ref {
            op.ref = ref
            refs.append(ref)
        } else {
            pending -= 1
        }
    }

    fileprivate func addressResolved(key: String, address: String) {
        lastEvent = Date()
        guard var record = records[key] else { return }
        if !record.addresses.contains(address) { record.addresses.append(address) }
        records[key] = record
    }

    /// Decrements the outstanding-op counter, used for the "settled" early exit.
    fileprivate func operationFinished(_ op: Op) {
        guard !op.finished else { return }
        op.finished = true
        pending = max(0, pending - 1)
        lastEvent = Date()
    }
}

// MARK: - C callbacks

private func op(from context: UnsafeMutableRawPointer?) -> BonjourEngine.Op? {
    guard let context else { return nil }
    return Unmanaged<BonjourEngine.Op>.fromOpaque(context).takeUnretainedValue()
}

private func netscopeBrowseCallback(_ sdRef: DNSServiceRef?,
                                    _ flags: DNSServiceFlags,
                                    _ interfaceIndex: UInt32,
                                    _ errorCode: DNSServiceErrorType,
                                    _ serviceName: UnsafePointer<CChar>?,
                                    _ regtype: UnsafePointer<CChar>?,
                                    _ replyDomain: UnsafePointer<CChar>?,
                                    _ context: UnsafeMutableRawPointer?) {
    guard let op = op(from: context), op.kind == .browse else { return }
    guard errorCode == kDNSServiceErr_NoError else { return }
    guard flags & kDNSServiceFlagsAdd != 0 else { return }
    guard let serviceName, let regtype else { return }
    _ = replyDomain
    let name = String(cString: serviceName)
    let type = String(cString: regtype).trimmingCharacters(in: CharacterSet(charactersIn: "."))
    op.engine.browseAdded(name: name, serviceType: type, interfaceIndex: interfaceIndex)
}

private func netscopeResolveCallback(_ sdRef: DNSServiceRef?,
                                     _ flags: DNSServiceFlags,
                                     _ interfaceIndex: UInt32,
                                     _ errorCode: DNSServiceErrorType,
                                     _ fullname: UnsafePointer<CChar>?,
                                     _ hosttarget: UnsafePointer<CChar>?,
                                     _ port: UInt16,
                                     _ txtLen: UInt16,
                                     _ txtRecord: UnsafePointer<UInt8>?,
                                     _ context: UnsafeMutableRawPointer?) {
    guard let op = op(from: context), op.kind == .resolve else { return }
    defer { op.engine.operationFinished(op) }
    guard errorCode == kDNSServiceErr_NoError else { return }
    guard let key = op.recordKey else { return }
    _ = fullname
    _ = flags

    var txt: [String: String] = [:]
    if let txtRecord, txtLen > 0 {
        let bytes = Array(UnsafeBufferPointer(start: txtRecord, count: Int(txtLen)))
        txt = TXTRecords.parse(bytes)
    }
    let host = hosttarget.map { String(cString: $0) } ?? ""
    op.engine.resolved(key: key, hostname: host,
                       port: UInt16(bigEndian: port), txt: txt,
                       interfaceIndex: interfaceIndex)
}

private func netscopeAddressCallback(_ sdRef: DNSServiceRef?,
                                     _ flags: DNSServiceFlags,
                                     _ interfaceIndex: UInt32,
                                     _ errorCode: DNSServiceErrorType,
                                     _ hostname: UnsafePointer<CChar>?,
                                     _ address: UnsafePointer<sockaddr>?,
                                     _ ttl: UInt32,
                                     _ context: UnsafeMutableRawPointer?) {
    guard let op = op(from: context), op.kind == .address else { return }
    defer {
        if flags & kDNSServiceFlagsMoreComing == 0 { op.engine.operationFinished(op) }
    }
    guard errorCode == kDNSServiceErr_NoError else { return }
    guard let key = op.recordKey, let address else { return }
    _ = hostname
    _ = ttl
    guard let text = numericAddress(address) else { return }
    op.engine.addressResolved(key: key, address: text)
}

private func numericAddress(_ pointer: UnsafePointer<sockaddr>) -> String? {
    var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
    let length = socklen_t(pointer.pointee.sa_len)
    let result = getnameinfo(pointer, length, &host, socklen_t(host.count),
                             nil, 0, NI_NUMERICHOST)
    guard result == 0 else { return nil }
    return CInterop.string(host)
}
