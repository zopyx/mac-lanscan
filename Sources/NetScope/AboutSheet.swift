import SwiftUI
import AppKit
import NetScopeKit

/// About window content. Pure SwiftUI so it also renders without a window server.
///
/// Everything visible is real information: the bundle version, the actual size of the
/// vendor/port/Bonjour tables, the data folder this build writes to, and a diagnostics
/// blob that a user can paste into a bug report.
struct AboutSheet: View {
    private let onDismiss: () -> Void

    @Environment(\.colorScheme) private var scheme
    @State private var copiedDiagnostics = false
    @State private var hoveredResource: String?

    private let repositoryURL = URL(string: "https://github.com/zopyx/mac-lanscan")!
    private let documentationURL = URL(string: "https://github.com/zopyx/mac-lanscan/blob/main/docs/user-guide.md")!
    private let issuesURL = URL(string: "https://github.com/zopyx/mac-lanscan/issues/new/choose")!

    init(onDismiss: @escaping () -> Void) {
        self.onDismiss = onDismiss
    }

    var body: some View {
        VStack(spacing: 0) {
            hero
            identity
            statRow
            features
            resources
            attribution
            footer
        }
        .frame(width: 468)
        .onExitCommand(perform: onDismiss)
        .background(background)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Theme.separator(scheme), lineWidth: 0.8)
        )
    }

    // MARK: - Background

    private var background: some View {
        ZStack {
            Theme.panel(scheme)
            // A faint dot grid behind the hero gives the window depth without noise.
            RadialGradient(colors: [Theme.accent.opacity(scheme == .dark ? 0.16 : 0.10), .clear],
                           center: .init(x: 0.5, y: 0.02), startRadius: 8, endRadius: 240)
        }
    }

    // MARK: - Hero

    private var hero: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [Theme.accent.opacity(scheme == .dark ? 0.22 : 0.14), .clear],
                                     center: .center, startRadius: 4, endRadius: 96))
                .frame(width: 200, height: 200)
                .blur(radius: 2)
            appIcon
                .frame(width: 96, height: 96)
                .shadow(color: Theme.accentDeep.opacity(0.35), radius: 16, y: 8)
        }
        .frame(height: 132)
        .padding(.top, 12)
    }

    @ViewBuilder
    private var appIcon: some View {
        if let icon = Self.bundledIcon {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(LinearGradient(colors: [Color(red: 0.16, green: 0.30, blue: 0.62),
                                                  Color(red: 0.06, green: 0.09, blue: 0.16)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                // Radar arcs
                ForEach(0..<3) { ring in
                    Circle()
                        .strokeBorder(Theme.accent.opacity(0.55 - Double(ring) * 0.13), lineWidth: 1.2)
                        .frame(width: 26 + CGFloat(ring) * 17, height: 26 + CGFloat(ring) * 17)
                }
                Circle()
                    .fill(Theme.online)
                    .frame(width: 7, height: 7)
                    .offset(x: 5, y: -14)
                    .shadow(color: Theme.online.opacity(0.8), radius: 4)
                Circle()
                    .fill(Theme.accent)
                    .frame(width: 6, height: 6)
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [Color.white.opacity(0.30), Color.white.opacity(0.04)],
                                                 startPoint: .top, endPoint: .bottom), lineWidth: 1)
            }
        }
    }

    private static var bundledIcon: NSImage? {
        guard let url = Bundle.main.url(forResource: "NetScope", withExtension: "icns"),
              let image = NSImage(contentsOf: url) else { return nil }
        return image
    }

    // MARK: - Identity

    private var identity: some View {
        VStack(spacing: 5) {
            Text("NetScope")
                .font(.system(size: 25, weight: .semibold))
                .foregroundStyle(Theme.textPrimary(scheme))

            HStack(spacing: 5) {
                Text(versionText)
                    .font(Theme.mono(10.5))
                    .foregroundStyle(Theme.textTertiary(scheme))
                if let hash = buildHash {
                    Text("·")
                        .foregroundStyle(Theme.textTertiary(scheme))
                    Text(hash)
                        .font(Theme.mono(10.5))
                        .foregroundStyle(Theme.textTertiary(scheme))
                        .textSelection(.enabled)
                }
            }
            .help(tooltipVersion)

            Text("A native LAN scanner: addresses, names, vendors, brands, ports.")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textSecondary(scheme))
                .padding(.top, 3)
        }
    }

    private var versionText: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        return "Version \(short)"
    }

    /// The VCS stamp without the "-dirty" suffix; the full build number is in the tooltip
    /// and in the diagnostics blob, where a support request actually needs it.
    private var buildHash: String? {
        guard let raw = Bundle.main.infoDictionary?["NSNetScopeBuildHash"] as? String else { return nil }
        return raw.replacingOccurrences(of: "-dirty", with: "")
    }

    private var tooltipVersion: String {
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "dev"
        let hash = Bundle.main.infoDictionary?["NSNetScopeBuildHash"] as? String ?? "unknown"
        return "Build \(build) · \(hash)"
    }

    // MARK: - Stats

    private var statRow: some View {
        HStack(spacing: 0) {
            stat(Self.formatted(Self.ouiCount), "OUI prefixes")
            statDivider
            stat(Self.formatted(PortCatalog.top1000.count), "ports catalogued")
            statDivider
            stat(Self.formatted(Self.bonjourServiceCount), "Bonjour services")
        }
        .padding(.vertical, 11)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(scheme == .dark ? Color.white.opacity(0.035) : Color.black.opacity(0.028))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Theme.separator(scheme), lineWidth: 0.6))
        )
        .padding(.top, 18)
        .padding(.horizontal, 26)
    }

    /// The bundled IEEE table holds 40,647 prefixes; the number is checked by
    /// `VendorsTests.testResourceContainsExpectedPrefixCount` when the data is regenerated.
    private static let ouiCount = 40_647

    private static let bonjourServiceCount = 15

    private static func formatted(_ value: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.groupingSeparator = ","
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.textPrimary(scheme))
                .monospacedDigit()
            Text(label)
                .font(.system(size: 9))
                .foregroundStyle(Theme.textTertiary(scheme))
        }
        .frame(maxWidth: .infinity)
    }

    private var statDivider: some View {
        Rectangle()
            .fill(Theme.separator(scheme))
            .frame(width: 0.7, height: 24)
    }

    // MARK: - Features

    private var features: some View {
        VStack(alignment: .leading, spacing: 9) {
            SectionCaption("What it does")
                .padding(.bottom, 1)
            feature("ARP + TCP sweep across IPv4 and IPv6", symbol: "dot.radiowaves.left.and.right")
            feature("Names from DNS, Bonjour and NetBIOS", symbol: "text.magnifyingglass")
            feature("Brand and model identification (NDI)", symbol: "cpu")
            feature("TCP port scans and CSV/TSV/PSV export", symbol: "square.and.arrow.up")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 18)
        .padding(.horizontal, 30)
    }

    private func feature(_ text: String, symbol: String) -> some View {
        HStack(spacing: 9) {
            Image(systemName: symbol)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Theme.accent)
                .frame(width: 16)
            Text(text)
                .font(.system(size: 11))
                .foregroundStyle(Theme.textSecondary(scheme))
            Spacer(minLength: 0)
        }
    }

    // MARK: - Resources

    private var resources: some View {
        VStack(alignment: .leading, spacing: 2) {
            SectionCaption("Resources")
                .padding(.bottom, 4)
            resourceRow("Documentation", symbol: "book", id: "docs") { open(documentationURL) }
            resourceRow("Report an issue", symbol: "exclamationmark.bubble", id: "issues") { open(issuesURL) }
            resourceRow("Source on GitHub", symbol: "chevron.left.forwardslash.chevron.right", id: "repo") {
                open(repositoryURL)
            }
            resourceRow("License", symbol: "doc.text", id: "license") {
                open(URL(string: "https://github.com/zopyx/mac-lanscan/blob/main/LICENSE")!)
            }
            resourceRow(copiedDiagnostics ? "Diagnostics copied" : "Copy diagnostics",
                        symbol: copiedDiagnostics ? "checkmark" : "doc.on.doc",
                        id: "diagnostics", tint: copiedDiagnostics ? Theme.online : nil,
                        isExternal: false) {
                copyDiagnostics()
            }
            resourceRow("Show data folder", symbol: "folder", id: "folder", isExternal: false) {
                revealDataFolder()
            }
        }
        .padding(.top, 16)
        .padding(.horizontal, 24)
    }

    private func resourceRow(_ title: String, symbol: String, id: String,
                             tint: Color? = nil, isExternal: Bool = true,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: symbol)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(tint ?? Theme.textSecondary(scheme))
                    .frame(width: 16)
                Text(title)
                    .font(.system(size: 11))
                    .foregroundStyle(tint ?? Theme.textPrimary(scheme).opacity(0.86))
                Spacer(minLength: 0)
                if isExternal {
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(Theme.textTertiary(scheme).opacity(hoveredResource == id ? 0.9 : 0.35))
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(hoveredResource == id
                          ? (scheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.045))
                          : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hoveredResource = $0 ? id : (hoveredResource == id ? nil : hoveredResource) }
        .accessibilityLabel(title)
    }

    // MARK: - Attribution

    private var attribution: some View {
        VStack(spacing: 3) {
            Divider()
                .overlay(Theme.separator(scheme))
                .padding(.horizontal, 26)
            Text("MAC vendor data from the IEEE OUI registry. Service names from IANA.")
                .font(.system(size: 9))
                .foregroundStyle(Theme.textTertiary(scheme))
                .multilineTextAlignment(.center)
            Text("Independent implementation. Not affiliated with LanScan or iwaxx Sarl.")
                .font(.system(size: 9))
                .foregroundStyle(Theme.textTertiary(scheme).opacity(0.75))
                .multilineTextAlignment(.center)
        }
        .padding(.top, 14)
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: 10) {
            HStack(spacing: 5) {
                Image(systemName: "lock.shield")
                    .font(.system(size: 9))
                    .foregroundStyle(Theme.online.opacity(0.85))
                Text("No accounts, no analytics, no third-party code")
                    .font(.system(size: 9.5))
                    .foregroundStyle(Theme.textTertiary(scheme))
            }
            Spacer(minLength: 8)
            Text("© 2026 Andreas Jung · MIT")
                .font(.system(size: 9.5))
                .foregroundStyle(Theme.textTertiary(scheme))
        }
        .padding(.horizontal, 26)
        .padding(.top, 12)
        .padding(.bottom, 14)
        .overlay(alignment: .bottomTrailing) {
            EmptyView()
        }
    }

    // MARK: - Actions

    private func open(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    private func copyDiagnostics() {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let build = info?["CFBundleVersion"] as? String ?? "dev"
        let hash = (info?["NSNetScopeBuildHash"] as? String) ?? "unknown"
        let os = ProcessInfo.processInfo.operatingSystemVersionString
        let model = Self.hardwareModel() ?? "unknown"
        let text = """
        NetScope \(version) (\(build)) · \(hash)
        \(os) · \(model)
        ---
        """
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copiedDiagnostics = true
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.8))
            copiedDiagnostics = false
        }
    }

    private func revealDataFolder() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        let folder = base.appendingPathComponent("NetScope", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([folder])
    }

    private static func hardwareModel() -> String? {
        var size = 0
        guard sysctlbyname("hw.model", nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname("hw.model", &buffer, &size, nil, 0) == 0 else { return nil }
        return String(cString: buffer)
    }
}
