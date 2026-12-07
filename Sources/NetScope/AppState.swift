import SwiftUI
import NetScopeKit
import UniformTypeIdentifiers

// MARK: - Sorting / export helpers

struct HostSort: Equatable, Sendable {
    var columnID: String
    var ascending: Bool
}

enum HostExportFormat: String, CaseIterable, Identifiable, Sendable {
    case csv, tsv, psv

    var id: String { rawValue }

    var label: String {
        switch self {
        case .csv: return "CSV"
        case .tsv: return "TSV"
        case .psv: return "PSV"
        }
    }

    var delimiter: String {
        switch self {
        case .csv: return ","
        case .tsv: return "\t"
        case .psv: return "|"
        }
    }

    var fileExtension: String { rawValue }
}

struct HostEditRequest: Identifiable {
    enum Field { case name, comments }
    let id = UUID()
    var hostID: String
    var field: Field
    var initialValue: String
    var hostLabel: String
}

// MARK: - AppState

@MainActor
@Observable
final class AppState {

    // MARK: Service

    let service: any ScanServicing

    // MARK: Model

    var hosts: [NetworkHost] = []
    var selection: Set<NetworkHost.ID> = []
    var configuration = ScanConfiguration(
        interfaceName: nil,
        startAddress: nil,
        endAddress: nil,
        resolvesNames: true,
        identifiesDevices: true,
        portScanEnabled: true,
        portPreset: .common,
        timeoutMilliseconds: 700)
    var isScanning = false
    var progress: Double = 0
    var phase: String = "Ready"
    var searchText: String = ""
    var columns: [ColumnOption] = ColumnOption.defaults
    /// Per-column widths in points, keyed by column id. Persisted with the layout.
    var columnWidths: [String: CGFloat] = [:]
    var inspectorVisible: Bool = true
    var interfaces: [InterfaceInfo] = []
    var publicInfo: PublicNetworkInfo?
    var errorMessage: String?
    var sortOrder: [HostSort] = [HostSort(columnID: "ipv4", ascending: true)]
    var hasScanned = false
    var scanTotal = 0
    var scanCompleted = 0
    var scanStartedAt: Date?
    var scanDuration: TimeInterval = 0
    var isPortScanning = false
    var focusSearchToken = 0
    var pendingEdit: HostEditRequest?
    var configSheetVisible = false
    var helpVisible = false
    var aboutVisible = false
    var columnsSheetVisible = false
    var savedRanges: [SavedRange] = []

    /// Anchor for shift-click range selection.
    var selectionAnchor: NetworkHost.ID?

    // MARK: Init

    init(service: any ScanServicing) {
        self.service = service
        let stored = Self.loadColumns()
        self.columns = stored.columns
        self.columnWidths = stored.widths
        self.inspectorVisible = UserDefaults.standard.object(forKey: Keys.inspector) as? Bool ?? true
    }

    // MARK: Derived state

    var visibleColumns: [ColumnOption] { columns.filter(\.isVisible) }

    var primaryInterface: InterfaceInfo? {
        interfaces.first(where: \.isPrimary) ?? interfaces.first(where: { !$0.isLoopback && $0.ipv4 != nil })
    }

    /// "Wi-Fi · 192.168.0.168/24"
    var interfaceSummary: String {
        guard let iface = primaryInterface, let ip = iface.ipv4 else { return "No active interface" }
        let cidr: String
        // IPv4Address.prefixLength in the shared Address.swift counts leading zeros, which is
        // only correct for /0. Count the network bits here instead.
        if let mask = iface.netmask, let prefix = Self.prefixLength(mask) {
            cidr = "\(ip)/\(prefix)"
        } else {
            cidr = ip
        }
        return "\(iface.displayName) · \(cidr)"
    }

    static func prefixLength(_ mask: String) -> Int? {
        guard let address = IPv4Address(mask) else { return nil }
        let inverted = ~address.raw
        // Reject non-contiguous masks: ~m + 1 must not overlap ~m.
        guard inverted & (inverted &+ 1) == 0 else { return nil }
        return address.raw.nonzeroBitCount
    }

    var scanRangeTitle: String {
        if let start = configuration.startAddress, let end = configuration.endAddress {
            return "Scan from \(start) to \(end)"
        }
        if let iface = primaryInterface,
           let ip = iface.ipv4, let mask = iface.netmask,
           let subnet = IPv4Subnet(address: ip, netmask: mask) {
            let first = IPv4Address.string(from: subnet.network.raw + 1)
            let last = IPv4Address.string(from: subnet.broadcast.raw - 1)
            return "Scan from \(first) to \(last)"
        }
        return "Scan local network"
    }

