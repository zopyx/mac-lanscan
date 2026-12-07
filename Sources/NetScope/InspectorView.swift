import SwiftUI
import NetScopeKit

/// Right-hand details pane. Takes plain values and closures only — no model type,
/// no environment object — so the window can own all state.
struct InspectorView: View {
    private let host: NetworkHost?
    private let publicInfo: PublicNetworkInfo?
    private let interfaces: [InterfaceInfo]
    private let portPreset: PortPreset
    private let isPortScanning: Bool
    private let onEditName: (String) -> Void
    private let onEditComments: (String) -> Void
    private let onPortScan: (PortPreset) -> Void
    private let onCopy: (String) -> Void

    @Environment(\.colorScheme) private var scheme
    @State private var preset: PortPreset
    @State private var showPresets = false
    @State private var editingName = false
    @State private var nameDraft = ""
    @State private var editingComments = false
    @State private var commentDraft = ""

    init(host: NetworkHost?, publicInfo: PublicNetworkInfo?, interfaces: [InterfaceInfo],
         portPreset: PortPreset, isPortScanning: Bool,
         onEditName: @escaping (String) -> Void, onEditComments: @escaping (String) -> Void,
         onPortScan: @escaping (PortPreset) -> Void, onCopy: @escaping (String) -> Void) {
        self.host = host
        self.publicInfo = publicInfo
        self.interfaces = interfaces
        self.portPreset = portPreset
        self.isPortScanning = isPortScanning
        self.onEditName = onEditName
        self.onEditComments = onEditComments
        self.onPortScan = onPortScan
        self.onCopy = onCopy
        _preset = State(initialValue: portPreset)
    }

    // MARK: Body

    var body: some View {
        VStack(spacing: 0) {
            header
            Hairline()
            if let host {
                ScrollableContent {
                    VStack(alignment: .leading, spacing: 10) {
                        portScanCard(host)
                        identityCard(host)
                        activityCard(host)
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 12)
                    .padding(.bottom, 16)
                }
            } else {
                EmptyState(systemImage: "rectangle.dashed",
                           title: "Nothing to inspect",
                           message: "Addresses, names, ports and notes\nappear here. ⌘⌥I hides this panel.")
                    .padding(.horizontal, 26)
            }
            if let publicInfo {
                PublicNetworkFooter(info: publicInfo, onCopy: onCopy)
            }
        }
        .frame(width: Theme.Metric.inspectorWidth)
        .background(Theme.panel(scheme))
        .overlay(alignment: .leading) {
            Rectangle().fill(Theme.separator(scheme)).frame(width: 1)
        }
        .onChange(of: portPreset) { _, newValue in preset = newValue }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            DeviceGlyph(kind: DeviceKind.resolve(host), size: 46)
            VStack(alignment: .leading, spacing: 4) {
                nameBlock
                subtitle
                if let host {
                    statusPill(for: host)
                        .padding(.top, 3)
                }
            }
            Spacer(minLength: 0)
            if let host {
                EditButton(help: "Edit display name") {
                    nameDraft = host.name ?? ""
                    editingName = true
                }
                .offset(y: 2)
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 16)
        .padding(.bottom, 14)
    }

    @ViewBuilder
    private var nameBlock: some View {
        if editingName {
            GhostField(placeholder: "Add a name…", text: $nameDraft,
                       font: .system(size: 15, weight: .semibold),
                       color: Theme.textPrimary(scheme),
                       placeholderColor: Theme.textTertiary(scheme),
                       focusesOnAppear: true,
                       onSubmit: commitName,
                       onCancel: cancelName)
                .help("Enter to save, esc to cancel")
        } else {
            HStack(spacing: 6) {
                Text(hostName)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(host == nil ? Theme.textSecondary(scheme) : Theme.textPrimary(scheme))
                    .lineLimit(1)
                    .truncationMode(.tail)
                if host?.isSelf == true { PillBadge("THIS MAC", tint: Theme.accent) }
                Spacer(minLength: 0)
            }
        }
    }

