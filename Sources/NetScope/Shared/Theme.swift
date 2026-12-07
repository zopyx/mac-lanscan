import SwiftUI
import NetScopeKit

/// Visual language for NetScope. One place for every colour and type ramp so the
/// window, the inspector and every sheet stay in sync.
public enum Theme {

    // MARK: Accent + semantic colours

    public static let accent = Color(red: 0.32, green: 0.60, blue: 1.00)
    public static let accentDeep = Color(red: 0.18, green: 0.42, blue: 0.92)
    public static let online = Color(red: 0.20, green: 0.84, blue: 0.49)
    public static let offline = Color(red: 0.95, green: 0.34, blue: 0.36)
    public static let noPing = Color(red: 0.98, green: 0.79, blue: 0.25)
    public static let unknown = Color(white: 0.45)

    // MARK: Surfaces

    public static func page(_ scheme: ColorScheme) -> AnyShapeStyle {
        if scheme == .dark {
            return AnyShapeStyle(LinearGradient(
                colors: [Color(red: 0.055, green: 0.067, blue: 0.082),
                         Color(red: 0.078, green: 0.094, blue: 0.116)],
                startPoint: .top, endPoint: .bottom))
        }
        return AnyShapeStyle(LinearGradient(
            colors: [Color(red: 0.965, green: 0.972, blue: 0.980),
                     Color(red: 0.933, green: 0.945, blue: 0.958)],
            startPoint: .top, endPoint: .bottom))
    }

    public static func panel(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.086, green: 0.102, blue: 0.125) : Color.white
    }

    public static func panelRaised(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.110, green: 0.130, blue: 0.158) : Color(red: 0.98, green: 0.98, blue: 0.99)
    }

    public static func header(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.125, green: 0.148, blue: 0.180) : Color(red: 0.949, green: 0.957, blue: 0.965)
    }

    public static func rowAlternate(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.022) : Color.black.opacity(0.022)
    }

    public static func separator(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.075) : Color.black.opacity(0.09)
    }

    public static func textPrimary(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.93) : Color(red: 0.09, green: 0.10, blue: 0.12)
    }

    public static func textSecondary(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.52) : Color(red: 0.40, green: 0.43, blue: 0.47)
    }

    public static func textTertiary(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.32) : Color(red: 0.55, green: 0.58, blue: 0.62)
    }

    // MARK: Type

    public static func mono(_ size: CGFloat = 12, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }

    public static let sectionLabel = Font.system(size: 10, weight: .semibold)
    public static let fieldLabel = Font.system(size: 11, weight: .regular)
    public static let fieldValue = Font.system(size: 11.5, weight: .medium)
    public static let toolbarCaption = Font.system(size: 9.5, weight: .medium)

    // MARK: Metrics

    public enum Metric {
        public static let toolbarHeight: CGFloat = 62
        public static let inspectorWidth: CGFloat = 336
        public static let statusBarHeight: CGFloat = 28
        public static let rowHeight: CGFloat = 24
        public static let corner: CGFloat = 10
        public static let fieldRowHeight: CGFloat = 22
    }
}

// MARK: - Reusable components shared by every surface

public struct StatusDot: View {
    public var state: PingState
    public var size: CGFloat = 9
    public var showsHalo: Bool = true

    public init(state: PingState, size: CGFloat = 9, showsHalo: Bool = true) {
        self.state = state
        self.size = size
        self.showsHalo = showsHalo
    }

    private var color: Color {
        switch state {
        case .online: return Theme.online
        case .offline: return Theme.offline
        case .noPing: return Theme.noPing
        case .unknown: return Theme.unknown
        }
    }

    public var body: some View {
        ZStack {
            if showsHalo {
                Circle().fill(color.opacity(0.22)).frame(width: size * 2.1, height: size * 2.1)
            }
            Circle()
                .fill(color)
                .frame(width: size, height: size)
                .overlay(Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 0.5))
        }
        .frame(width: size * 2.1, height: size * 2.1)
        .help(state.label)
        .accessibilityLabel(state.label)
    }
}

