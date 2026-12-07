import SwiftUI
import NetScopeKit

// MARK: - Device kind
//
// Picks an SF Symbol + a calm tint from whatever the scan learned about a host.
// Ordering matters: the most specific product name wins before a vendor match.

enum DeviceKind: Hashable {
    case tv, homePod, speaker, printer, router, laptop, phone, tablet
    case server, camera, watch, desktop, unknown

    var symbol: String {
        switch self {
        case .tv: return "tv"
        case .homePod: return "hifispeaker.fill"
        case .speaker: return "hifispeaker"
        case .printer: return "printer.fill"
        case .router: return "wifi.router"
        case .laptop: return "laptopcomputer"
        case .phone: return "iphone"
        case .tablet: return "ipad"
        case .server: return "server.rack"
        case .camera: return "video.fill"
        case .watch: return "applewatch"
        case .desktop: return "desktopcomputer"
        case .unknown: return "questionmark.circle"
        }
    }

    var tint: Color {
        switch self {
        case .tv: return Color(red: 0.60, green: 0.52, blue: 0.96)
        case .homePod: return Color(red: 0.94, green: 0.56, blue: 0.72)
        case .speaker: return Color(red: 0.94, green: 0.56, blue: 0.72)
        case .printer: return Color(red: 0.36, green: 0.74, blue: 0.64)
        case .router: return Theme.accent
        case .laptop: return Color(red: 0.54, green: 0.63, blue: 0.76)
        case .phone: return Color(red: 0.36, green: 0.78, blue: 0.60)
        case .tablet: return Color(red: 0.36, green: 0.78, blue: 0.60)
        case .server: return Color(red: 0.53, green: 0.60, blue: 0.96)
        case .camera: return Color(red: 0.94, green: 0.52, blue: 0.52)
        case .watch: return Color(red: 0.86, green: 0.66, blue: 0.36)
        case .desktop: return Color(red: 0.54, green: 0.63, blue: 0.76)
        case .unknown: return Color(white: 0.52)
        }
    }

    var label: String {
        switch self {
        case .tv: return "Television"
        case .homePod: return "Smart speaker"
        case .speaker: return "Speaker"
        case .printer: return "Printer"
        case .router: return "Network device"
        case .laptop: return "Laptop"
        case .phone: return "Phone"
        case .tablet: return "Tablet"
        case .server: return "Server"
        case .camera: return "Camera"
        case .watch: return "Watch"
        case .desktop: return "Desktop"
        case .unknown: return "Device"
        }
    }

    static func resolve(_ host: NetworkHost?) -> DeviceKind {
        guard let host else { return .unknown }
        let text = [host.identification, host.vendor, host.displayName,
                    host.mdnsName, host.dnsName, host.smbName]
            .compactMap { $0?.lowercased() }
            .joined(separator: " ")
        let services = host.services.map { $0.lowercased() }
        func has(_ needles: [String]) -> Bool { needles.contains { text.contains($0) } }

        if has(["apple tv", "appletv", "chromecast", "smart tv", "bravia", "fire tv"]) { return .tv }
        if has(["homepod"]) { return .homePod }
        if has(["printer", "brother", "epson", "canon", "lexmark", "xerox",
                "kyocera", "ricoh", "hewlett", "officejet", "laserjet"]) { return .printer }
        if services.contains(where: { $0.contains("_ipp") || $0.contains("_printer") }) { return .printer }
        if has(["camera", "hikvision", "dahua", "reolink", "axis ", "doorbell", "webcam"]) { return .camera }
        if has(["ipad"]) { return .tablet }
        if has(["iphone", "pixel ", "galaxy s"]) { return .phone }
        if has(["watch"]) { return .watch }
        if has(["macbook", "laptop", "notebook", "thinkpad", "xps ", "surface book"]) { return .laptop }
        if has(["imac", "mac mini", "mac studio", "mac pro", "desktop", "workstation", "optiplex"]) { return .desktop }
        if has(["nas", "synology", "qnap", "server", "rack", "proliant", "poweredge", "diskstation"]) { return .server }
        if has(["router", "airport", "unifi", "ubiquiti", "access point", "fritz", "netgear",
                "tp-link", "linksys", "aruba", "cisco", "deco", "eero", "repeater"]) { return .router }
        if services.contains(where: { $0.contains("_raop") || $0.contains("_sonos") }) { return .speaker }
        if services.contains(where: { $0.contains("_airplay") || $0.contains("_googlecast") }) { return .tv }
        if services.contains(where: { $0.contains("_companion-link") }) { return .phone }
        return .unknown
    }
}

