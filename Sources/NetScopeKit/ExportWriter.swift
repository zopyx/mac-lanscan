import Foundation

/// Delimited text formats offered in the export menu.
public enum ExportFormat: String, CaseIterable, Sendable {
    case csv
    case tsv
    case psv

    public var delimiter: Character {
        switch self {
        case .csv: return ","
        case .tsv: return "\t"
        case .psv: return "|"
        }
    }

    /// Suggested file extension — the raw value.
    public var fileExtension: String { rawValue }

    public var displayName: String {
        switch self {
        case .csv: return "CSV"
        case .tsv: return "TSV"
        case .psv: return "PSV"
        }
    }
}

/// One exported column; `id` matches the app's column identifiers.
public struct ExportColumn: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String

    public init(id: String, title: String) {
        self.id = id
        self.title = title
    }
}

public extension ExportColumn {
    static let ipv4 = ExportColumn(id: "ipv4", title: "IPv4")
    static let ipv6Local = ExportColumn(id: "ipv6Local", title: "IPv6 local")
    static let ipv6Global = ExportColumn(id: "ipv6Global", title: "IPv6 global")
    static let mac = ExportColumn(id: "mac", title: "MAC")
    static let hostname = ExportColumn(id: "hostname", title: "Hostname")
    static let ping = ExportColumn(id: "ping", title: "Ping")
    static let vendor = ExportColumn(id: "vendor", title: "Vendor")
    static let identification = ExportColumn(id: "identification", title: "Identification")
    static let ports = ExportColumn(id: "ports", title: "Ports")
    static let lastSeen = ExportColumn(id: "lastSeen", title: "Last seen")
    static let comments = ExportColumn(id: "comments", title: "Comments")
    static let dns = ExportColumn(id: "dns", title: "DNS name")
    static let mdns = ExportColumn(id: "mdns", title: "mDNS name")
    static let smb = ExportColumn(id: "smb", title: "SMB name")
    static let smbDomain = ExportColumn(id: "smbDomain", title: "SMB domain")

    /// Every column, in the app's default order.
    static let all: [ExportColumn] = [
        .ipv4, .ipv6Local, .ipv6Global, .mac, .hostname, .ping, .vendor,
        .identification, .ports, .lastSeen, .comments, .dns, .mdns, .smb, .smbDomain,
    ]
}

public enum ExportWriter {

    /// Renders a header row plus one row per host as RFC 4180-style delimited
    /// text with `\n` line endings.
    public static func write(hosts: [NetworkHost],
                             columns: [ExportColumn],
                             format: ExportFormat) -> String {
        let delimiter = format.delimiter
        var lines: [String] = []
        lines.reserveCapacity(hosts.count + 1)
        lines.append(columns.map { quote($0.title, delimiter: delimiter) }.joined(separator: String(delimiter)))

        for host in hosts {
            let row = columns.map { column in
                quote(value(for: column.id, host: host), delimiter: delimiter)
            }
            lines.append(row.joined(separator: String(delimiter)))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// Field text for a column id. Unknown ids export as empty rather than
    /// crashing, so a newer column set cannot break an older writer.
    public static func value(for id: String, host: NetworkHost) -> String {
        switch id {
        case "ipv4": return host.ipv4 ?? ""
        case "ipv6Local": return host.ipv6LinkLocal ?? ""
        case "ipv6Global": return host.ipv6Global ?? ""
        case "mac": return host.mac ?? ""
        case "hostname": return host.displayName
        case "ping": return pingText(host.ping)
        case "vendor": return host.vendor ?? ""
        case "identification": return host.identification ?? ""
        case "ports": return host.openPorts.map(String.init).joined(separator: ", ")
        case "lastSeen": return timestamp(host.lastSeen)
        case "comments": return host.comments ?? ""
        case "dns": return host.dnsName ?? ""
        case "mdns": return host.mdnsName ?? ""
        case "smb": return host.smbName ?? ""
        case "smbDomain": return host.smbDomain ?? ""
        default: return ""
        }
    }

    /// Short human wording for the Ping column.
    public static func pingText(_ state: PingState) -> String {
        switch state {
        case .online: return "Online"
        case .offline: return "Offline"
        case .noPing: return "No ping (present)"
        case .unknown: return "Unknown"
        }
    }

    static func timestamp(_ date: Date?) -> String {
        guard let date else { return "" }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    /// RFC 4180: quote when the value contains the delimiter, a quote, CR or
    /// LF; escape inner quotes by doubling them.
    static func quote(_ value: String, delimiter: Character) -> String {
        let needsQuoting = value.contains(delimiter)
            || value.contains("\"")
            || value.contains("\r")
            || value.contains("\n")
        guard needsQuoting else { return value }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