    var selectedHost: NetworkHost? {
        filteredHosts.first(where: { selection.contains($0.id) })
            ?? hosts.first(where: { selection.contains($0.id) })
    }

    var filteredHosts: [NetworkHost] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let result = query.isEmpty ? hosts : hosts.filter { matches($0, query: query) }
        return sorted(result)
    }

    var resultCountText: String {
        let query = searchText.trimmingCharacters(in: .whitespaces)
        if query.isEmpty {
            return "Showing \(hosts.count) result\(hosts.count == 1 ? "" : "s")"
        }
        return "Showing \(filteredHosts.count) of \(hosts.count)"
    }

    var toolbarStatusText: String {
        if isScanning {
            if scanTotal > 0 {
                return "\(phase) · \(scanCompleted) of \(scanTotal) addresses · \(hosts.count) found"
            }
            return phase
        }
        if hasScanned {
            let seconds = scanDuration > 0 ? String(format: "%.1f s", scanDuration) : "—"
            return "Finished · \(hosts.count) devices · \(seconds)"
        }
        return "Ready · unprivileged ARP + ICMP sweep"
    }

    var onlineCount: Int { hosts.filter { $0.ping == .online }.count }

    /// The reachable public address of this network: IPv4 when available, otherwise the
    /// global IPv6 that actually carries the traffic (IPv6-only uplinks are common).
    var publicAddress: String? {
        if let v4 = publicInfo?.ipv4, !v4.isEmpty { return v4 }
        if let v6 = publicInfo?.ipv6, !v6.isEmpty { return v6 }
        return nil
    }

    var publicAddressLabel: String {
        if publicInfo?.ipv4 != nil { return "Public IP" }
        if publicInfo?.ipv6 != nil { return "Public IPv6" }
        return "Public IP"
    }

    // MARK: Lifecycle

    func bootstrap() async {
        if interfaces.isEmpty {
            interfaces = await service.interfaces()
        }
        if publicInfo == nil {
            publicInfo = await service.publicNetworkInfo()
        }
        let store = HostStore.shared
        savedRanges = await store.savedRanges()
        if let last = await store.lastConfiguration(), last.startAddress != nil {
            configuration.startAddress = last.startAddress
            configuration.endAddress = last.endAddress
            configuration.portPreset = last.portPreset
            configuration.portScanEnabled = last.portScanEnabled
            configuration.resolvesNames = last.resolvesNames
            configuration.identifiesDevices = last.identifiesDevices
        }
    }

    // MARK: Saved ranges

    func reloadSavedRanges() async {
        savedRanges = await HostStore.shared.savedRanges()
    }

    func saveRange(named name: String) {
        let configuration = self.configuration
        Task {
            _ = await HostStore.shared.saveRange(named: name, configuration: configuration)
            await reloadSavedRanges()
        }
    }

    func deleteRange(_ id: UUID) {
        Task {
            await HostStore.shared.deleteRange(id: id)
            await reloadSavedRanges()
        }
    }

    func applyRange(_ range: SavedRange) {
        configuration = range.configuration
    }

    // MARK: Scanning

    func startScan() async {
        guard !isScanning else { return }

        isScanning = true
        errorMessage = nil
        hasScanned = true
        hosts = []
        selection = []
        selectionAnchor = nil
        progress = 0
        scanCompleted = 0
        scanTotal = 0
        phase = "Preparing"
        scanStartedAt = Date()
        scanDuration = 0

        if interfaces.isEmpty { interfaces = await service.interfaces() }
        if configuration.startAddress == nil, let iface = primaryInterface,
           let ip = iface.ipv4, let mask = iface.netmask,
           let subnet = IPv4Subnet(address: ip, netmask: mask) {
            configuration.startAddress = IPv4Address.string(from: subnet.network.raw + 1)
            configuration.endAddress = IPv4Address.string(from: subnet.broadcast.raw - 1)
        }
        configuration.interfaceName = configuration.interfaceName ?? primaryInterface?.name

        let configuration = self.configuration
        let (stream, continuation) = AsyncStream<ScanEvent>.makeStream()

        let worker = Task<Void, Error> {
            defer { continuation.finish() }
            try await service.scan(configuration: configuration) { event in
                continuation.yield(event)
            }
        }

        var failure: Error?
        for await event in stream {
            apply(event)
        }
        do {
            try await worker.value
        } catch {
            failure = error
        }

        if let failure, !(failure is CancellationError), phase != "Stopped" {
            isScanning = false
            phase = "Failed"
            errorMessage = failure.localizedDescription
        } else if isScanning {
            isScanning = false
            phase = "Finished"
            progress = 1
        }
        scanDuration = scanStartedAt.map { Date().timeIntervalSince($0) } ?? 0
    }

    func stopScan() async {
        guard isScanning else { return }
        isScanning = false
        phase = "Stopped"
        await service.cancelScan()
    }

    func toggleScan() {
        if isScanning {
            Task { await stopScan() }
        } else {
            Task { await startScan() }
        }
    }

    func restartScan() {
        Task {
            if isScanning { await stopScan() }
            await startScan()
        }
    }

    func clearResults() {
        guard !isScanning else { return }
        hosts = []
        selection = []
        selectionAnchor = nil
        hasScanned = false
        progress = 0
        scanCompleted = 0
        scanTotal = 0
        scanDuration = 0
        phase = "Ready"
    }

    private func apply(_ event: ScanEvent) {
        switch event {
        case .started(let total, _):
            scanTotal = total
            scanCompleted = 0
            phase = "Scanning"
        case .phase(let text):
            phase = text
        case .progress(let completed, let total):
            scanCompleted = completed
            scanTotal = total
            if total > 0 { progress = min(1, Double(completed) / Double(total)) }
        case .host(let host):
            guard isScanning else { return }
            withAnimation(.easeOut(duration: 0.20)) {
                if let index = hosts.firstIndex(where: { $0.id == host.id }) {
                    hosts[index] = host
                } else {
                    hosts.append(host)
                }
            }
        case .replace(let list):
            let selected = selection
            hosts = list.sorted { Self.ipv4Value($0) < Self.ipv4Value($1) }
            selection = selected.intersection(Set(hosts.map(\.id)))
        case .finished:
            isScanning = false
            progress = 1
            phase = "Finished"
        }
    }

    // MARK: Search

    /// Git-style query grammar from NetScopeKit: bare terms must all match, `-term`
    /// excludes, "quoted phrase" stays together, case and diacritics are folded.
    func matches(_ host: NetworkHost, query: String) -> Bool {
        SearchQuery(query).matches(host)
    }

    // MARK: Sorting

    func sort(by columnID: String) {
        if let existing = sortOrder.first(where: { $0.columnID == columnID }) {
            sortOrder = [HostSort(columnID: columnID, ascending: !existing.ascending)]
        } else {
            sortOrder = [HostSort(columnID: columnID, ascending: true)]
        }
    }

    func isSorted(by columnID: String) -> Bool {
        sortOrder.first?.columnID == columnID
    }

    func sortIsAscending(_ columnID: String) -> Bool {
        sortOrder.first(where: { $0.columnID == columnID })?.ascending ?? true
    }

    private func sorted(_ input: [NetworkHost]) -> [NetworkHost] {
        guard let sort = sortOrder.first else { return input }
        let ascending = sort.ascending
        let column = sort.columnID

        func compare(_ a: NetworkHost, _ b: NetworkHost) -> Bool {
            let result: Bool
            switch column {
            case "ipv4":
                result = Self.ipv4Value(a) < Self.ipv4Value(b)
            case "ping":
                result = Self.pingRank(a.ping) < Self.pingRank(b.ping)
            case "latency":
                result = (a.latencyMS ?? .greatestFiniteMagnitude) < (b.latencyMS ?? .greatestFiniteMagnitude)
            case "ports":
                if a.openPorts.count != b.openPorts.count { result = a.openPorts.count < b.openPorts.count }
                else { result = a.text(forColumn: "ports") < b.text(forColumn: "ports") }
            case "lastSeen":
                result = (a.lastSeen ?? .distantPast) < (b.lastSeen ?? .distantPast)
            case "mac":
                result = (a.mac ?? "") < (b.mac ?? "")
            case "hostname":
                result = a.displayName.localizedStandardCompare(b.displayName) == .orderedAscending
            default:
                let left = a.text(forColumn: column)
                let right = b.text(forColumn: column)
                result = left.localizedStandardCompare(right) == .orderedAscending
            }
            return ascending ? result : !result
        }

        return input.sorted(by: compare)
    }

    private static func ipv4Value(_ host: NetworkHost) -> UInt32 {
        guard let ipv4 = host.ipv4, let address = IPv4Address(ipv4) else { return .max }
        return address.raw
    }

    private static func pingRank(_ ping: PingState) -> Int {
        switch ping {
        case .online: return 0
        case .noPing: return 1
        case .offline: return 2
        case .unknown: return 3
        }
    }

    // MARK: Selection

    func select(_ host: NetworkHost, extending: Bool, toggling: Bool) {
        if toggling {
            if selection.contains(host.id) { selection.remove(host.id) } else { selection.insert(host.id) }
            selectionAnchor = host.id
            return
        }
        if extending, let anchorID = selectionAnchor,
           let anchorIndex = filteredHosts.firstIndex(where: { $0.id == anchorID }),
           let index = filteredHosts.firstIndex(where: { $0.id == host.id }) {
            let range = anchorIndex <= index ? anchorIndex...index : index...anchorIndex
            selection = Set(filteredHosts[range].map(\.id))
            return
        }
        selection = [host.id]
        selectionAnchor = host.id
    }

    func selectAll() {
        selection = Set(filteredHosts.map(\.id))
    }

    func openDetails(for host: NetworkHost) {
        selection = [host.id]
        selectionAnchor = host.id
        if !inspectorVisible {
            withAnimation(.easeInOut(duration: 0.18)) { inspectorVisible = true }
        }
    }

    // MARK: Editing

    func beginEdit(_ field: HostEditRequest.Field, for host: NetworkHost) {
        let initial = field == .name ? (host.name ?? "") : (host.comments ?? "")
        pendingEdit = HostEditRequest(hostID: host.id, field: field, initialValue: initial,
                                      hostLabel: host.ipv4 ?? host.displayName)
    }

    func beginEditSelection(_ field: HostEditRequest.Field) {
        guard let host = selectedHost else { return }
        beginEdit(field, for: host)
    }

    func commit(_ edit: HostEditRequest, value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        switch edit.field {
        case .name:
            updateName(trimmed.isEmpty ? nil : trimmed, for: edit.hostID)
        case .comments:
            updateComments(trimmed.isEmpty ? nil : trimmed, for: edit.hostID)
        }
        pendingEdit = nil
    }

    func updateName(_ name: String?, for hostID: NetworkHost.ID) {
        guard let index = hosts.firstIndex(where: { $0.id == hostID }) else { return }
        hosts[index].name = name
        let host = hosts[index]
        Task { await HostStore.shared.setName(name, for: host) }
    }

    func updateComments(_ comments: String?, for hostID: NetworkHost.ID) {
        guard let index = hosts.firstIndex(where: { $0.id == hostID }) else { return }
        hosts[index].comments = comments
        let host = hosts[index]
        Task { await HostStore.shared.setComments(comments, for: host) }
    }

    func scanPorts(for host: NetworkHost, preset: PortPreset) async {
        guard !isPortScanning, let address = host.ipv4 else { return }
        isPortScanning = true
        let ports = PortCatalog.ports(for: preset)
        let found = await service.scanPorts(hostAddress: address, ports: ports)
        if let index = hosts.firstIndex(where: { $0.id == host.id }) {
            hosts[index].openPorts = found.sorted()
        }
        isPortScanning = false
    }

    func scanPortsForSelection(_ preset: PortPreset) {
        guard let host = selectedHost else { return }
        Task { await scanPorts(for: host, preset: preset) }
    }

    // MARK: Columns

    func setColumnVisible(_ id: String, _ visible: Bool) {
        guard let index = columns.firstIndex(where: { $0.id == id }) else { return }
        columns[index].isVisible = visible
        persistColumns()
    }

    func toggleColumn(_ id: String) {
        guard let index = columns.firstIndex(where: { $0.id == id }) else { return }
        columns[index].isVisible.toggle()
        persistColumns()
    }

    func resetColumns() {
        columns = ColumnOption.defaults
        columnWidths = [:]
        persistColumns()
    }

    // MARK: Column geometry

    func width(for columnID: String) -> CGFloat {
        columnWidths[columnID] ?? HostTableLayout.defaultWidth(for: columnID)
    }

    func setColumnWidth(_ columnID: String, _ width: CGFloat) {
        let clamped = min(720, max(HostTableLayout.minimumWidth(for: columnID), width.rounded()))
        guard columnWidths[columnID] != clamped else { return }
        columnWidths[columnID] = clamped
        persistColumns()
    }

    func resetColumnWidth(_ columnID: String) {
        columnWidths.removeValue(forKey: columnID)
        persistColumns()
    }

    /// Moves a column in the visible order. Indices are in terms of the current array.
    func moveColumn(_ columnID: String, toIndex index: Int) {
        guard let from = columns.firstIndex(where: { $0.id == columnID }) else { return }
        var target = min(max(0, index), columns.count - 1)
        guard from != target else { return }
        let item = columns.remove(at: from)
        if from < target { target -= 1 }
        columns.insert(item, at: min(max(0, target), columns.count))
        persistColumns()
    }

    func toggleInspector() {
        withAnimation(.easeInOut(duration: 0.18)) { inspectorVisible.toggle() }
        UserDefaults.standard.set(inspectorVisible, forKey: Keys.inspector)
    }

    /// Writes the current column order, visibility and widths. Used by the self-test
    /// after it restores the layout it borrowed.
    func persistLayout() { persistColumns() }

    private func persistColumns() {
        let prefs = columns.map {
            ColumnPreference(id: $0.id, visible: $0.isVisible, width: columnWidths[$0.id])
        }
        if let data = try? JSONEncoder().encode(prefs) {
            UserDefaults.standard.set(data, forKey: Keys.columns)
        }
    }

    private static func loadColumns() -> (columns: [ColumnOption], widths: [String: CGFloat]) {
        guard let data = UserDefaults.standard.data(forKey: Keys.columns),
              let prefs = try? JSONDecoder().decode([ColumnPreference].self, from: data) else {
            return (ColumnOption.defaults, [:])
        }
        var byID = Dictionary(uniqueKeysWithValues: ColumnOption.defaults.map { ($0.id, $0) })
        var result: [ColumnOption] = []
        for pref in prefs {
            guard var option = byID.removeValue(forKey: pref.id) else { continue }
            option.isVisible = pref.visible
            result.append(option)
        }
        // Append any column type this build knows about but the stored prefs did not.
        for option in ColumnOption.defaults where byID[option.id] != nil {
            result.append(option)
        }
        var widths: [String: CGFloat] = [:]
        for pref in prefs where pref.width != nil { widths[pref.id] = pref.width }
        return result.isEmpty ? (ColumnOption.defaults, widths) : (result, widths)
    }

    private struct ColumnPreference: Codable {
        var id: String
        var visible: Bool
        var width: CGFloat?
    }

    private enum Keys {
        static let columns = "netscope.columns.v1"
        static let inspector = "netscope.inspectorVisible"
    }

    // MARK: Search focus

    func focusSearch() {
        focusSearchToken &+= 1
    }

    // MARK: Clipboard

    func copyToPasteboard(_ value: String) {
        guard !value.isEmpty else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(value, forType: .string)
    }

    func copyIP(of host: NetworkHost) {
        copyToPasteboard(host.ipv4 ?? host.ipv6Global ?? host.ipv6LinkLocal ?? "")
    }

    func copySelectedIP() {
        guard let host = selectedHost else { return }
        copyIP(of: host)
    }

    // MARK: Export

    /// Serialised table of the currently visible columns and filtered rows.
    func delimitedData(_ format: HostExportFormat) -> String {
        let exportFormat: ExportFormat
        switch format {
        case .csv: exportFormat = .csv
        case .tsv: exportFormat = .tsv
        case .psv: exportFormat = .psv
        }
        let columns = visibleColumns.map { ExportColumn(id: $0.id, title: $0.title) }
        return ExportWriter.write(hosts: filteredHosts, columns: columns, format: exportFormat)
    }

    func export(format: HostExportFormat) {
        let panel = NSSavePanel()
        panel.title = "Export Hosts"
        panel.nameFieldStringValue = "NetScope.\(format.fileExtension)"
        panel.allowedContentTypes = [format == .csv ? .commaSeparatedText : .tabSeparatedText]
        panel.canCreateDirectories = true

        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try delimitedData(format).write(to: url, atomically: true, encoding: .utf8)
        } catch {
            errorMessage = "Could not write \(url.lastPathComponent): \(error.localizedDescription)"
        }
    }

    // MARK: Snapshot / self-test support

    func loadDemoData(hostCount: Int? = nil, scanning: Bool = false) {
        let sample = DemoService.sampleHosts
        let limit = min(hostCount ?? sample.count, sample.count)
        hosts = Array(sample.prefix(limit)).sorted {
            Self.ipv4Value($0) < Self.ipv4Value($1)
        }
        interfaces = DemoService.sampleInterfaces
        publicInfo = DemoService.samplePublicInfo
        hasScanned = true
        isScanning = scanning
        if scanning {
            phase = "Resolving names"
            scanTotal = 254
            scanCompleted = 84
            progress = 84.0 / 254.0
            scanStartedAt = Date().addingTimeInterval(-1.4)
        } else {
            phase = "Finished"
            progress = 1
            scanTotal = 254
            scanCompleted = 254
            scanDuration = 1.9
        }
        configuration.startAddress = "192.168.0.1"
        configuration.endAddress = "192.168.0.254"
        configuration.interfaceName = "en0"
        selection = hosts.first(where: { $0.ipv4 == "192.168.0.1" }).map { [$0.id] } ?? []
    }
}