    private var hostName: String {
        guard let host else { return "No Selection" }
        return host.displayName.nonEmpty ?? host.ipv4 ?? host.mac ?? "Unknown device"
    }

    @ViewBuilder
    private var subtitle: some View {
        if let host {
            let text = Self.subtitle(for: host)
            if !text.isEmpty {
                Text(text)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textSecondary(scheme))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(text)
            }
        } else {
            Text("Select a device in the list")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textTertiary(scheme))
                .lineLimit(1)
        }
    }

    private func statusPill(for host: NetworkHost) -> some View {
        let tint = Self.statusColor(host.ping)
        return HStack(spacing: 5) {
            StatusDot(state: host.ping, size: 6, showsHalo: false)
            Text(Self.statusLabel(host.ping))
                .font(.system(size: 10, weight: .medium))
            if let latency = host.latencyMS {
                Text("·").font(.system(size: 10)).opacity(0.45)
                Text(Self.latencyText(latency)).font(Theme.mono(10))
                    .opacity(0.9)
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 2.5)
        .background(Capsule().fill(tint.opacity(0.14)))
        .foregroundStyle(tint)
        .help(host.ping.label)
    }

    // MARK: Port scan

    private func portScanCard(_ host: NetworkHost) -> some View {
        PanelCard(padding: 11) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 8) {
                    SectionCaption("Port scan")
                    Spacer(minLength: 0)
                    Text(portsCaption(host))
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textTertiary(scheme))
                }
                HStack(spacing: 8) {
                    Button { showPresets.toggle() } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "point.3.connected.trianglepath.dotted")
                                .font(.system(size: 10, weight: .medium))
                            Text(preset.label)
                                .font(.system(size: 11, weight: .medium))
                                .lineLimit(1)
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 8, weight: .semibold))
                                .opacity(0.55)
                        }
                        .foregroundStyle(Theme.textPrimary(scheme).opacity(0.88))
                        .padding(.horizontal, 9)
                        .frame(maxWidth: .infinity)
                        .frame(height: 26)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Color.primary.opacity(0.055))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(Theme.separator(scheme), lineWidth: 0.8)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .help("Choose which TCP ports to probe")

                    Button { onPortScan(preset) } label: {
                        ZStack {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(LinearGradient(colors: [Theme.accent, Theme.accentDeep],
                                                     startPoint: .top, endPoint: .bottom))
                            if isPortScanning {
                                ArcSpinner(size: 10, tint: .white)
                            } else {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .offset(x: 0.5)
                            }
                        }
                        .frame(width: 26, height: 26)
                        .opacity(isPortScanning ? 0.6 : 1)
                        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(isPortScanning)
                    .help(isPortScanning ? "Scanning ports…" : "Scan \(preset.label.lowercased()) on this device")
                    .accessibilityLabel("Scan ports")
                }

                if !host.openPorts.isEmpty {
                    FlowLayout(spacing: 4, lineSpacing: 4) {
                        ForEach(host.openPorts.sorted(), id: \.self) { port in
                            Button { onCopy(String(port)) } label: {
                                Text(String(port))
                                    .font(Theme.mono(10.5, weight: .medium))
                                    .foregroundStyle(Theme.accent.opacity(0.95))
                                    .padding(.horizontal, 5.5)
                                    .padding(.vertical, 2)
                                    .background(
                                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                                            .fill(Theme.accent.opacity(0.12))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                                            .strokeBorder(Theme.accent.opacity(0.18), lineWidth: 0.6)
                                    )
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help("Copy port \(port)")
                        }
                    }
                    .padding(.top, 1)
                } else if !isPortScanning {
                    Text("No ports scanned yet")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textTertiary(scheme))
                }
            }
        }
        .popover(isPresented: $showPresets, arrowEdge: .bottom) {
            PortPresetMenu(selection: preset) { chosen in
                preset = chosen
                showPresets = false
            }
            .padding(6)
        }
    }

    private func portsCaption(_ host: NetworkHost) -> String {
        if isPortScanning { return "Scanning…" }
        let count = host.openPorts.count
        if count == 0 { return "—" }
        return count == 1 ? "1 open" : "\(count) open"
    }

    // MARK: Cards

    private func identityCard(_ host: NetworkHost) -> some View {
        let rows: [(String, String, Bool)] = [
            ("IPv4", host.ipv4 ?? "", true),
            ("IPv6 local", Self.middleShortened(host.ipv6LinkLocal ?? ""), true),
            ("IPv6 global", Self.middleShortened(host.ipv6Global ?? ""), true),
            ("MAC", host.mac?.uppercased() ?? "", true),
            ("Hostname", host.dnsName ?? "", false),
            ("Vendor", host.vendor ?? "", false),
            ("Identification", Self.compactModel(host.identification ?? ""), false),
            ("DNS name", host.dnsName ?? "", false),
            ("mDNS name", host.mdnsName ?? "", false),
            ("SMB name", host.smbName ?? "", false),
            ("SMB domain", host.smbDomain ?? "", false),
        ]
        return PanelCard(padding: 11) {
            VStack(alignment: .leading, spacing: 0) {
                SectionCaption("Identity")
                    .padding(.horizontal, 2)
                    .padding(.bottom, 5)
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    if index > 0 {
                        Hairline(opacity: 0.55)
                            .padding(.horizontal, 2)
                    }
                    ClickableFieldRow(label: row.0, value: row.1, mono: row.2, emphasized: true, onCopy: onCopy)
                }
            }
        }
    }

    private func activityCard(_ host: NetworkHost) -> some View {
        PanelCard(padding: 11) {
            VStack(alignment: .leading, spacing: 0) {
                SectionCaption("Activity")
                    .padding(.horizontal, 2)
                    .padding(.bottom, 5)
                ClickableFieldRow(label: "Open ports", value: Self.openPortsSummary(host),
                                  mono: true, emphasized: true, onCopy: onCopy)
                Hairline(opacity: 0.55).padding(.horizontal, 2)
                ClickableFieldRow(label: "Last seen", value: host.lastSeenText, emphasized: true, onCopy: onCopy)
                Hairline(opacity: 0.55).padding(.horizontal, 2)
                ClickableFieldRow(label: "Heard via", value: heardVia(host), emphasized: true, onCopy: onCopy)
                Hairline(opacity: 0.55).padding(.horizontal, 2)
                ClickableFieldRow(label: "Latency",
                                  value: host.latencyMS.map(Self.latencyText) ?? "",
                                  mono: true, emphasized: true, onCopy: onCopy)
                Hairline(opacity: 0.55).padding(.horizontal, 2)
                commentsRow(host)
            }
        }
    }

    private func heardVia(_ host: NetworkHost) -> String {
        let via = host.lastHeardVia.label
        guard via != "—" else { return "" }
        if let name = host.interfaceName,
           let iface = interfaces.first(where: { $0.name == name }) {
            return "\(via) · \(iface.displayName)"
        }
        return via
    }

    private func commentsRow(_ host: NetworkHost) -> some View {
        HStack(spacing: 6) {
            Text("Comments")
                .font(Theme.fieldLabel)
                .foregroundStyle(Theme.textSecondary(scheme))
                .frame(width: 108, alignment: .leading)

            if editingComments {
                GhostField(placeholder: "Add a comment…", text: $commentDraft,
                           font: .system(size: 11.5),
                           color: Theme.textPrimary(scheme),
                           placeholderColor: Theme.textTertiary(scheme),
                           focusesOnAppear: true,
                           onSubmit: commitComment,
                           onCancel: cancelComment)
                    .help("Enter to save, esc to cancel")
            } else {
                Button { if let c = host.comments?.nonEmpty { onCopy(c) } } label: {
                    Text(host.comments?.nonEmpty ?? "Add a comment…")
                        .font(.system(size: 11.5))
                        .foregroundStyle(host.comments?.nonEmpty == nil
                                         ? Theme.textTertiary(scheme)
                                         : Theme.textSecondary(scheme))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(host.comments?.nonEmpty == nil ? "Add a comment" : "Click to copy")

                EditButton(help: "Edit comment") {
                    commentDraft = host.comments ?? ""
                    editingComments = true
                }
            }
        }
        .frame(height: Theme.Metric.fieldRowHeight)
    }

    // MARK: Editing

    private func commitName() {
        onEditName(nameDraft.trimmingCharacters(in: .whitespacesAndNewlines))
        editingName = false
    }

    private func cancelName() {
        nameDraft = ""
        editingName = false
    }

    private func commitComment() {
        onEditComments(commentDraft.trimmingCharacters(in: .whitespacesAndNewlines))
        editingComments = false
    }

    private func cancelComment() {
        commentDraft = ""
        editingComments = false
    }

    // MARK: Formatting

    static func subtitle(for host: NetworkHost) -> String {
        let vendor = (host.vendor ?? "").trimmingCharacters(in: .whitespaces)
        let identification = (host.identification ?? "").trimmingCharacters(in: .whitespaces)
        let vendorCore = vendor.split(separator: ",").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? vendor
        if identification.isEmpty { return vendor }
        if vendor.isEmpty { return identification }
        if let firstWord = vendorCore.split(separator: " ").first,
           identification.lowercased().hasPrefix(firstWord.lowercased()) {
            return identification
        }
        return "\(vendorCore) · \(identification)"
    }

    /// Long IPv6 strings are shortened at the colon boundary in the middle.
    static func middleShortened(_ value: String, limit: Int = 23) -> String {
        guard value.count > limit else { return value }
        let keep = limit - 1
        let headCount = keep / 2 + 1
        let head = value.prefix(headCount)
        let tail = value.suffix(keep - headCount)
        return "\(head)…\(tail)"
    }

    /// "Apple TV 4K (3rd generation)" -> "Apple TV 4K"; the full string stays
    /// in the header subtitle and in the copy value.
    static func compactModel(_ value: String) -> String {
        guard let range = value.range(of: " (", options: .backwards),
              value.hasSuffix(")") else { return value }
        let base = String(value[value.startIndex..<range.lowerBound])
        return base.count >= 8 ? base : value
    }

    static func openPortsSummary(_ host: NetworkHost) -> String {
        let ports = host.openPorts.sorted()
        guard !ports.isEmpty else { return "" }
        if ports.count <= 4 {
            return ports.map(String.init).joined(separator: ", ")
        }
        let head = ports.prefix(3).map(String.init).joined(separator: ", ")
        return "\(head) +\(ports.count - 3)"
    }

    static func latencyText(_ ms: Double) -> String {
        if ms < 10 { return String(format: "%.1f ms", ms) }
        return "\(Int(ms.rounded())) ms"
    }

    static func statusLabel(_ state: PingState) -> String {
        switch state {
        case .online: return "Online"
        case .noPing: return "Ping blocked"
        case .offline: return "Offline"
        case .unknown: return "Not checked"
        }
    }

    static func statusColor(_ state: PingState) -> Color {
        switch state {
        case .online: return Theme.online
        case .noPing: return Theme.noPing
        case .offline: return Theme.offline
        case .unknown: return Theme.unknown
        }
    }
}

