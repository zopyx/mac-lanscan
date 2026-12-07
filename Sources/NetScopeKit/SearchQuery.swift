import Foundation

/// LanScan-style search expression.
///
/// Grammar: whitespace separates terms, a leading `-` excludes, double quotes
/// keep a phrase together. Matching is case- and diacritic-insensitive and
/// covers every textual field of a host as well as its open ports.
///
///     router -printer "living room"
///
/// An empty query matches every host.
public struct SearchQuery: Sendable, Equatable {

    /// Terms a host must contain (already unquoted, original case).
    public let requiredTerms: [String]
    /// Terms a host must not contain.
    public let excludedTerms: [String]

    private let requiredFolded: [String]
    private let excludedFolded: [String]

    public init(_ text: String) {
        let parsed = SearchQuery.parse(text)
        requiredTerms = parsed.required
        excludedTerms = parsed.excluded
        requiredFolded = parsed.required.map(SearchQuery.fold)
        excludedFolded = parsed.excluded.map(SearchQuery.fold)
    }

    public var isEmpty: Bool {
        requiredTerms.isEmpty && excludedTerms.isEmpty
    }

    public func matches(_ host: NetworkHost) -> Bool {
        if isEmpty { return true }
        let haystack = SearchQuery.haystack(for: host)
        for term in requiredFolded where !SearchQuery.contains(term, in: haystack, host: host) {
            return false
        }
        for term in excludedFolded where SearchQuery.contains(term, in: haystack, host: host) {
            return false
        }
        return true
    }

    // MARK: - Parsing

    static func parse(_ text: String) -> (required: [String], excluded: [String]) {
        var required: [String] = []
        var excluded: [String] = []
        let characters = Array(text)
        var index = 0

        while index < characters.count {
            let character = characters[index]
            if character.isWhitespace { index += 1; continue }

            var negate = false
            if character == "-" {
                negate = true
                index += 1
            }
            guard index < characters.count else { break }

            var token = ""
            if characters[index] == "\"" {
                index += 1
                while index < characters.count, characters[index] != "\"" {
                    token.append(characters[index])
                    index += 1
                }
                if index < characters.count { index += 1 }   // closing quote
            } else {
                while index < characters.count, !characters[index].isWhitespace {
                    token.append(characters[index])
                    index += 1
                }
            }

            let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if negate { excluded.append(trimmed) } else { required.append(trimmed) }
        }

        return (required, excluded)
    }

    // MARK: - Matching helpers

    static func fold(_ string: String) -> String {
        string.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                       locale: nil)
    }

    /// Every searchable field joined with newlines, folded.
    private static func haystack(for host: NetworkHost) -> String {
        var fields: [String] = []
        fields.append(host.ipv4 ?? "")
        fields.append(host.ipv6LinkLocal ?? "")
        fields.append(host.ipv6Global ?? "")
        if let mac = host.mac {
            fields.append(mac)
            // Also allow "74427f6864c3" to match "74:42:7f:68:64:c3".
            fields.append(mac.filter { $0.isHexDigit })
        }
        fields.append(host.displayName)
        fields.append(host.comments ?? "")
        fields.append(host.vendor ?? "")
        fields.append(host.identification ?? "")
        fields.append(host.dnsName ?? "")
        fields.append(host.mdnsName ?? "")
        fields.append(host.smbName ?? "")
        fields.append(host.smbDomain ?? "")
        fields.append(host.openPorts.map(String.init).joined(separator: " "))
        return fold(fields.joined(separator: "\n"))
    }

    private static func contains(_ term: String, in haystack: String, host: NetworkHost) -> Bool {
        if haystack.contains(term) { return true }
        // Numeric terms also match an exact open port.
        if let port = Int(term), host.openPorts.contains(port) { return true }
        return false
    }
}
