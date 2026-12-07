import SwiftUI
import AppKit
import NetScopeKit

@main
struct NetScopeApp: App {
    @State private var state: AppState

    init() {
        let arguments = CommandLine.arguments
        func value(after flag: String) -> String? {
            guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
            return arguments[index + 1]
        }

        // These exit the process before SwiftUI ever creates a window.
        if let path = value(after: "--snapshot") {
            SnapshotRunner.run(path: path, scheme: .dark, variant: .ready)
        }
        if let path = value(after: "--snapshot-light") {
            SnapshotRunner.run(path: path, scheme: .light, variant: .ready)
        }
        if let path = value(after: "--snapshot-empty") {
            SnapshotRunner.run(path: path, scheme: .dark, variant: .empty)
        }
        if let path = value(after: "--snapshot-scanning") {
            SnapshotRunner.run(path: path, scheme: .dark, variant: .scanning)
        }
        if let path = value(after: "--snapshot-about") {
            SnapshotRunner.runAbout(path: path, scheme: .dark)
        }
        if let path = value(after: "--snapshot-about-light") {
            SnapshotRunner.runAbout(path: path, scheme: .light)
        }
        if let path = value(after: "--snapshot-live") {
            SnapshotRunner.runLive(path: path, scheme: .dark)
        }
        if let path = value(after: "--snapshot-live-light") {
            SnapshotRunner.runLive(path: path, scheme: .light)
        }
        if arguments.contains("--dump-live") {
            LiveDump.run()
        }
        if arguments.contains("--self-test") {
            SelfTest.run()
        }

        _state = State(initialValue: AppState(service: Self.makeService(forceDemo: arguments.contains("--demo"))))
    }

    /// INTEGRATION: return the live `ScanServicing` implementation by default; `--demo`
    /// always selects the fixture stream.
    private static func makeService(forceDemo: Bool) -> any ScanServicing {
        if forceDemo || ProcessInfo.processInfo.environment["NETSCOPE_DEMO"] == "1" {
            return DemoService.shared
        }
        return LiveScanService()
    }

    var body: some Scene {
        Window("NetScope", id: "main") {
            ContentView()
                .environment(state)
                .frame(minWidth: 1180, minHeight: 720)
                .background(WindowConfigurator())
        }
        .defaultSize(width: 1440, height: 900)
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .commands { MenuCommands(state: state) }
    }
}

// MARK: - Window chrome

/// Makes the titlebar fully transparent so the custom toolbar reads as part of the window,
/// while the traffic lights stay in their standard position above it.
private struct WindowConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { ProbeView() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class ProbeView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.titlebarSeparatorStyle = .none
            window.styleMask.insert(.fullSizeContentView)
            window.minSize = NSSize(width: 1180, height: 720)
            applyBackground()
        }

        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            applyBackground()
        }

        private func applyBackground() {
            guard let window else { return }
            let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            window.backgroundColor = isDark
                ? NSColor(red: 0.055, green: 0.067, blue: 0.082, alpha: 1)
                : NSColor(calibratedRed: 0.965, green: 0.972, blue: 0.980, alpha: 1)
        }
    }
}

// MARK: - Snapshot rendering (runs without a window)

/// ImageRenderer cannot rasterise AppKit-backed controls (`TextField`, `Menu`, `ScrollView`,
/// `NSViewRepresentable`). Snapshot mode swaps those for their static, visually identical
/// counterparts; the interactive app never sets this flag.
struct SnapshotRenderingKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var isSnapshotRendering: Bool {
        get { self[SnapshotRenderingKey.self] }
        set { self[SnapshotRenderingKey.self] = newValue }
    }
}

@MainActor
enum SnapshotRunner {
    enum Variant { case ready, empty, scanning }

