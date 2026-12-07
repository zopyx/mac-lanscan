import Foundation
#if canImport(SystemConfiguration)
import SystemConfiguration
#endif

// MARK: - C string helpers

enum CInterop {
    /// `String(cString:)` for a CChar buffer, without the deprecated initialiser.
    static func string(_ buffer: [CChar]) -> String {
        let bytes = buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        return String(decoding: bytes, as: UTF8.self)
    }

    static func string(_ pointer: UnsafePointer<CChar>?) -> String? {
        guard let pointer else { return nil }
        let length = strlen(pointer)
        let buffer = UnsafeBufferPointer(start: pointer, count: length)
        return String(decoding: buffer.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}

// MARK: - Result

/// Everything the resolver could learn about one address. Immutable value type so it can be
/// handed between tasks and merged into `NetworkHost` by the caller.
public struct HostResolution: Sendable, Hashable {
    /// The address the caller asked about (IPv4 or IPv6).
    public var address: String
    /// Reverse DNS (PTR), trailing dot stripped.
    public var dnsName: String?
    /// Bonjour host name, e.g. "Apple-TV.local" (trailing dot stripped, ".local" kept).
    public var mdnsName: String?
    /// NetBIOS workstation name.
    public var smbName: String?
    /// NetBIOS group / workgroup.
    public var smbDomain: String?
    /// Brand + model from Bonjour TXT records, e.g. "Apple TV 4K (2nd gen)".
    public var identification: String?
    /// Vendor derived from the model identifier alone, e.g. "Apple".
    public var vendorHint: String?
    /// Discovered Bonjour service types, sorted, de-duplicated, at most 6 entries.
    public var services: [String]

    public init(address: String,
                dnsName: String? = nil,
                mdnsName: String? = nil,
                smbName: String? = nil,
                smbDomain: String? = nil,
                identification: String? = nil,
                vendorHint: String? = nil,
                services: [String] = []) {
        self.address = address
        self.dnsName = dnsName
        self.mdnsName = mdnsName
        self.smbName = smbName
        self.smbDomain = smbDomain
        self.identification = identification
        self.vendorHint = vendorHint
        self.services = services
    }

    /// Copy with the service list normalised the way the UI expects it.
    public var normalised: HostResolution {
        var copy = self
        copy.services = Self.normaliseServices(services)
        return copy
    }

    static func normaliseServices(_ services: [String]) -> [String] {
        var seen = Set<String>()
        var unique: [String] = []
        for service in services {
            let type = ServiceIdentity.normaliseType(service)
            guard !type.isEmpty, !seen.contains(type) else { continue }
            seen.insert(type)
            unique.append(type)
        }
        return Array(unique.sorted().prefix(6))
    }
}

// MARK: - Resolver

/// Resolves names, NetBIOS identities and device models for a set of hosts.
///
/// The actor never blocks: reverse DNS races `getnameinfo` against a 1.2 s timer, Bonjour runs
/// on its own thread with a total deadline, and NetBIOS uses bounded UDP sockets. Cancelling the
/// surrounding task cancels the Bonjour browse immediately and stops starting new lookups.
public actor NameResolver {

    private let bonjourTimeout: TimeInterval
    private let reverseDNSTimeout: TimeInterval
    private let netBIOSTimeout: TimeInterval

    public init(bonjourTimeout: TimeInterval = 2.0) {
        self.bonjourTimeout = max(0.2, bonjourTimeout)
        self.reverseDNSTimeout = 1.2
        self.netBIOSTimeout = 0.7
    }

    // MARK: Public API

    /// Resolves every host in parallel and returns results keyed by the address the caller
    /// passed in (IPv4 when present, otherwise IPv6).
    public func resolve(hosts: [NetworkHost], interfaceName: String?) async -> [String: HostResolution] {
        var seeds: [String: NetworkHost] = [:]
        var order: [String] = []
        for host in hosts {
            guard let address = Self.primaryAddress(of: host) else { continue }
            if seeds[address] == nil { order.append(address) }
            seeds[address] = host
        }
        guard !order.isEmpty else { return [:] }

        var resolutions: [String: HostResolution] = [:]
        for address in order { resolutions[address] = HostResolution(address: address) }

        let needsNetBIOS = order.filter { address in
            guard Self.isIPv4Literal(address) else { return false }
            guard let host = seeds[address] else { return false }
            let ports = host.openPorts
            // Only ask hosts that either speak SMB or whose ports we do not know yet.
            if ports.isEmpty { return true }
            return ports.contains(139) || ports.contains(445)
        }

        async let bonjourTask: [BonjourRecord] = BonjourNDI.browse(interfaceName: interfaceName,
                                                                   timeout: bonjourTimeout)
        // Reverse DNS and NetBIOS run concurrently with each other and with Bonjour.
        async let dnsTask = Self.reverseLookupAll(order, interfaceName: interfaceName,
                                                  timeout: reverseDNSTimeout)
        async let netBIOSTask = Self.netBIOSLookupAll(needsNetBIOS, timeout: netBIOSTimeout)

        for (address, name) in await dnsTask {
            guard var resolution = resolutions[address] else { continue }
            resolution.dnsName = name
            resolutions[address] = resolution
        }
        for (address, names) in await netBIOSTask {
            guard var resolution = resolutions[address] else { continue }
            resolution.smbName = names.workstation
            resolution.smbDomain = names.workgroup
            resolutions[address] = resolution
        }

        let records = await bonjourTask
        resolutions = Self.merge(records: records, into: resolutions)
        return resolutions
    }

    /// Convenience for a single address.
    public func resolveOne(address: String, interfaceName: String?) async -> HostResolution {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return HostResolution(address: address) }
        let isV4 = Self.isIPv4Literal(trimmed)
        let host = NetworkHost(ipv4: isV4 ? trimmed : nil,
                               ipv6Global: isV4 ? nil : trimmed)
        let results = await resolve(hosts: [host], interfaceName: interfaceName)
        return results[trimmed] ?? HostResolution(address: trimmed)
    }

    /// The Mac's own computer name as advertised on the network ("Hugo's MacBook Pro").
    public static func localComputerName() -> String {
        #if canImport(SystemConfiguration)
        if let name = SCDynamicStoreCopyComputerName(nil, nil) as String?, !name.isEmpty {
            return name
        }
        #endif
        var name = ProcessInfo.processInfo.hostName
        if name.hasSuffix(".local") { name.removeLast(6) }
        if name.isEmpty { name = Host.current().localizedName ?? "Mac" }
        return name
    }

    // MARK: Address helpers

    /// IPv4 first, then global IPv6, then link-local IPv6 — mirrors the column order.
    static func primaryAddress(of host: NetworkHost) -> String? {
        for candidate in [host.ipv4, host.ipv6Global, host.ipv6LinkLocal] {
            if let candidate {
                let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
        }
        return nil
    }

    static func isIPv4Literal(_ address: String) -> Bool {
        var value = in_addr()
        return address.withCString { inet_pton(AF_INET, $0, &value) } == 1
    }

    // MARK: Merge

    /// Reverse DNS for every address with at most 16 lookups in flight.
    static func reverseLookupAll(_ addresses: [String], interfaceName: String?,
                                 timeout: TimeInterval) async -> [(String, String)] {
        var results: [(String, String)] = []
        await withTaskGroup(of: (String, String?).self) { group in
            var iterator = addresses.makeIterator()
            let limit = 16
            var running = 0
            while running < limit, let address = iterator.next() {
                group.addTask {
                    if Task.isCancelled { return (address, nil) }
                    return (address, await ReverseDNS.lookup(address: address,
                                                             interfaceName: interfaceName,
                                                             timeout: timeout))
                }
                running += 1
            }
            while let (address, name) = await group.next() {
                if let name { results.append((address, name)) }
                if let next = iterator.next() {
                    group.addTask {
                        if Task.isCancelled { return (next, nil) }
                        return (next, await ReverseDNS.lookup(address: next,
                                                              interfaceName: interfaceName,
                                                              timeout: timeout))
                    }
                }
            }
        }
        return results
    }

    /// NetBIOS node status for every candidate address, at most 8 sockets in flight.
    static func netBIOSLookupAll(_ addresses: [String], timeout: TimeInterval) async -> [(String, NetBIOSNames)] {
        var results: [(String, NetBIOSNames)] = []
        await withTaskGroup(of: (String, NetBIOSNames?).self) { group in
            var iterator = addresses.makeIterator()
            let limit = 8
            var running = 0
            while running < limit, let address = iterator.next() {
                group.addTask {
                    if Task.isCancelled { return (address, nil) }
                    return (address, await NetBIOSNameService.query(address: address, timeout: timeout))
                }
                running += 1
            }
            while let (address, names) = await group.next() {
                if let names { results.append((address, names)) }
                if let next = iterator.next() {
                    group.addTask {
                        if Task.isCancelled { return (next, nil) }
                        return (next, await NetBIOSNameService.query(address: next, timeout: timeout))
                    }
                }
            }
        }
        return results
    }

    /// Groups Bonjour records by address (and by host name, for records whose address lookup
    /// did not answer) and fills the resolutions.
    static func merge(records: [BonjourRecord],
                      into resolutions: [String: HostResolution]) -> [String: HostResolution] {
        guard !records.isEmpty, !resolutions.isEmpty else { return resolutions }

        func canonical(_ hostname: String?) -> String? {
            guard var name = hostname?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
            while name.hasSuffix(".") { name.removeLast() }
            guard !name.isEmpty else { return nil }
            return name.lowercased()
        }

        var recordsByHost: [String: [BonjourRecord]] = [:]
        var hostsByAddress: [String: Set<String>] = [:]
        for record in records {
            if let host = canonical(record.hostname) {
                recordsByHost[host, default: []].append(record)
            }
            for address in record.addresses {
                if let host = canonical(record.hostname) {
                    hostsByAddress[address, default: []].insert(host)
                }
            }
        }

        var result = resolutions
        for (address, seed) in resolutions {
            var candidates = records.filter { $0.addresses.contains(address) }
            var hostNames = hostsByAddress[address] ?? []
            if let dns = canonical(seed.dnsName), recordsByHost[dns] != nil {
                hostNames.insert(dns)
            }
            for host in hostNames {
                for record in recordsByHost[host] ?? [] where !candidates.contains(record) {
                    candidates.append(record)
                }
            }
            guard !candidates.isEmpty else { continue }

            // Highest priority identity wins; ties keep the record order (browse order).
            var best: DeviceIdentity?
            var mdnsName = seed.mdnsName
            var mdnsNamePriority = seed.mdnsName == nil ? -1 : 0
            var services = seed.services

            for record in candidates {
                services.append(record.serviceType)
                let identity = ServiceIdentity.identify(serviceType: record.serviceType,
                                                        txt: record.txt)
                let priority = identity?.priority ?? 0
                if let hostname = record.hostname {
                    var name = hostname.trimmingCharacters(in: .whitespacesAndNewlines)
                    while name.hasSuffix(".") { name.removeLast() }
                    // The host name travels with the most specific service describing the device.
                    if !name.isEmpty, priority > mdnsNamePriority {
                        mdnsName = name
                        mdnsNamePriority = priority
                    }
                }
                guard let identity else { continue }
                if best.map({ priority > $0.priority }) ?? true {
                    best = identity
                }
            }

            var resolution = seed
            resolution.mdnsName = mdnsName
            resolution.services = HostResolution.normaliseServices(services)
            if let best {
                resolution.identification = best.text
                resolution.vendorHint = best.vendor ?? resolution.vendorHint
            }
            result[address] = resolution
        }
        return result
    }
}