struct DeviceGlyph: View {
    var kind: DeviceKind
    var size: CGFloat = 46

    var body: some View {
        let tint = kind.tint
        RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
            .fill(LinearGradient(colors: [tint.opacity(0.24), tint.opacity(0.09)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
                    .strokeBorder(tint.opacity(0.24), lineWidth: 0.8)
            )
            .overlay(
                Image(systemName: kind.symbol)
                    .font(.system(size: size * 0.40, weight: .regular))
                    .foregroundStyle(tint.opacity(0.95))
            )
            .frame(width: size, height: size)
            .accessibilityLabel(kind.label)
    }
}

// MARK: - Small shared atoms

/// 1 pt separator in Theme's hairline colour.
struct Hairline: View {
    var opacity: Double = 1
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Rectangle()
            .fill(Theme.separator(scheme).opacity(opacity))
            .frame(height: 1)
    }
}

/// Wrapping row of chips/items. Pure SwiftUI so it renders in ImageRenderer.
struct FlowLayout: Layout {
    var spacing: CGFloat = 5
    var lineSpacing: CGFloat = 5

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth {
                x = 0
                y += lineHeight + lineSpacing
                lineHeight = 0
            }
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
        return CGSize(width: proposal.width ?? max(0, x - spacing), height: y + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize,
                       subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var lineHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += lineHeight + lineSpacing
                lineHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
    }
}

/// Indeterminate arc spinner. ProgressView is AppKit-backed and does not draw
/// in ImageRenderer, so every busy state uses this instead.
struct ArcSpinner: View {
    var size: CGFloat = 11
    var tint: Color = .white
    var lineWidth: CGFloat = 1.6

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { context in
            let phase = context.date.timeIntervalSinceReferenceDate
                .truncatingRemainder(dividingBy: 0.9) / 0.9
            Circle()
                .trim(from: 0.05, to: 0.62)
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(phase * 360))
                .frame(width: size, height: size)
        }
        .frame(width: size, height: size)
        .accessibilityLabel("Working")
    }
}

/// Keycap for the help sheet's shortcut table.
struct KeyCap: View {
    var text: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium, design: .rounded))
            .foregroundStyle(Theme.textPrimary(scheme).opacity(0.82))
            .frame(minWidth: 19, minHeight: 18)
            .padding(.horizontal, 5)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Theme.textPrimary(scheme).opacity(0.065))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(Theme.separator(scheme), lineWidth: 0.8)
            )
    }
}

// MARK: - Editable text
//
// A TextField is an AppKit control and renders as an empty block in ImageRenderer.
// Draw the value with Text and keep a near-invisible TextField above it for input;
// on focus the native field takes over (with cursor and selection).

struct GhostField: View {
    var placeholder: String
    @Binding var text: String
    var font: Font = .system(size: 11.5, weight: .medium)
    var color: Color
    var placeholderColor: Color
    var focusesOnAppear: Bool = false
    var onSubmit: () -> Void = {}
    var onCancel: () -> Void = {}

    @FocusState private var focused: Bool