    static func run(path: String, scheme: ColorScheme, variant: Variant) -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)

        let state = AppState(service: DemoService.shared)
        state.columns = ColumnOption.defaults
        state.inspectorVisible = true
        let environment = ProcessInfo.processInfo.environment
        if let query = environment["NETSCOPE_SNAPSHOT_SEARCH"], !query.isEmpty {
            state.searchText = query
        }
        if environment["NETSCOPE_SNAPSHOT_NO_INSPECTOR"] == "1" {
            state.inspectorVisible = false
        }
        switch variant {
        case .ready:
            state.loadDemoData()
        case .scanning:
            let count = Int(environment["NETSCOPE_SNAPSHOT_HOSTCOUNT"] ?? "") ?? 13
            state.loadDemoData(hostCount: count, scanning: true)
        case .empty:
            state.hasScanned = false
            state.phase = "Ready"
            state.interfaces = DemoService.sampleInterfaces
            state.publicInfo = DemoService.samplePublicInfo
        }

        if !state.searchText.isEmpty {
            state.selection = []
        }

        let size: CGSize = {
            if let raw = environment["NETSCOPE_SNAPSHOT_SIZE"] {
                let parts = raw.lowercased().split(separator: "x").compactMap { Double($0) }
                if parts.count == 2 { return CGSize(width: parts[0], height: parts[1]) }
            }
            return CGSize(width: 1440, height: 900)
        }()
        if environment["NETSCOPE_SNAPSHOT_ALL_COLUMNS"] == "1" {
            state.columns = ColumnOption.defaults.map {
                ColumnOption(id: $0.id, title: $0.title, width: $0.width, isVisible: true)
            }
        }
        let content = ContentView()
            .environment(state)
            .environment(\.colorScheme, scheme)
            .environment(\.isSnapshotRendering, true)
            .frame(width: size.width, height: size.height)

        let renderer = ImageRenderer(content: content)
        renderer.scale = 2
        renderer.isOpaque = true
        renderer.proposedSize = ProposedViewSize(size)

        guard let image = renderer.cgImage else {
            FileHandle.standardError.write(Data("snapshot: ImageRenderer produced no image\n".utf8))
            exit(1)
        }

        let representation = NSBitmapImageRep(cgImage: image)
        representation.size = size
        guard let png = representation.representation(using: .png, properties: [:]) else {
            FileHandle.standardError.write(Data("snapshot: PNG encoding failed\n".utf8))
            exit(1)
        }
        do {
            try png.write(to: URL(fileURLWithPath: path))
        } catch {
            FileHandle.standardError.write(Data("snapshot: \(error.localizedDescription)\n".utf8))
            exit(1)
        }
        print("snapshot \(Int(size.width))x\(Int(size.height)) @2x → \(path)")
        exit(0)
    }
}

// MARK: - Headless self test

@MainActor
extension SnapshotRunner {
    /// Renders the About window on its own, using the icon inside the app bundle.
    static func runAbout(path: String, scheme: ColorScheme) -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)

        let size = CGSize(width: 468, height: 706)
        let content = ZStack {
            Rectangle().fill(Theme.page(scheme))
            AboutSheet(onDismiss: {})
                .padding(18)
        }
        .environment(\.colorScheme, scheme)
        .environment(\.isSnapshotRendering, true)
        .frame(width: size.width, height: size.height)

        let renderer = ImageRenderer(content: content)
        renderer.scale = 2
        renderer.isOpaque = true
        renderer.proposedSize = ProposedViewSize(size)
        guard let image = renderer.cgImage else {
            FileHandle.standardError.write(Data("snapshot-about: no image\n".utf8))
            exit(1)
        }
        let rep = NSBitmapImageRep(cgImage: image)
        rep.size = size
        guard let data = rep.representation(using: .png, properties: [:]) else { exit(1) }
        try? data.write(to: URL(fileURLWithPath: path))
        print("snapshot-about → \(path)")
        _ = app
        exit(0)
    }

    /// Runs a real scan of the local subnet, then renders the window with the result.
    /// Used to verify discovery end to end without screen recording permission.
    static func runLive(path: String, scheme: ColorScheme) -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)

        let state = AppState(service: LiveScanService())
        state.columns = ColumnOption.defaults
        state.inspectorVisible = true

        Task { @MainActor in
            await state.bootstrap()
            await state.startScan()
        }

        let deadline = Date().addingTimeInterval(75)
        while Date() < deadline {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.1))
            if state.hasScanned, !state.isScanning, !state.hosts.isEmpty { break }
        }
        // let the last host events and phase text settle
        let settle = Date().addingTimeInterval(0.6)
        while Date() < settle {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        }
        if let first = state.hosts.first(where: { !$0.isSelf }) ?? state.hosts.first {
            state.selection = [first.id]
        }

        let size: CGSize = {
            if let raw = ProcessInfo.processInfo.environment["NETSCOPE_SNAPSHOT_SIZE"] {
                let parts = raw.lowercased().split(separator: "x").compactMap { Double($0) }
                if parts.count == 2 { return CGSize(width: parts[0], height: parts[1]) }
            }
            return CGSize(width: 1440, height: 900)
        }()
        let content = ContentView()
            .environment(state)
            .environment(\.colorScheme, scheme)
            .environment(\.isSnapshotRendering, true)
            .frame(width: size.width, height: size.height)
        let renderer = ImageRenderer(content: content)
        renderer.scale = 2
        renderer.isOpaque = true
        renderer.proposedSize = ProposedViewSize(size)
        guard let image = renderer.cgImage else {
            FileHandle.standardError.write(Data("snapshot-live: no image\n".utf8))
            exit(1)
        }
        let rep = NSBitmapImageRep(cgImage: image)
        rep.size = size
        guard let data = rep.representation(using: .png, properties: [:]) else { exit(1) }
        try? data.write(to: URL(fileURLWithPath: path))
        print("snapshot-live \(size.width)x\(size.height) @2x, \(state.hosts.count) hosts → \(path)")
        _ = app
        exit(0)
    }
}

