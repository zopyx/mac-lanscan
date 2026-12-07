import Foundation

/// Persistent per-host annotations, saved ranges and the last scan
/// configuration.
///
/// State lives in `~/Library/Application Support/NetScope/state.json` (the
/// directory is injectable for tests) and is written atomically: a temporary
/// file plus `replaceItemAt`. Decoding is deliberately tolerant — every field
/// is optional-with-default, unknown keys are ignored and a corrupt file is
/// backed up instead of crashing the app.
///
/// Annotations are keyed by `NetworkHost.id` (`"mac:…"` or `"ipv4:…"`). When a
/// MAC is learned later than the first sighting, the annotation written under
/// the IPv4 key is still found: lookups try the MAC key first, then the IPv4
/// and IPv6 keys, and the next write migrates the entry to the MAC key.
public actor HostStore {

    public static let shared = HostStore()

    private let directory: URL
    private let fileURL: URL
    private var state: PersistedState?
    /// Last write/decode failure, for diagnostics.
    private(set) var lastError: String?

    public init(directory: URL? = nil) {
        let base = directory ?? HostStore.defaultDirectory()
        self.directory = base
        self.fileURL = base.appendingPathComponent("state.json", isDirectory: false)
    }

    public nonisolated static func defaultDirectory() -> URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return support.appendingPathComponent("NetScope", isDirectory: true)
    }

    // MARK: - Reads

    public func annotation(for hostID: String) -> HostAnnotation? {
        currentState().annotations[hostID]?.annotation()
    }

    /// Overlays stored user edits onto a freshly discovered host.
    public func apply(to host: NetworkHost) -> NetworkHost {
        guard let annotation = lookup(for: host) else { return host }
        var result = host

        if let name = annotation.name, !name.isEmpty { result.name = name }
        if let comments = annotation.comments { result.comments = comments }
        if let stored = annotation.lastSeen {
            if let seen = result.lastSeen {
                result.lastSeen = max(seen, stored)
            } else {
                result.lastSeen = stored
            }
        }
        if annotation.lastHeardVia != .none { result.lastHeardVia = annotation.lastHeardVia }
        if result.vendor == nil, let vendor = annotation.vendorCache, !vendor.isEmpty {
            result.vendor = vendor
        }
        if result.identification == nil,
           let identification = annotation.identificationCache, !identification.isEmpty {
            result.identification = identification
        }
        return result
    }

    public func allAnnotations() -> [String: HostAnnotation] {
        currentState().annotations.mapValues { $0.annotation() }
    }

    public func savedRanges() -> [SavedRange] {
        currentState().ranges
    }

    public func lastConfiguration() -> ScanConfiguration? {
        currentState().lastConfiguration
    }

    // MARK: - Writes

    public func setName(_ name: String?, for host: NetworkHost) {
        let cleaned = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        upsert(host) { annotation in
            annotation.name = (cleaned?.isEmpty ?? true) ? nil : cleaned
        }
    }

    public func setComments(_ comments: String?, for host: NetworkHost) {
        let cleaned = comments?.trimmingCharacters(in: .whitespacesAndNewlines)
        upsert(host) { annotation in
            annotation.comments = (cleaned?.isEmpty ?? true) ? nil : comments
        }
    }

    /// Records that the host was seen now.
    public func touch(_ host: NetworkHost) {
        let now = Date()
        upsert(host) { annotation in
            if annotation.firstSeen == nil { annotation.firstSeen = now }
            annotation.lastSeen = now
            if host.lastHeardVia != .none { annotation.lastHeardVia = host.lastHeardVia }
        }
    }

    @discardableResult
    public func saveRange(named name: String, configuration: ScanConfiguration) -> SavedRange {
        var store = currentState()
        let range = SavedRange(name: name, configuration: configuration)
        store.ranges.append(range)
        state = store
        persist()
        return range
    }

    public func deleteRange(id: UUID) {
        var store = currentState()
        store.ranges.removeAll { $0.id == id }
        state = store
        persist()
    }

    public func saveConfiguration(_ config: ScanConfiguration) {
        var store = currentState()
        store.lastConfiguration = config
        state = store
        persist()
    }

    public func clearAll() {
        state = PersistedState()
        persist()
    }

    // MARK: - Annotation plumbing

    /// The stored annotation for a host, preferring the MAC key.
    private func lookup(for host: NetworkHost) -> HostAnnotation? {
        let store = currentState()
        for key in keyCandidates(for: host) {
            if let stored = store.annotations[key] { return stored.annotation() }
        }
        return nil
    }

    /// `host.id` first (MAC when known), then normalized-MAC, IPv4 and IPv6
    /// variants so a MAC learned after the first sighting still finds the
    /// annotation written under the old IPv4 key.
    private func keyCandidates(for host: NetworkHost) -> [String] {
        var keys: [String] = [host.id]
        if let mac = host.mac, !mac.isEmpty {
            let normalized = MACAddress.normalized(mac)
            for candidate in ["mac:" + mac, normalized.map { "mac:" + $0 } ?? ""]
            where !candidate.isEmpty && candidate != "mac:" {
                if !keys.contains(candidate) { keys.append(candidate) }
            }
        }
        if let ipv4 = host.ipv4, !ipv4.isEmpty {
            let key = "ipv4:" + ipv4
            if !keys.contains(key) { keys.append(key) }
        }
        if let linkLocal = host.ipv6LinkLocal, !linkLocal.isEmpty {
            let key = "ll:" + linkLocal
            if !keys.contains(key) { keys.append(key) }
        }
        if let global = host.ipv6Global, !global.isEmpty {
            let key = "ipv6:" + global
            if !keys.contains(key) { keys.append(key) }
        }
        return keys
    }

    private func upsert(_ host: NetworkHost, _ mutate: (inout HostAnnotation) -> Void) {
        var store = currentState()
        let primary = host.id
        var merged = store.annotations[primary]?.annotation() ?? HostAnnotation()

        // Fold any legacy IP-keyed entry into the MAC-keyed one.
        for key in keyCandidates(for: host) where key != primary {
            guard let legacy = store.annotations[key]?.annotation() else { continue }
            if merged.name == nil { merged.name = legacy.name }
            if merged.comments == nil { merged.comments = legacy.comments }
            if merged.firstSeen == nil { merged.firstSeen = legacy.firstSeen }
            if let stored = legacy.lastSeen,
               merged.lastSeen == nil || stored > (merged.lastSeen ?? .distantPast) {
                merged.lastSeen = stored
            }
            if merged.lastHeardVia == .none { merged.lastHeardVia = legacy.lastHeardVia }
            if merged.vendorCache == nil { merged.vendorCache = legacy.vendorCache }
            if merged.identificationCache == nil { merged.identificationCache = legacy.identificationCache }
            store.annotations.removeValue(forKey: key)
        }

        mutate(&merged)
        store.annotations[primary] = StoredAnnotation(merged)
        state = store
        persist()
    }

    // MARK: - Persistence

    private func currentState() -> PersistedState {
        if let state { return state }
        let loaded = load()
        state = loaded
        return loaded
    }

    private func load() -> PersistedState {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return PersistedState() }
        do {
            let data = try Data(contentsOf: fileURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(PersistedState.self, from: data)
        } catch {
            lastError = "state.json could not be decoded: \(error)"
            backUpCorruptFile()
            return PersistedState()
        }
    }

    /// Keeps the unreadable file around (once) instead of silently deleting
    /// user data on the first write.
    private func backUpCorruptFile() {
        let backup = directory.appendingPathComponent("state.corrupt.json")
        guard !FileManager.default.fileExists(atPath: backup.path) else { return }
        try? FileManager.default.copyItem(at: fileURL, to: backup)
    }

    private func persist() {
        guard let state else { return }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(state)

            let temporary = directory.appendingPathComponent("state.json.\(UUID().uuidString).tmp")
            try data.write(to: temporary)
            if FileManager.default.fileExists(atPath: fileURL.path) {
                _ = try FileManager.default.replaceItemAt(fileURL, withItemAt: temporary)
            } else {
                try FileManager.default.moveItem(at: temporary, to: fileURL)
            }
            lastError = nil
        } catch {
            lastError = "state.json could not be written: \(error)"
        }
    }

    // MARK: - File shape

    /// Every field is defaulted and decoded leniently so a state file written
    /// by a newer build still opens in an older one.
    struct PersistedState: Codable {
        var schemaVersion: Int = 1
        var annotations: [String: StoredAnnotation] = [:]
        var ranges: [SavedRange] = []
        var lastConfiguration: ScanConfiguration?

        init() {}

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            schemaVersion = (try? container.decodeIfPresent(Int.self, forKey: .schemaVersion)) ?? 1

            // One unreadable entry must not discard the rest of the file.
            let storedAnnotations = (try? container.decodeIfPresent(
                [String: Lossy<StoredAnnotation>].self, forKey: .annotations)) ?? nil
            annotations = storedAnnotations?.compactMapValues { $0.value } ?? [:]

            let storedRanges = (try? container.decodeIfPresent(
                [Lossy<StoredRange>].self, forKey: .ranges)) ?? nil
            ranges = storedRanges?.compactMap { $0.value?.savedRange() } ?? []

            let storedConfiguration = (try? container.decodeIfPresent(
                Lossy<StoredConfiguration>.self, forKey: .lastConfiguration)) ?? nil
            lastConfiguration = storedConfiguration?.value?.configuration()
        }
    }

    /// Decodes a value without ever throwing: an incompatible entry becomes nil
    /// instead of failing its container.
    struct Lossy<Wrapped: Decodable>: Decodable {
        let value: Wrapped?

        init(from decoder: Decoder) throws {
            value = try? Wrapped(from: decoder)
        }
    }

    /// `ScanConfiguration` has non-optional fields and a synthesized decoder;
    /// mirror it with optionals so older and newer files both load.
    struct StoredConfiguration: Decodable {
        var interfaceName: String?
        var startAddress: String?
        var endAddress: String?
        var resolvesNames: Bool?
        var identifiesDevices: Bool?
        var portScanEnabled: Bool?
        var portPreset: PortPreset?
        var timeoutMilliseconds: Int?

        enum CodingKeys: String, CodingKey {
            case interfaceName, startAddress, endAddress, resolvesNames, identifiesDevices
            case portScanEnabled, portPreset, timeoutMilliseconds
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            interfaceName = try? container.decodeIfPresent(String.self, forKey: .interfaceName)
            startAddress = try? container.decodeIfPresent(String.self, forKey: .startAddress)
            endAddress = try? container.decodeIfPresent(String.self, forKey: .endAddress)
            resolvesNames = try? container.decodeIfPresent(Bool.self, forKey: .resolvesNames)
            identifiesDevices = try? container.decodeIfPresent(Bool.self, forKey: .identifiesDevices)
            portScanEnabled = try? container.decodeIfPresent(Bool.self, forKey: .portScanEnabled)
            portPreset = try? container.decodeIfPresent(PortPreset.self, forKey: .portPreset)
            timeoutMilliseconds = try? container.decodeIfPresent(Int.self, forKey: .timeoutMilliseconds)
        }

        func configuration() -> ScanConfiguration {
            ScanConfiguration(interfaceName: interfaceName,
                              startAddress: startAddress,
                              endAddress: endAddress,
                              resolvesNames: resolvesNames ?? true,
                              identifiesDevices: identifiesDevices ?? true,
                              portScanEnabled: portScanEnabled ?? true,
                              portPreset: portPreset ?? .common,
                              timeoutMilliseconds: timeoutMilliseconds ?? 700)
        }
    }

    struct StoredRange: Decodable {
        var id: UUID?
        var name: String?
        var configuration: StoredConfiguration?

        enum CodingKeys: String, CodingKey {
            case id, name, configuration
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = try? container.decodeIfPresent(UUID.self, forKey: .id)
            name = try? container.decodeIfPresent(String.self, forKey: .name)
            configuration = try? container.decodeIfPresent(StoredConfiguration.self, forKey: .configuration)
        }

        func savedRange() -> SavedRange? {
            guard let id else { return nil }
            return SavedRange(id: id,
                              name: name ?? "",
                              configuration: configuration?.configuration() ?? ScanConfiguration())
        }
    }

    struct StoredAnnotation: Codable {
        var name: String?
        var comments: String?
        var firstSeen: Date?
        var lastSeen: Date?
        var lastHeardVia: LastHeardVia?
        var vendorCache: String?
        var identificationCache: String?

        init(_ annotation: HostAnnotation) {
            name = annotation.name
            comments = annotation.comments
            firstSeen = annotation.firstSeen
            lastSeen = annotation.lastSeen
            lastHeardVia = annotation.lastHeardVia
            vendorCache = annotation.vendorCache
            identificationCache = annotation.identificationCache
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            name = try? container.decodeIfPresent(String.self, forKey: .name)
            comments = try? container.decodeIfPresent(String.self, forKey: .comments)
            firstSeen = try? container.decodeIfPresent(Date.self, forKey: .firstSeen)
            lastSeen = try? container.decodeIfPresent(Date.self, forKey: .lastSeen)
            lastHeardVia = try? container.decodeIfPresent(LastHeardVia.self, forKey: .lastHeardVia)
            vendorCache = try? container.decodeIfPresent(String.self, forKey: .vendorCache)
            identificationCache = try? container.decodeIfPresent(String.self,
                                                                  forKey: .identificationCache)
        }

        func annotation() -> HostAnnotation {
            HostAnnotation(name: name, comments: comments, firstSeen: firstSeen,
                           lastSeen: lastSeen, lastHeardVia: lastHeardVia ?? .none,
                           vendorCache: vendorCache, identificationCache: identificationCache)
        }
    }
}