    var body: some View {
        ZStack(alignment: .leading) {
            if !focused {
                Text(text.isEmpty ? placeholder : text)
                    .font(font)
                    .foregroundStyle(text.isEmpty ? placeholderColor : color)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            TextField("", text: $text)
                .textFieldStyle(.plain)
                .font(font)
                .foregroundStyle(color)
                .focused($focused)
                .opacity(focused ? 1 : 0.012)
                .onSubmit(onSubmit)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
        .onExitCommand(perform: onCancel)
        .task {
            if focusesOnAppear {
                try? await Task.sleep(for: .milliseconds(60))
                focused = true
            }
        }
    }
}

// MARK: - Scroll container
//
// ScrollView is AppKit-backed and renders blank in ImageRenderer. Production uses
// a real ScrollView; the snapshot harness flips `isSnapshotRendering` and gets the same
// content laid out without the scroll host.

struct ScrollableContent<Content: View>: View {
    @ViewBuilder var content: Content
    /// Declared by the app target (`isSnapshotRendering` in NetScopeApp.swift).
    @Environment(\.isSnapshotRendering) private var isSnapshot

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        if isSnapshot {
            content
        } else {
            ScrollView(.vertical) {
                content
            }
            .scrollIndicators(.never)
        }
    }
}

/// Prefix / range maths for the scan form.
///
/// `IPv4Address.prefixLength` in the shared model returns 0 for a /24 (it uses
/// `leadingZeroBitCount`), so the sheet derives the prefix from the raw mask itself.
enum LocalSubnet {
    struct Info {
        let network: String
        let prefix: Int
        let first: String
        let last: String
        let count: Int
        var cidr: String { "\(network)/\(prefix)" }
    }

    static func info(ipv4: String, netmask: String) -> Info? {
        guard let ip = IPv4Address(ipv4), let mask = IPv4Address(netmask) else { return nil }
        let prefix = prefixLength(mask.raw)
        let expected: UInt32 = prefix == 0 ? 0 : ~UInt32(0) << UInt32(32 - prefix)
        guard mask.raw == expected else { return nil }   // non-contiguous mask
        let network = ip.raw & mask.raw
        let broadcast = network | ~mask.raw
        guard broadcast > network + 1 else { return nil }
        let first = network + 1
        let last = broadcast - 1
        let count = Int(last - first) + 1
        guard count <= 65_536 else { return nil }
        return Info(network: IPv4Address.string(from: network), prefix: prefix,
                    first: IPv4Address.string(from: first),
                    last: IPv4Address.string(from: last),
                    count: count)
    }

    static func prefixLength(_ raw: UInt32) -> Int {
        var count = 0
        for bit in stride(from: 31, through: 0, by: -1) {
            if raw & (UInt32(1) << UInt32(bit)) != 0 { count += 1 } else { break }
        }
        return count
    }
}

// MARK: - Sheet atoms

struct SheetHeader: View {
    var title: String
    var subtitle: String?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.textPrimary(scheme))
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary(scheme))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Section caption above a flat form block.
struct FormSection<Content: View>: View {
    var title: String
    @ViewBuilder var content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            SectionCaption(title)
            content
        }
    }
}

struct FieldShell<Content: View>: View {
    var height: CGFloat = 26
    @ViewBuilder var content: Content
    @Environment(\.colorScheme) private var scheme

    init(height: CGFloat = 26, @ViewBuilder content: () -> Content) {
        self.height = height
        self.content = content()
    }

    var body: some View {
        content
            .padding(.horizontal, 9)
            .frame(height: height)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(0.05))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(Theme.separator(scheme), lineWidth: 0.8)
            )
    }
}

struct ActionButton: View {
    enum Kind { case primary, secondary, quiet }

