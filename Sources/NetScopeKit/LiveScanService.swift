import Foundation

/// The real scan pipeline: interface → range → neighbour cache + TCP sweep → ICMP verify →
/// names / NDI → vendors → annotated merge → optional port scan.
///
/// Everything here is unprivileged: ARP/NDP caches are read, never injected; ICMP goes
/// through the setuid `/sbin/ping`; ports are probed with plain TCP connects.
public actor LiveScanService: ScanServicing {

    private let pinger: PingEngine
    private let sweeper: TCPSweeper
    private let resolver: NameResolver
    private let ports: PortScanner
    private let store: HostStore
    private let publicInfo: PublicInfoClient

    private var cancelled = false
    private var activePortScans = 0

    /// Ports used purely to provoke an ARP/NDP resolution and prove a device exists.
    private static let discoveryPorts = [80, 443, 445, 22, 62078, 5000, 7000, 548, 9100, 631]

    public init(pingConcurrency: Int = 12, sweepConcurrency: Int = 192) {
        self.pinger = PingEngine(maxConcurrent: pingConcurrency)
        self.sweeper = TCPSweeper(concurrency: sweepConcurrency)
        self.resolver = NameResolver(bonjourTimeout: 2.0)
        self.ports = PortScanner(concurrency: 256)
        self.store = HostStore.shared
        self.publicInfo = PublicInfoClient()
    }

    // MARK: - Interfaces

    public func interfaces() async -> [InterfaceInfo] {
        Interfaces.all()
    }

    // MARK: - Scan

    public func scan(configuration: ScanConfiguration,
                     onEvent: @escaping @Sendable (ScanEvent) -> Void) async throws {
        cancelled = false
        let started = Date()

        let allInterfaces = Interfaces.all()
        let iface = allInterfaces.first { $0.name == configuration.interfaceName }
            ?? allInterfaces.first { $0.isPrimary }
            ?? allInterfaces.first { $0.ipv4 != nil && !$0.isLoopback }

        guard let iface else { throw ScanError.noInterfaceAvailable }

        let addresses = try resolveAddresses(configuration: configuration, interface: iface)
        guard !addresses.isEmpty else {
            throw ScanError.invalidRange("That range contains no addresses.")
        }

        let from = addresses.first ?? ""
        let to = addresses.last ?? ""
        onEvent(.started(total: addresses.count, range: "Scan from \(from) to \(to)"))
        onEvent(.phase("Probing \(addresses.count) addresses on \(iface.displayName)"))

        // 1. Neighbour caches first: they are free and identify devices that ignore TCP.
        var arpByAddress: [String: String] = [:]
        for entry in ARPTable.entries() where entry.interface == iface.name || entry.interface.isEmpty {
            if let mac = entry.mac, !mac.isEmpty { arpByAddress[entry.ip] = mac }
        }

        let ndpBefore = NeighborTable.entries()
        var ipv6ByMAC: [String: (linkLocal: String?, global: String?)] = [:]
        var ipv6Only: [NDPEntry] = []
        for entry in ndpBefore where entry.interface == iface.name {
            guard let mac = entry.mac, !mac.isEmpty else { continue }
            let isLinkLocal = entry.address.hasPrefix("fe80:")
            var slot = ipv6ByMAC[mac] ?? (nil, nil)
            if isLinkLocal { if slot.linkLocal == nil { slot.linkLocal = entry.address } }
            else if slot.global == nil { slot.global = entry.address }
            ipv6ByMAC[mac] = slot
            if !isLinkLocal { ipv6Only.append(entry) }
        }

        // 2. Sweep the range. Chunks keep progress honest without a progress API in the sweeper.
        var responders: [String: Int] = [:]
        var completed = 0
        let chunkSize = 64
        var index = 0
        while index < addresses.count {
            if cancelled { throw ScanError.cancelled }
            let chunk = Array(addresses[index ..< min(index + chunkSize, addresses.count)])
            let hits = await sweeper.sweep(addresses: chunk,
                                           ports: Self.discoveryPorts,
                                           timeout: 0.55) { _, _, _ in }
            for (address, portList) in hits where responders[address] == nil {
                if let first = portList.first { responders[address] = first }
            }
            completed += chunk.count
            onEvent(.progress(completed: completed, total: addresses.count))
            index += chunkSize
        }

        if cancelled { throw ScanError.cancelled }

        // 3. Build the candidate set: sweep hits + ARP entries inside the scanned range.
        let scanned = Set(addresses)
        var candidateIPs = Set(responders.keys)
        candidateIPs.formUnion(arpByAddress.keys.filter { scanned.contains($0) })
        if let selfIP = iface.ipv4 { candidateIPs.insert(selfIP) }

        let candidates = candidateIPs.sorted { lhs, rhs in
            (IPv4Address(lhs)?.raw ?? 0) < (IPv4Address(rhs)?.raw ?? 0)
        }

        onEvent(.phase("Verifying \(candidates.count) devices"))
        onEvent(.progress(completed: addresses.count, total: addresses.count))

        // 4. ICMP verify + first rows out.
        var hosts: [NetworkHost] = []
        var pingResults: [String: Double] = [:]
        await withTaskGroup(of: PingReply?.self) { group in
            for address in candidates {
                group.addTask { [pinger] in
                    await pinger.ping(address, timeoutMilliseconds: configuration.timeoutMilliseconds)
                }
            }
            for await reply in group {
                if let reply { pingResults[reply.address] = reply.latencyMS }
            }
        }

        for ip in candidates {
            let mac = arpByAddress[ip]
            let latency = pingResults[ip]
            let hit = responders[ip]
            var state: PingState = .offline
            var heard: LastHeardVia = .none
            if latency != nil { state = .online; heard = .ping }
            else if hit != nil {
                state = .noPing
                heard = .port
            } else if mac != nil {
                state = .noPing
                heard = .arp
            }

            var host = NetworkHost(ipv4: ip,
                                   mac: mac,
                                   ping: state,
                                   latencyMS: latency,
                                   openPorts: hit.map { [$0] } ?? [],
                                   lastSeen: state == .offline ? nil : Date(),
                                   lastHeardVia: heard,
                                   isSelf: ip == iface.ipv4,
                                   interfaceName: iface.name)

            if let mac, let v6 = ipv6ByMAC[mac] {
                host.ipv6LinkLocal = v6.linkLocal
                host.ipv6Global = v6.global
            }
            if host.isSelf {
                host.ping = .online
                host.mac = iface.mac
                host.ipv6LinkLocal = iface.ipv6LinkLocal
                host.ipv6Global = iface.ipv6Global.first
                host.name = NameResolver.localComputerName()
                host.identification = "This Mac"
            }
            hosts.append(host)
        }

        // IPv6-only neighbours inside the subnet: show them too.
        let knownIPv6 = Set(hosts.compactMap(\.ipv6Global)).union(hosts.compactMap(\.ipv6LinkLocal))
        for entry in ipv6Only where !knownIPv6.contains(entry.address) {
            hosts.append(NetworkHost(ipv6Global: entry.address,
                                     mac: entry.mac,
                                     ping: .noPing,
                                     lastSeen: Date(),
                                     lastHeardVia: .ndp,
                                     interfaceName: iface.name))
        }

        // 5. Vendor lookup from the OUI table.
        for i in hosts.indices {
            if let vendor = await Vendors.shared.vendor(forMAC: hosts[i].mac) {
                hosts[i].vendor = vendor
            }
        }

        // Emit what we have so the table fills while names resolve.
        for host in hosts { onEvent(.host(host)) }

        // 6. Names, Bonjour, NDI, NetBIOS.
        if configuration.resolvesNames && !hosts.isEmpty {
            onEvent(.phase("Resolving names and device models"))
            let resolutions = await resolver.resolve(hosts: hosts, interfaceName: iface.name)
            for i in hosts.indices {
                let keys = [hosts[i].ipv4, hosts[i].ipv6Global, hosts[i].ipv6LinkLocal].compactMap { $0 }
                guard let resolution = keys.compactMap({ resolutions[$0] }).first else { continue }
                hosts[i].dnsName = resolution.dnsName ?? hosts[i].dnsName
                hosts[i].mdnsName = resolution.mdnsName ?? hosts[i].mdnsName
                hosts[i].smbName = resolution.smbName ?? hosts[i].smbName
                hosts[i].smbDomain = resolution.smbDomain ?? hosts[i].smbDomain
                hosts[i].identification = resolution.identification ?? hosts[i].identification
                hosts[i].vendor = hosts[i].vendor ?? resolution.vendorHint
                if !resolution.services.isEmpty {
                    hosts[i].services = Array(Set(hosts[i].services + resolution.services)).sorted().prefix(6).map { $0 }
                }
            }
        }

        // 7. Port scan (bounded, so a /24 does not open 254 scanners at once).
        if configuration.portScanEnabled {
            let portList = PortCatalog.ports(for: configuration.portPreset)
            onEvent(.phase("Scanning ports on \(hosts.count) devices"))
            let scanAddresses: [String] = hosts.map {
                $0.ipv4 ?? $0.ipv6Global ?? $0.ipv6LinkLocal ?? ""
            }
            await withTaskGroup(of: (Int, [Int]).self) { group in
                var next = 0
                let limit = 8
                func addTask(_ idx: Int) {
                    let address = scanAddresses[idx]
                    guard !address.isEmpty else { return }
                    group.addTask {
                        let found = await self.ports.scan(address: address, ports: portList) { _ in }
                        return (idx, found)
                    }
                }
                while next < hosts.count && next < limit {
                    addTask(next); next += 1
                }
                for await (idx, found) in group {
                    hosts[idx].openPorts = Array(Set(hosts[idx].openPorts + found)).sorted()
                    onEvent(.host(hosts[idx]))
                    if next < hosts.count { addTask(next); next += 1 }
                }
            }
        }

        // 8. Annotations: custom names, comments, first/last seen.
        var annotated: [NetworkHost] = []
        for host in hosts {
            var merged = await store.apply(to: host)
            await store.touch(merged)
            merged = await store.apply(to: merged)
            annotated.append(merged)
        }

        if cancelled { throw ScanError.cancelled }

        for host in annotated { onEvent(.host(host)) }
        let elapsed = Date().timeIntervalSince(started)
        onEvent(.phase(String(format: "Scan finished in %.1f s", elapsed)))
        onEvent(.finished(count: annotated.count))
    }

    // MARK: - Single-device port scan

    public func scanPorts(hostAddress: String, ports portList: [Int]) async -> [Int] {
        await ports.scan(address: hostAddress, ports: portList) { _ in }
    }

    public func publicNetworkInfo() async -> PublicNetworkInfo? {
        await publicInfo.fetch()
    }

    public func cancelScan() async {
        cancelled = true
        await sweeper.cancel()
        await ports.cancel()
    }

    // MARK: - Range resolution

    private func resolveAddresses(configuration: ScanConfiguration,
                                  interface iface: InterfaceInfo) throws -> [String] {
        if let start = configuration.startAddress?.trimmingCharacters(in: .whitespaces),
           let end = configuration.endAddress?.trimmingCharacters(in: .whitespaces),
           !start.isEmpty, !end.isEmpty {
            if start == end {
                guard AddressRange.isValidIPv4(start) else {
                    throw ScanError.invalidRange("\"\(start)\" is not a valid IPv4 address.")
                }
                return [start]
            }
            guard let list = AddressRange.addresses(from: start, to: end) else {
                throw ScanError.invalidRange("The range \(start) – \(end) is invalid, reversed, or larger than 65536 addresses.")
            }
            return list
        }
        guard let (start, end) = SubnetMath.range(for: iface),
              let list = AddressRange.addresses(from: start, to: end) else {
            throw ScanError.invalidRange("The subnet of \(iface.name) could not be determined.")
        }
        return list
    }
}