/// Prints one line per discovered host, including every address, for diagnosing
/// why a row appears. Not shown in the UI.
@MainActor
enum LiveDump {
    static func run() -> Never {
        let state = AppState(service: LiveScanService())
        Task { @MainActor in
            await state.bootstrap()
            await state.startScan()
        }
        let deadline = Date().addingTimeInterval(75)
        while Date() < deadline {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.1))
            if state.hasScanned, !state.isScanning, !state.hosts.isEmpty { break }
        }
        print("id | ipv4 | ipv6ll | ipv6global | mac | name | ping | heardVia | self")
        for host in state.hosts.sorted(by: { ($0.ipv4 ?? $0.ipv6Global ?? "") < ($1.ipv4 ?? $1.ipv6Global ?? "") }) {
            print([host.id,
                   host.ipv4 ?? "-",
                   host.ipv6LinkLocal ?? "-",
                   host.ipv6Global ?? "-",
                   host.mac ?? "-",
                   host.displayName.isEmpty ? "-" : host.displayName,
                   host.ping.rawValue,
                   host.lastHeardVia.rawValue,
                   host.isSelf ? "yes" : "no"].joined(separator: " | "))
        }
        exit(0)
    }
}

@MainActor
enum SelfTest {
    static func run() -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)

        Task { @MainActor in
            let started = Date()
            let state = AppState(service: DemoService.shared)
            state.columns = ColumnOption.defaults
            state.configuration.startAddress = "192.168.0.1"
            state.configuration.endAddress = "192.168.0.254"

            await state.bootstrap()
            print("interfaces=\(state.interfaces.count) publicInfo=\(state.publicInfo?.ipv4 ?? "nil")")

            await state.startScan()
            print("scan: hosts=\(state.hosts.count) online=\(state.onlineCount) phase=\(state.phase) "
                  + "elapsed=\(String(format: "%.2f", Date().timeIntervalSince(started)))s")
            assert(state.hosts.count == DemoService.sampleHosts.count, "demo host count")

            state.searchText = "apple -tv"
            let filtered = state.filteredHosts
            print("search 'apple -tv': matches=\(filtered.count) names=\(filtered.map(\.displayName).joined(separator: ", "))")
            assert(filtered.allSatisfy { $0.displayName.lowercased() != "apple tv 4k" })
            assert(state.matches(DemoService.sampleHosts[0], query: "\"AVM Audiovisuelles\""))
            assert(!state.matches(DemoService.sampleHosts[0], query: "\"Audiovisuelles Marketing\" -avm"))

            state.sort(by: "hostname")
            let names = state.filteredHosts.map(\.displayName)
            print("sorted by hostname: first=\(names.first ?? "—") last=\(names.last ?? "—")")

            state.searchText = ""
            state.sort(by: "ipv4")
            let csv = state.delimitedData(.csv)
            let url = URL(fileURLWithPath: "/tmp/netscope-selftest.csv")
            do {
                try csv.write(to: url, atomically: true, encoding: .utf8)
                let lines = csv.split(separator: "\n").count
                print("csv: \(lines) lines, \(csv.utf8.count) bytes → \(url.path)")
            } catch {
                print("csv FAILED: \(error)")
                exit(2)
            }

            state.toggleColumn("vendor")
            assert(!state.visibleColumns.contains { $0.id == "vendor" })
            state.toggleColumn("vendor")
            assert(state.visibleColumns.contains { $0.id == "vendor" })
            print("columns: \(state.visibleColumns.map(\.id).joined(separator: ","))")

            state.selection = [DemoService.sampleHosts[0].id]
            state.updateName("Gateway", for: DemoService.sampleHosts[0].id)
            print("edit: name=\(state.selectedHost?.displayName ?? "nil")")

            // Column geometry: reorder, clamp on resize, reset to default.
            let originalColumns = state.columns
            let originalWidths = state.columnWidths
            let originalOrder = originalColumns.map(\.id)

            state.moveColumn("vendor", toIndex: 1)
            print("columns: vendor moved to index 1 → \(state.columns.prefix(3).map(\.id).joined(separator: ","))")
            assert(state.columns[1].id == "vendor", "drag-reorder must move the column")
            assert(Set(state.columns.map(\.id)) == Set(originalOrder), "reorder must not lose or duplicate columns")

            state.setColumnWidth("ipv4", 40)
            let clamped = state.width(for: "ipv4")
            print("width: requested 40 → clamped \(Int(clamped)) (minimum \(Int(HostTableLayout.minimumWidth(for: "ipv4"))))")
            assert(clamped >= HostTableLayout.minimumWidth(for: "ipv4"), "resize must respect the minimum")

            state.setColumnWidth("ipv4", 300)
            assert(state.width(for: "ipv4") == 300, "resize must apply a valid width")

            state.resetColumnWidth("ipv4")
            print("width: reset → \(Int(state.width(for: "ipv4")))")
            assert(state.width(for: "ipv4") == HostTableLayout.defaultWidth(for: "ipv4"))

            // Every address column must be wide enough for its longest possible value.
            for id in ["ipv4", "ipv6Local", "ipv6Global", "mac"] {
                let width = state.width(for: id)
                assert(width >= HostTableLayout.minimumWidth(for: id), "\(id) below its readable width")
            }

            state.columns = originalColumns
            state.columnWidths = originalWidths
            state.persistLayout()

            print("SELF-TEST OK")
            exit(0)
        }

        RunLoop.main.run()
        exit(0)
    }
}