    var title: String
    var kind: Kind = .secondary
    var systemImage: String?
    var fillsWidth: Bool = false
    var action: () -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    init(_ title: String, kind: Kind = .secondary, systemImage: String? = nil,
         fillsWidth: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.kind = kind
        self.systemImage = systemImage
        self.fillsWidth = fillsWidth
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let systemImage {
                    Image(systemName: systemImage).font(.system(size: 10.5, weight: .semibold))
                }
                Text(title).font(.system(size: 11.5, weight: .semibold))
            }
            .foregroundStyle(foreground)
            .padding(.horizontal, 14)
            .frame(height: 28)
            .frame(maxWidth: fillsWidth ? .infinity : nil)
            .background(background)
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .opacity(isEnabled ? 1 : 0.42)
        .animation(.easeOut(duration: 0.12), value: hovering)
    }

    private var foreground: Color {
        switch kind {
        case .primary: return .white
        case .secondary: return Theme.textPrimary(scheme)
        case .quiet: return Theme.textSecondary(scheme)
        }
    }

    @ViewBuilder
    private var background: some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        switch kind {
        case .primary:
            shape
                .fill(LinearGradient(colors: [Theme.accent, Theme.accentDeep],
                                     startPoint: .top, endPoint: .bottom))
                .overlay(shape.strokeBorder(Color.white.opacity(hovering ? 0.28 : 0.16), lineWidth: 0.8))
        case .secondary:
            shape
                .fill(Color.primary.opacity(hovering ? 0.10 : 0.065))
                .overlay(shape.strokeBorder(Theme.separator(scheme), lineWidth: 0.8))
        case .quiet:
            shape
                .fill(Color.primary.opacity(hovering ? 0.07 : 0.0))
        }
    }
}

struct CheckBox: View {
    var isOn: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(isOn ? AnyShapeStyle(LinearGradient(colors: [Theme.accent, Theme.accentDeep],
                                                       startPoint: .top, endPoint: .bottom))
                       : AnyShapeStyle(Color.clear))
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(isOn ? Color.white.opacity(0.25) : Theme.separator(scheme),
                                  lineWidth: isOn ? 0.8 : 1)
            )
            .overlay(
                Image(systemName: "checkmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.white)
                    .opacity(isOn ? 1 : 0)
            )
            .frame(width: 14, height: 14)
    }
}

struct CheckRow: View {
    var title: String
    var subtitle: String?
    @Binding var isOn: Bool

    @Environment(\.colorScheme) private var scheme
    @State private var hovering = false

    var body: some View {
        Button { isOn.toggle() } label: {
            HStack(alignment: .top, spacing: 9) {
                CheckBox(isOn: isOn)
                    .padding(.top, 0.5)
                VStack(alignment: .leading, spacing: 1.5) {
                    Text(title)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Theme.textPrimary(scheme).opacity(0.92))
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.textTertiary(scheme))
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 3)
            .padding(.horizontal, 5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(hovering ? Color.primary.opacity(0.04) : .clear)
                    .padding(.horizontal, -5)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(title)
        .accessibilityValue(isOn ? "On" : "Off")
    }
}

struct SegmentItem<T: Hashable>: Identifiable {
    let title: String
    let value: T
    var id: T { value }
}

struct SegmentedChoice<T: Hashable>: View {
    var items: [SegmentItem<T>]
    @Binding var selection: T

    @Environment(\.colorScheme) private var scheme
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 2) {
            ForEach(items) { item in
                let active = item.value == selection
                Button {
                    withAnimation(.easeOut(duration: 0.14)) { selection = item.value }
                } label: {
                    Text(item.title)
                        .font(.system(size: 11, weight: active ? .semibold : .regular))
                        .foregroundStyle(active ? Theme.textPrimary(scheme) : Theme.textSecondary(scheme))
                        .frame(maxWidth: .infinity)
                        .frame(height: 22)
                        .background {
                            if active {
                                RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                                    .fill(Theme.panelRaised(scheme))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                                            .strokeBorder(Theme.separator(scheme), lineWidth: 0.8)
                                    )
                                    .matchedGeometryEffect(id: "segment", in: namespace)
                            }
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.primary.opacity(0.055))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(Theme.separator(scheme), lineWidth: 0.8)
        )
    }
}

/// Validation / hint line under a field.
struct HintLine: View {
    var text: String
    var isError: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: isError ? "exclamationmark.circle.fill" : "checkmark.circle")
                .font(.system(size: 9.5, weight: .semibold))
            Text(text)
                .font(.system(size: 10.5))
                .lineLimit(2)
        }
        .foregroundStyle(isError ? Theme.offline : Theme.textTertiary(scheme))
        .frame(height: 14, alignment: .leading)
    }
}

