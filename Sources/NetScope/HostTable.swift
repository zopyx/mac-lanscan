import SwiftUI
import AppKit
import NetScopeKit

// MARK: - Column layout

struct HostTableLayout {
    struct Column: Identifiable {
        let option: ColumnOption
        let width: CGFloat
        let isFirst: Bool

        var id: String { option.id }
        var alignment: Alignment { .leading }
    }

    let columns: [Column]

    private static let ideals: [String: CGFloat] = [
        "ipv4": 134, "ipv6Local": 192, "ipv6Global": 170, "mac": 144,
        "hostname": 186, "ping": 78, "vendor": 200, "identification": 175,
        "ports": 140, "lastSeen": 92, "comments": 180, "dns": 170,
        "mdns": 170, "smb": 160, "smbDomain": 130,
    ]

    private static let minimums: [String: CGFloat] = [
        "ipv4": 108, "ipv6Local": 108, "ipv6Global": 118, "mac": 116,
        "hostname": 122, "ping": 58, "vendor": 96, "identification": 100,
        "ports": 96, "lastSeen": 74, "comments": 110, "dns": 110,
        "mdns": 110, "smb": 100, "smbDomain": 80,
    ]

    init(options: [ColumnOption], available: CGFloat) {
        guard !options.isEmpty else {
            self.columns = []
            return
        }

        let minimums = options.map { Self.minimums[$0.id] ?? 70 }
        let minimumTotal = minimums.reduce(0, +)
        let idealWidths = options.enumerated().map { index, option in
            max(Self.ideals[option.id] ?? option.width, minimums[index])
        }
        let idealTotal = idealWidths.reduce(0, +)

        var widths: [CGFloat]
        if available <= 0 {
            widths = idealWidths
        } else if minimumTotal >= available {
            // Not enough room even for the minimums: share the space proportionally.
            widths = minimums.map { $0 * available / minimumTotal }
        } else if available > idealTotal {
            // Widen text columns with the spare room; keep addresses/status at their ideal width.
            let fixed: Set<String> = ["ipv4", "mac", "ping", "lastSeen"]
            let weights = options.map { fixed.contains($0.id) ? 0 : max(1, Self.ideals[$0.id] ?? 100) }
            let weightTotal = weights.reduce(0, +)
            let extra = available - idealTotal
            widths = idealWidths.enumerated().map { index, width in
                guard weightTotal > 0 else { return width + extra / CGFloat(options.count) }
                return width + extra * (weights[index] / weightTotal)
            }
        } else {
            let scale = available / idealTotal
            widths = idealWidths.map { $0 * scale }

            var deficit: CGFloat = 0
            for index in widths.indices where widths[index] < minimums[index] {
                deficit += minimums[index] - widths[index]
                widths[index] = minimums[index]
            }

            if deficit > 0 {
                let headroom = widths.indices.map { max(0, widths[$0] - minimums[$0]) }
                let pool = headroom.reduce(0, +)
                if pool > 0 {
                    let take = min(deficit, pool)
                    for index in widths.indices where headroom[index] > 0 {
                        widths[index] -= take * (headroom[index] / pool)
                    }
                }
            }
        }

        var built: [Column] = []
        for (index, option) in options.enumerated() {
            built.append(Column(option: option, width: max(0, widths[index]), isFirst: index == 0))
        }
        self.columns = built
    }
}

// MARK: - Table

