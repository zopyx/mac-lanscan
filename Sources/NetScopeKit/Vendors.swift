import Foundation

/// Whether the OUI table could be read.
public enum VendorLoadState: Sendable, Equatable {
    /// The table was decoded; `count` is the number of OUI prefixes.
    case loaded(count: Int)
    /// No `oui.json` in any bundle.
    case missing
    /// The file exists but could not be decoded.
    case failed(String)
}

/// IEEE OUI → vendor lookup with a lazily decoded, in-memory table.
///
/// The table ships as a SwiftPM `.copy` resource called `oui.json` with the
/// shape `{"v": ["Vendor A", ...], "o": {"74427F": 0, ...}}` (prefix → index
/// into `v`). It is ~40k prefixes, so decoding happens on the first lookup and
/// is cached for the life of the process.
public actor Vendors {

    public static let shared = Vendors()

    private var state: VendorLoadState?
    private var prefixes: [String: String] = [:]
    /// Unique vendor names, case-folded key → display name, for autocomplete.
    private var foldedNames: [(folded: String, display: String)] = []

    public init() {}

    /// Vendor for a MAC address, or nil when the address is malformed, locally
    /// administered (randomised) or the prefix is unknown.
    public func vendor(forMAC mac: String?) -> String? {
        guard let mac, !mac.isEmpty else { return nil }
        guard let prefix = MACAddress.ouiPrefix(mac) else { return nil }
        if Vendors.isLocallyAdministered(mac) { return nil }
        ensureLoaded()
        guard case .loaded = state else { return nil }
        guard let vendor = prefixes[prefix], !vendor.isEmpty else { return nil }
        return vendor
    }

    /// Locally administered bit (bit 1 of the first octet).
    ///
    /// `MACAddress.isLocallyAdministered` inspects only the first hex
    /// *character*, which is only correct when that digit's second bit happens
    /// to match the octet's. `74:42:7F:…` is globally administered but its
    /// first character `7` is not, so the byte is evaluated here instead.
    static func isLocallyAdministered(_ mac: String) -> Bool {
        let digits = mac.uppercased().filter { $0.isHexDigit }
        guard digits.count >= 2, let octet = UInt8(digits.prefix(2), radix: 16) else { return false }
        return octet & 0b10 != 0
    }

    /// Load state; performs the load on first call.
    @discardableResult
    public func loadState() -> VendorLoadState {
        ensureLoaded()
        return state ?? .missing
    }

    /// Vendor names matching `prefix`, prefix matches first, then substring
    /// matches, both case-insensitive and de-duplicated.
    public func suggestions(for prefix: String, limit: Int = 8) -> [String] {
        ensureLoaded()
        let needle = prefix.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty, limit > 0 else { return [] }

        var leading: [String] = []
        var containing: [String] = []
        var seen = Set<String>()

        for entry in foldedNames {
            if entry.folded.hasPrefix(needle) {
                if seen.insert(entry.display).inserted { leading.append(entry.display) }
            } else if entry.folded.contains(needle) {
                if seen.insert(entry.display).inserted { containing.append(entry.display) }
            }
            if leading.count >= limit { break }
        }

        var result = leading
        if result.count < limit {
            result.append(contentsOf: containing.prefix(limit - result.count))
        }
        return Array(result.prefix(limit))
    }

    // MARK: - Loading

    private func ensureLoaded() {
        guard state == nil else { return }
        guard let url = Self.resourceURL() else {
            state = .missing
            return
        }
        do {
            let data = try Data(contentsOf: url, options: [.mappedIfSafe])
            let table = try JSONDecoder().decode(OUTable.self, from: data)
            var map: [String: String] = [:]
            map.reserveCapacity(table.o.count)
            for (prefix, index) in table.o {
                guard index >= 0, index < table.v.count else { continue }
                let name = table.v[index]
                if !name.isEmpty { map[prefix.uppercased()] = name }
            }
            prefixes = map

            var unique: [String: String] = [:]
            for name in table.v where !name.isEmpty {
                let folded = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                if unique[folded] == nil { unique[folded] = name }
            }
            foldedNames = unique
                .map { (folded: $0.key, display: $0.value) }
                .sorted { $0.folded < $1.folded }

            state = .loaded(count: map.count)
        } catch {
            state = .failed(String(describing: error))
        }
    }

    /// SwiftPM `.copy("Resources/oui.json")` may land the file either at the
    /// bundle root or under `Resources/`; try both, then the app bundle.
    static func resourceURL() -> URL? {
        let bundles: [Bundle] = [Bundle.module, Bundle.main]
        for bundle in bundles {
            if let url = bundle.url(forResource: "oui", withExtension: "json", subdirectory: "Resources") {
                return url
            }
            if let url = bundle.url(forResource: "oui", withExtension: "json") {
                return url
            }
        }
        return nil
    }

    private struct OUTable: Decodable {
        let v: [String]
        let o: [String: Int]
    }
}
