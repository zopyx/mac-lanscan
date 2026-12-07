import Foundation

/// Turns an interface (or a user-typed start/end pair) into a scan range.
public enum SubnetMath {
    /// Hard cap for `addresses(from:to:)`; larger ranges would allocate hundreds of megabytes
    /// and take minutes to scan.
    public static let maxAddresses = 65_536

    /// Usable host range of the interface's IPv4 subnet, network and broadcast excluded.
    /// `/31` and `/32` fall back to the single interface address. `nil` without an IPv4 address.
    public static func range(for interface: InterfaceInfo) -> (start: String, end: String)? {
        guard let ipText = interface.ipv4, let address = IPv4Address(ipText) else { return nil }
        // Loopback is a single host, never a subnet to sweep.
        guard !interface.isLoopback else { return (start: ipText, end: ipText) }
        guard let maskText = interface.netmask, let mask = IPv4Address(maskText) else {
            return (start: ipText, end: ipText)
        }
        let network = IPv4Address(raw: address.raw & mask.raw)
        let broadcast = IPv4Address(raw: network.raw | ~mask.raw)

        if broadcast.raw > network.raw &+ 1 {
            let start = IPv4Address.string(from: network.raw &+ 1)
            let end = IPv4Address.string(from: broadcast.raw &- 1)
            return (start: start, end: end)
        }
        // /32 or /31: no separate network/broadcast hosts.
        return (start: ipText, end: ipText)
    }

    /// Inclusive address list for a dotted-quad range.
    ///
    /// Throws `ScanError.invalidRange` (German/English message) when an address is malformed,
    /// when the range is reversed, or when it exceeds `maxAddresses`.
    public static func addresses(from start: String, to end: String) throws -> [String] {
        let startText = start.trimmingCharacters(in: .whitespacesAndNewlines)
        let endText = end.trimmingCharacters(in: .whitespacesAndNewlines)

        guard let first = IPv4Address(startText), let last = IPv4Address(endText) else {
            throw ScanError.invalidRange(
                "Ungültiger Adressbereich \"\(start)\" – \"\(end)\": bitte gültige IPv4-Adressen eingeben. / Invalid address range, expected dotted-quad IPv4 addresses."
            )
        }
        guard first.raw <= last.raw else {
            throw ScanError.invalidRange(
                "Ungültiger Adressbereich: die Startadresse \(startText) liegt hinter der Endadresse \(endText). / Invalid address range: start address is greater than end address."
            )
        }
        let count = Int(last.raw - first.raw) + 1
        guard count <= maxAddresses else {
            throw ScanError.invalidRange(
                "Der Adressbereich \"\(startText)\" – \"\(endText)\" umfasst \(count) Adressen, erlaubt sind höchstens \(maxAddresses). / Range too large, at most \(maxAddresses) addresses are supported."
            )
        }
        return (0..<count).map { IPv4Address.string(from: first.raw &+ UInt32($0)) }
    }

    /// Number of addresses in the inclusive range, without materialising them.
    /// `nil` for malformed or reversed input. Deliberately not capped, so the UI can explain
    /// why `addresses(from:to:)` refuses a huge range.
    public static func addressCount(from start: String, to end: String) -> Int? {
        guard let first = IPv4Address(start.trimmingCharacters(in: .whitespacesAndNewlines)),
              let last = IPv4Address(end.trimmingCharacters(in: .whitespacesAndNewlines)),
              first.raw <= last.raw else { return nil }
        return Int(last.raw - first.raw) + 1
    }
}