struct HostTable: View {
    @Environment(AppState.self) private var state
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isSnapshotRendering) private var isSnapshot
    @FocusState private var tableFocused: Bool

    var body: some View {
        GeometryReader { proxy in
            let layout = HostTableLayout(options: state.visibleColumns,
                                         available: max(320, proxy.size.width))
            let rows = state.filteredHosts

            VStack(spacing: 0) {
                header(layout)
                Rectangle()
                    .fill(Theme.separator(scheme))
                    .frame(height: 1)
                content(layout, rows: rows)
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            .background(Theme.page(scheme))
        }
        .focusable()
        .focusEffectDisabled()
        .focused($tableFocused)
        .onKeyPress(.return) {
            if let host = state.selectedHost {
                state.openDetails(for: host)
                return .handled
            }
            return .ignored
        }
        .onTapGesture { tableFocused = true }
    }

    // MARK: Header

    private func header(_ layout: HostTableLayout) -> some View {
        HStack(spacing: 0) {
            ForEach(layout.columns) { column in
                Button {
                    state.sort(by: column.id)
                } label: {
                    HStack(spacing: 3) {
                        Text(column.option.title)
                            .font(.system(size: 10.5, weight: .semibold))
                            .kerning(0.15)
                            .lineLimit(1)
                        if state.isSorted(by: column.id) {
                            Image(systemName: state.sortIsAscending(column.id) ? "chevron.up" : "chevron.down")
                                .font(.system(size: 7, weight: .bold))
                                .padding(.top, 0.5)
                        }
                    }
                    .foregroundStyle(state.isSorted(by: column.id)
                                     ? Theme.textPrimary(scheme)
                                     : Theme.textSecondary(scheme).opacity(0.9))
                    .padding(.leading, column.isFirst ? 14 : 10)
                    .padding(.trailing, 6)
                    .frame(width: column.width, alignment: column.alignment)
                    .frame(height: 27)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Sort by \(column.option.title)")
            }
        }
        .frame(height: 27)
        .background(
            ZStack {
                Theme.header(scheme)
                LinearGradient(colors: [Color.white.opacity(scheme == .dark ? 0.018 : 0.5), .clear],
                               startPoint: .top, endPoint: .bottom)
            }
        )
    }

    // MARK: Content

    @ViewBuilder
    private func content(_ layout: HostTableLayout, rows: [NetworkHost]) -> some View {
        ZStack {
            if rows.isEmpty {
                emptyContent()
            } else if isSnapshot {
                VStack(spacing: 0) {
                    rowList(layout, rows: rows)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .clipped()
            } else {
                ScrollView(.vertical) {
                    LazyVStack(spacing: 0) {
                        rowList(layout, rows: rows)
                    }
                    .padding(.bottom, 8)
                }
                .scrollIndicators(.automatic)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func rowList(_ layout: HostTableLayout, rows: [NetworkHost]) -> some View {
        ForEach(Array(rows.enumerated()), id: \.element.id) { index, host in
            HostRow(host: host,
                    layout: layout,
                    isAlternate: index % 2 == 1,
                    isSelected: state.selection.contains(host.id),
                    state: state,
                    onFocus: { tableFocused = true })
                .transition(.opacity)
        }
    }

    @ViewBuilder
    private func emptyContent() -> some View {
        let query = state.searchText.trimmingCharacters(in: .whitespaces)
        if !query.isEmpty {
            NoMatchesView(query: query)
        } else if state.isScanning {
            ScanningPlaceholderView()
        } else if state.hasScanned {
            EmptyState(systemImage: "wifi.slash",
                       title: "No devices found",
                       message: "The scan finished without a reply. Check the selected interface and scan range, then try again.")
                .overlay(alignment: .bottom) {
                    Button("Scan Again") { state.toggleScan() }
                        .buttonStyle(PrimaryButtonStyle())
                        .padding(.bottom, 120)
                }
        } else {
            ReadyEmptyView()
        }
    }
}

// MARK: - Row

private struct HostRow: View {
    let host: NetworkHost
    let layout: HostTableLayout
    let isAlternate: Bool
    let isSelected: Bool
    let state: AppState
    let onFocus: () -> Void

    @Environment(\.colorScheme) private var scheme
    @State private var hovered = false

    var body: some View {
        HStack(spacing: 0) {
            ForEach(layout.columns) { column in
                cell(column)
                    .frame(width: column.width,
                           height: Theme.Metric.rowHeight,
                           alignment: column.alignment)
            }
        }
        .frame(height: Theme.Metric.rowHeight)
        .background(background)
        .overlay(alignment: .leading) {
            if isSelected {
                Rectangle()
                    .fill(Theme.accent)
                    .frame(width: 2)
            }
        }
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .onTapGesture { handleTap() }
        .simultaneousGesture(
            TapGesture(count: 2).onEnded { state.openDetails(for: host) }
        )
        .contextMenu { contextMenu }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(host.displayName), \(host.ipv4 ?? "no address"), \(host.ping.label)")
    }

    private var background: some View {
        ZStack {
            if isAlternate { Theme.rowAlternate(scheme) }
            if hovered && !isSelected { Color.primary.opacity(scheme == .dark ? 0.035 : 0.025) }
            if isSelected { Theme.accent.opacity(scheme == .dark ? 0.17 : 0.13) }
        }
    }

    private func handleTap() {
        onFocus()
        let flags = NSApp.currentEvent?.modifierFlags ?? []
        if flags.contains(.shift) {
            state.select(host, extending: true, toggling: false)
        } else if flags.contains(.command) {
            state.select(host, extending: false, toggling: true)
        } else {
            state.select(host, extending: false, toggling: false)
        }
    }

    // MARK: Cells

    @ViewBuilder
    private func cell(_ column: HostTableLayout.Column) -> some View {
        let leading: CGFloat = column.isFirst ? 14 : 10

        Group {
            switch column.id {
            case "ipv4":
                HStack(spacing: 5) {
                    if host.isSelf {
                        Circle().fill(Theme.accent).frame(width: 4.5, height: 4.5)
                    }
                    Text(host.ipv4 ?? "—")
                        .font(Theme.mono(11.5, weight: .medium))
                        .foregroundStyle(host.ipv4 == nil
                                         ? Theme.textTertiary(scheme)
                                         : (host.isSelf ? Theme.accent : Theme.textPrimary(scheme)))
                        .lineLimit(1)
                }

            case "ipv6Local", "ipv6Global":
                let value = column.id == "ipv6Local" ? host.ipv6LinkLocal : host.ipv6Global
                Text(value ?? "—")
                    .font(Theme.mono(10))
                    .foregroundStyle(value == nil ? Theme.textTertiary(scheme).opacity(0.6)
                                                  : Theme.textSecondary(scheme).opacity(0.92))
                    .lineLimit(1)
                    .truncationMode(.middle)

            case "mac":
                Text(host.mac ?? "—")
                    .font(Theme.mono(10.5))
                    .foregroundStyle(host.mac == nil ? Theme.textTertiary(scheme) : Theme.textSecondary(scheme))
                    .lineLimit(1)

            case "hostname":
                HStack(spacing: 5) {
                    Text(host.displayName.isEmpty ? "—" : host.displayName)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(host.displayName.isEmpty ? Theme.textTertiary(scheme) : Theme.textPrimary(scheme))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if host.name != nil {
                        Image(systemName: "pencil")
                            .font(.system(size: 7.5, weight: .semibold))
                            .foregroundStyle(Theme.accent.opacity(0.8))
                    }
                }

            case "ping":
                HStack(spacing: 5) {
                    StatusDot(state: host.ping, size: 7)
                    if let latency = host.latencyMS, column.width >= 62 {
                        Text(Self.latency(latency))
                            .font(Theme.mono(9.5))
                            .foregroundStyle(Theme.textSecondary(scheme).opacity(0.85))
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                }

            case "vendor":
                Text(host.vendor ?? "—")
                    .font(.system(size: 11.5))
                    .foregroundStyle(host.vendor == nil ? Theme.textTertiary(scheme)
                                                       : Theme.textSecondary(scheme).opacity(0.95))
                    .lineLimit(1)
                    .truncationMode(.tail)

            case "identification":
                Text(host.identificationText.isEmpty ? "—" : host.identificationText)
                    .font(.system(size: 11.5))
                    .foregroundStyle(host.identificationText.isEmpty ? Theme.textTertiary(scheme)
                                                                    : Theme.textSecondary(scheme))
                    .lineLimit(1)
                    .truncationMode(.tail)

            case "ports":
                Text(host.openPorts.isEmpty ? "—" : host.portSummary)
                    .font(Theme.mono(10.5))
                    .foregroundStyle(host.openPorts.isEmpty ? Theme.textTertiary(scheme).opacity(0.7)
                                                           : Theme.textSecondary(scheme))
                    .lineLimit(1)
                    .truncationMode(.tail)

            case "lastSeen":
                Text(host.lastSeen.map(HostRelativeTime.short) ?? "—")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.textSecondary(scheme).opacity(0.9))
                    .lineLimit(1)

            case "comments":
                Text(host.comments ?? "")
                    .font(.system(size: 11))
                    .italic()
                    .foregroundStyle(Theme.textTertiary(scheme))
                    .lineLimit(1)
                    .truncationMode(.tail)

            default:
                Text(host.text(forColumn: column.id))
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textSecondary(scheme))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .padding(.leading, leading)
        .padding(.trailing, 8)
        .clipped()
    }

    private static func latency(_ value: Double) -> String {
        value < 10 ? String(format: "%.1f ms", value) : "\(Int(value.rounded())) ms"
    }

    // MARK: Context menu

    @ViewBuilder
    private var contextMenu: some View {
        Button("Open Details") { state.openDetails(for: host) }
        Divider()
        Button("Copy IPv4") { state.copyToPasteboard(host.ipv4 ?? "") }
            .disabled(host.ipv4 == nil)
        Button("Copy MAC") { state.copyToPasteboard(host.mac ?? "") }
            .disabled(host.mac == nil)
        Button("Copy Name") { state.copyToPasteboard(host.displayName) }
            .disabled(host.displayName.isEmpty)
        Divider()
        Button("Edit Name…") { state.beginEdit(.name, for: host) }
        Button("Add Comment…") { state.beginEdit(.comments, for: host) }
        Divider()
        Menu("Scan Ports") {
            ForEach(HostPortPresetMenu.entries, id: \.title) { entry in
                Button(entry.title) {
                    Task { await state.scanPorts(for: host, preset: entry.preset) }
                }
            }
        }
        .disabled(host.ipv4 == nil || state.isPortScanning)
    }
}

enum HostPortPresetMenu {
    static let entries: [(title: String, preset: PortPreset)] = [
        ("Common ports", .common),
        ("Top 1000 ports", .top1000),
        ("Ports 1 – 1024", .fullRange),
        ("All 65535 ports", .all),
    ]
}

// MARK: - Relative time

enum HostRelativeTime {
    @MainActor
    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "d MMM"
        return formatter
    }()

    @MainActor
    static func short(_ date: Date) -> String {
        let delta = Date().timeIntervalSince(date)
        if delta < 5 { return "now" }
        if delta < 60 { return "\(Int(delta))s" }
        if delta < 3_600 { return "\(Int(delta / 60))m" }
        if delta < 86_400 { return "\(Int(delta / 3_600))h" }
        if delta < 604_800 { return "\(Int(delta / 86_400))d" }
        return dayFormatter.string(from: date)
    }
}

// MARK: - Empty states

private struct ReadyEmptyView: View {
    @Environment(AppState.self) private var state
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [Theme.accent.opacity(0.16), Theme.accent.opacity(0)],
                                         center: .center, startRadius: 2, endRadius: 86))
                    .frame(width: 172, height: 172)
                Circle()
                    .strokeBorder(Theme.accent.opacity(0.18), lineWidth: 1)
                    .frame(width: 116, height: 116)
                Circle()
                    .strokeBorder(Theme.accent.opacity(0.30), lineWidth: 1)
                    .frame(width: 76, height: 76)
                Image(systemName: "dot.radiowaves.left.and.right")
                    .font(.system(size: 28, weight: .light))
                    .foregroundStyle(Theme.accent)
            }
            .frame(height: 190)

            VStack(spacing: 7) {
                Text("Ready to scan")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary(scheme))
                Text("Discover every device on your local network — addresses, MACs,\nvendors, names and open ports. No root access required.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary(scheme))
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
            }
            .padding(.top, 14)

            HStack(spacing: 8) {
                Image(systemName: "network")
                    .font(.system(size: 10))
                Text(state.scanRangeTitle)
                    .font(Theme.mono(10.5))
            }
            .foregroundStyle(Theme.textTertiary(scheme))
            .padding(.top, 10)

            Button {
                state.toggleScan()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "dot.radiowaves.left.and.right")
                    Text("Scan Network")
                    Text("⌘R").font(Theme.mono(9)).opacity(0.6)
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .padding(.top, 18)

            Text("Nothing leaves your network. Results stay on this Mac.")
                .font(.system(size: 10))
                .foregroundStyle(Theme.textTertiary(scheme))
                .padding(.top, 14)

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct ScanningPlaceholderView: View {
    @Environment(AppState.self) private var state
    @Environment(\.colorScheme) private var scheme
    @State private var pulse = false

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            ZStack {
                ForEach(0..<3) { ring in
                    Circle()
                        .strokeBorder(Theme.accent.opacity(0.26 - Double(ring) * 0.07), lineWidth: 1)
                        .frame(width: 96 + CGFloat(ring) * 46, height: 96 + CGFloat(ring) * 46)
                        .scaleEffect(pulse ? 1.04 : 0.96)
                        .opacity(pulse ? 0.55 : 1)
                        .animation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)
                            .delay(Double(ring) * 0.18), value: pulse)
                }
                Circle()
                    .fill(LinearGradient(colors: [Theme.accent, Theme.accentDeep],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(width: 62, height: 62)
                    .overlay(
                        Image(systemName: "dot.radiowaves.left.and.right")
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(.white)
                    )
                    .shadow(color: Theme.accent.opacity(0.4), radius: 14)
            }
            .frame(height: 230)

            VStack(spacing: 6) {
                Text("Scanning your network")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary(scheme))
                Text(state.scanRangeTitle)
                    .font(Theme.mono(11))
                    .foregroundStyle(Theme.textSecondary(scheme))
            }

            ScanProgressRail(progress: state.progress)
                .frame(width: 280)
                .padding(.top, 18)

            Text("\(state.scanCompleted) of \(state.scanTotal) addresses · \(state.hosts.count) devices found · \(state.phase)")
                .font(.system(size: 10.5))
                .foregroundStyle(Theme.textTertiary(scheme))
                .monospacedDigit()
                .padding(.top, 8)

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { pulse = true }
    }
}

private struct NoMatchesView: View {
    @Environment(AppState.self) private var state
    let query: String

    var body: some View {
        VStack(spacing: 12) {
            EmptyState(systemImage: "magnifyingglass",
                       title: "No matching devices",
                       message: "Nothing matches “\(query)”. Try a broader term, or clear the search field.")
            .frame(maxHeight: 220)

            Button("Clear Search") { state.searchText = "" }
                .buttonStyle(PrimaryButtonStyle())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Button styles

private struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var scheme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(height: 30)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(LinearGradient(colors: [Color(red: 0.36, green: 0.65, blue: 1.0), Theme.accentDeep],
                                         startPoint: .top, endPoint: .bottom))
                    .opacity(configuration.isPressed ? 0.82 : 1)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.2), lineWidth: 1)
            )
            .shadow(color: Theme.accent.opacity(0.25), radius: 6, y: 2)
    }
}