/// Square-ish toolbar button: glyph above a tiny caption, hover highlight.
public struct ToolbarActionButton: View {
    public var systemImage: String
    public var title: String
    public var isEnabled: Bool
    public var isDestructive: Bool
    public var action: () -> Void

    @State private var hovering = false
    @Environment(\.colorScheme) private var scheme

    public init(_ title: String, systemImage: String, isEnabled: Bool = true,
                isDestructive: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.isEnabled = isEnabled
        self.isDestructive = isDestructive
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: systemImage)
                    .font(.system(size: 17, weight: .regular))
                    .frame(height: 20)
                Text(title)
                    .font(Theme.toolbarCaption)
                    .lineLimit(1)
            }
            .foregroundStyle(isEnabled ? Theme.textPrimary(scheme).opacity(hovering ? 1 : 0.82)
                                       : Theme.textTertiary(scheme))
            .frame(minWidth: 58)
            .padding(.vertical, 5)
            .padding(.horizontal, 6)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(hovering && isEnabled ? Color.primary.opacity(0.08) : Color.clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .onHover { hovering = $0 }
        .accessibilityLabel(title)
    }
}

/// Uppercase section caption used in the inspector.
public struct SectionCaption: View {
    public var text: String
    @Environment(\.colorScheme) private var scheme

    public init(_ text: String) { self.text = text }

    public var body: some View {
        Text(text.uppercased())
            .font(Theme.sectionLabel)
            .kerning(0.6)
            .foregroundStyle(Theme.textTertiary(scheme))
    }
}

/// Label left, value right — the inspector's field row.
public struct FieldRow: View {
    public var label: String
    public var value: String
    public var isEmphasized: Bool
    public var mono: Bool

    @Environment(\.colorScheme) private var scheme

    public init(_ label: String, value: String, isEmphasized: Bool = false, mono: Bool = false) {
        self.label = label
        self.value = value
        self.isEmphasized = isEmphasized
        self.mono = mono
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .font(Theme.fieldLabel)
                .foregroundStyle(Theme.textSecondary(scheme))
                .frame(width: 108, alignment: .leading)
            Text(value.isEmpty ? "No Selection" : value)
                .font(mono ? Theme.mono(11) : Theme.fieldValue)
                .foregroundStyle(value.isEmpty ? Theme.textTertiary(scheme)
                                               : (isEmphasized ? Theme.textPrimary(scheme) : Theme.textSecondary(scheme)))
                .textSelection(.enabled)
                .lineLimit(2)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: Theme.Metric.fieldRowHeight)
    }
}

/// Small rounded badge, e.g. "PRO" or a port count.
public struct PillBadge: View {
    public var text: String
    public var tint: Color

    public init(_ text: String, tint: Color = Theme.accent) {
        self.text = text
        self.tint = tint
    }

    public var body: some View {
        Text(text)
            .font(.system(size: 9.5, weight: .semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(tint.opacity(0.18)))
            .foregroundStyle(tint)
    }
}

/// Thin animated progress rail used in the toolbar.
public struct ScanProgressRail: View {
    public var progress: Double
    public var isIndeterminate: Bool
    @Environment(\.colorScheme) private var scheme

    public init(progress: Double, isIndeterminate: Bool = false) {
        self.progress = progress
        self.isIndeterminate = isIndeterminate
    }

    public var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.10))
                if isIndeterminate {
                    TimelineView(.animation(minimumInterval: 1 / 30)) { timeline in
                        let phase = timeline.date.timeIntervalSinceReferenceDate
                            .truncatingRemainder(dividingBy: 1.4) / 1.4
                        Capsule()
                            .fill(LinearGradient(colors: [Theme.accentDeep.opacity(0.0), Theme.accent, Theme.accentDeep.opacity(0.0)],
                                                 startPoint: .leading, endPoint: .trailing))
                            .frame(width: geo.size.width * 0.32)
                            .offset(x: (geo.size.width * 1.32) * phase - geo.size.width * 0.32)
                    }
                    .clipShape(Capsule())
                } else {
                    Capsule()
                        .fill(LinearGradient(colors: [Theme.accentDeep, Theme.accent],
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(2, geo.size.width * progress))
                        .animation(.easeOut(duration: 0.25), value: progress)
                }
            }
        }
        .frame(height: 4)
    }
}