// MARK: - Rows

/// FieldRow plus a copy-on-click affordance. Values stay selectable; the copy
/// glyph only appears while hovering so the static layout stays quiet.
private struct ClickableFieldRow: View {
    var label: String
    var value: String
    var mono: Bool = false
    var emphasized: Bool = false
    var onCopy: (String) -> Void

    @Environment(\.colorScheme) private var scheme
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 4) {
            FieldRow(label, value: value, isEmphasized: emphasized, mono: mono)
            Image(systemName: "doc.on.doc")
                .font(.system(size: 8.5, weight: .medium))
                .foregroundStyle(Theme.textTertiary(scheme))
                .frame(width: 11)
                .opacity(hovering && !value.isEmpty ? 0.9 : 0)
        }
        .padding(.horizontal, 2)
        .background(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(hovering && !value.isEmpty ? Color.primary.opacity(0.045) : .clear)
                .padding(.horizontal, -2)
        )
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { if !value.isEmpty { onCopy(value) } }
        .help(copyHelp)
    }

    private var copyHelp: String {
        if value.isEmpty { return "" }
        return "Click to copy"
    }
}

// MARK: - Edit affordance

private struct EditButton: View {
    var help: String
    var action: () -> Void

    @Environment(\.colorScheme) private var scheme
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "pencil")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(hovering ? Theme.textPrimary(scheme).opacity(0.85)
                                          : Theme.textTertiary(scheme).opacity(1.5))
                .frame(width: 18, height: 18)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(hovering ? Color.primary.opacity(0.08) : .clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

// MARK: - Preset list

private struct PortPresetMenu: View {
    var selection: PortPreset
    var onPick: (PortPreset) -> Void

    @Environment(\.colorScheme) private var scheme

    private var items: [(PortPreset, String, String)] {
        [(.common, "Common ports", "22 · 80 · 443 · 445 · 548 · 631 · 7000"),
         (.top1000, "Top 1000", "The 1000 most common TCP ports"),
         (.fullRange, "1 – 1024", "Registered system ports"),
         (.all, "All 65535", "Every port — slow over Wi-Fi")]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(items, id: \.0) { item in
                let active = item.0.label == selection.label
                Button { onPick(item.0) } label: {
                    HStack(alignment: .top, spacing: 7) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(Theme.accent)
                            .frame(width: 10)
                            .opacity(active ? 1 : 0)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.1)
                                .font(.system(size: 11.5, weight: active ? .semibold : .regular))
                                .foregroundStyle(Theme.textPrimary(scheme))
                            Text(item.2)
                                .font(.system(size: 9.5))
                                .foregroundStyle(Theme.textTertiary(scheme))
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .frame(width: 214, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Theme.panelRaised(scheme))
    }
}

// MARK: - Public network footer

private struct PublicNetworkFooter: View {
    var info: PublicNetworkInfo
    var onCopy: (String) -> Void

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Hairline()
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    SectionCaption("Public network")
                    Spacer(minLength: 0)
                    if let code = info.countryCode?.nonEmpty ?? info.country?.nonEmpty {
                        Text(code.uppercased())
                            .font(.system(size: 9, weight: .semibold))
                            .kerning(0.4)
                            .foregroundStyle(Theme.textTertiary(scheme))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(Color.primary.opacity(0.06)))
                            .padding(.trailing, 4)
                    }
                }
                .padding(.bottom, 2)
                if let isp = info.isp?.nonEmpty ?? info.organization?.nonEmpty {
                    miniRow("ISP", isp)
                }
                if let ipv4 = info.ipv4?.nonEmpty {
                    miniRow("IPv4", ipv4, mono: true)
                }
                if let ipv6 = info.ipv6?.nonEmpty {
                    miniRow("IPv6", InspectorView.middleShortened(ipv6, limit: 30), mono: true)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 11)
        }
        .background(Theme.panelRaised(scheme).opacity(0.55))
    }

    private func miniRow(_ label: String, _ value: String, mono: Bool = false) -> some View {
        Button { onCopy(value) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(label)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(Theme.textTertiary(scheme))
                    .frame(width: 30, alignment: .leading)
                Text(value)
                    .font(mono ? Theme.mono(10) : .system(size: 10.5))
                    .foregroundStyle(Theme.textSecondary(scheme))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Click to copy")
    }
}

// MARK: - Helpers

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