/// Centered empty state for the table and the inspector.
public struct EmptyState: View {
    public var systemImage: String
    public var title: String
    public var message: String
    @Environment(\.colorScheme) private var scheme

    public init(systemImage: String, title: String, message: String) {
        self.systemImage = systemImage
        self.title = title
        self.message = message
    }

    public var body: some View {
        VStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(Theme.textTertiary(scheme))
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.textSecondary(scheme))
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(Theme.textTertiary(scheme))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Rounded, hairline-bordered container for inspector blocks.
public struct PanelCard<Content: View>: View {
    var padding: CGFloat
    @ViewBuilder var content: Content
    @Environment(\.colorScheme) private var scheme

    public init(padding: CGFloat = 12, @ViewBuilder content: () -> Content) {
        self.padding = padding
        self.content = content()
    }

    public var body: some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: Theme.Metric.corner, style: .continuous)
                    .fill(Theme.panelRaised(scheme))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Metric.corner, style: .continuous)
                        .strokeBorder(Theme.separator(scheme), lineWidth: 0.7))
            )
    }
}

// MARK: - Column contract (shared by table, inspector and column sheet)

public struct ColumnOption: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let width: CGFloat
    public var isVisible: Bool

    public init(id: String, title: String, width: CGFloat, isVisible: Bool) {
        self.id = id
        self.title = title
        self.width = width
        self.isVisible = isVisible
    }
}

public extension ColumnOption {
    /// Canonical order; the table, the column sheet and exports all start here.
    static let defaults: [ColumnOption] = [
        .init(id: "ipv4", title: "IPv4 address", width: 132, isVisible: true),
        .init(id: "ipv6Local", title: "IPv6 local", width: 190, isVisible: true),
        .init(id: "ipv6Global", title: "IPv6 global", width: 250, isVisible: true),
        .init(id: "mac", title: "MAC address", width: 148, isVisible: true),
        .init(id: "hostname", title: "Hostname", width: 210, isVisible: true),
        .init(id: "ping", title: "Ping", width: 54, isVisible: true),
        .init(id: "vendor", title: "Vendor", width: 230, isVisible: true),
        .init(id: "identification", title: "Identification", width: 190, isVisible: false),
        .init(id: "ports", title: "Ports", width: 160, isVisible: false),
        .init(id: "lastSeen", title: "Last seen", width: 100, isVisible: false),
        .init(id: "comments", title: "Comments", width: 200, isVisible: false),
        .init(id: "dns", title: "DNS name", width: 200, isVisible: false),
        .init(id: "mdns", title: "mDNS name", width: 200, isVisible: false),
        .init(id: "smb", title: "SMB name", width: 190, isVisible: false),
        .init(id: "smbDomain", title: "SMB domain", width: 150, isVisible: false),
    ]
}

public extension NetworkHost {
    /// Plain text for one column id — used by sorting, the table and the inspector.
    func text(forColumn id: String) -> String {
        switch id {
        case "ipv4": return ipv4 ?? ""
        case "ipv6Local": return ipv6LinkLocal ?? ""
        case "ipv6Global": return ipv6Global ?? ""
        case "mac": return mac ?? ""
        case "hostname": return displayName
        case "ping": return ping.label
        case "vendor": return vendor ?? ""
        case "identification": return identificationText
        case "ports": return portSummary
        case "lastSeen": return lastSeenText
        case "comments": return comments ?? ""
        case "dns": return dnsName ?? ""
        case "mdns": return mdnsName ?? ""
        case "smb": return smbName ?? ""
        case "smbDomain": return smbDomain ?? ""
        default: return ""
        }
    }
}
