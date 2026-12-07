import SwiftUI
import AppKit
import NetScopeKit

// MARK: - Toolbar

struct ToolbarBar: View {
    @Environment(AppState.self) private var state
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 10) {
                ScanSplitButton()
                ToolbarSeparator()
                HStack(spacing: 1) {
                    ToolbarActionButton("Edit Hostname", systemImage: "pencil",
                                        isEnabled: state.selectedHost != nil && !state.isScanning) {
                        state.beginEditSelection(.name)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .help("Rename the selected device")

                    ToolbarActionButton("Clear Results", systemImage: "trash",
                                        isEnabled: !state.hosts.isEmpty && !state.isScanning) {
                        state.clearResults()
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .help("Remove every result from the table")

                    ToolbarActionButton("Config", systemImage: "gearshape") {
                        state.configSheetVisible = true
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .help("Scan range, interface and port options")
                }
            }
            .padding(.leading, 92)

            Spacer(minLength: 10)

            ToolbarCenterBlock()
                .frame(minWidth: 140, idealWidth: 320, maxWidth: 340)

            Spacer(minLength: 10)

            HStack(spacing: 8) {
                SearchField()
                ColumnsMenuButton()
                DetailsToggleButton()
                ExportMenuButton()
            }
            .padding(.trailing, 14)
        }
        .frame(height: Theme.Metric.toolbarHeight)
        .frame(maxWidth: .infinity)
        .background(ToolbarBackground())
    }
}

// MARK: Background

private struct ToolbarBackground: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isSnapshotRendering) private var isSnapshot

    var body: some View {
        ZStack {
            LinearGradient(colors: [Theme.header(scheme),
                                    Theme.header(scheme).opacity(0.94)],
                           startPoint: .top, endPoint: .bottom)
            LinearGradient(colors: [Color.white.opacity(scheme == .dark ? 0.045 : 0.55),
                                    Color.clear],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 1, alignment: .top)
                .frame(maxHeight: .infinity, alignment: .top)
            if !isSnapshot { WindowDragArea() }
            if isSnapshot { SnapshotTrafficLights() }
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.separator(scheme)).frame(height: 1)
        }
    }
}

/// Preview of the macOS window buttons for offscreen renders only. In the real window the
/// system draws these on top of the toolbar at exactly this position.
private struct SnapshotTrafficLights: View {
    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(Color(red: 1.00, green: 0.37, blue: 0.34))
                .frame(width: 12, height: 12)
                .overlay(Circle().strokeBorder(Color.black.opacity(0.14), lineWidth: 0.5))
            Circle().fill(Color(red: 0.99, green: 0.74, blue: 0.18))
                .frame(width: 12, height: 12)
                .overlay(Circle().strokeBorder(Color.black.opacity(0.12), lineWidth: 0.5))
            Circle().fill(Color(red: 0.24, green: 0.75, blue: 0.30))
                .frame(width: 12, height: 12)
                .overlay(Circle().strokeBorder(Color.black.opacity(0.12), lineWidth: 0.5))
        }
        .padding(.leading, 20)
        .padding(.top, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
    }
}

/// Invisible strip that lets the user drag the hidden-titlebar window from the toolbar.
private struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class DragView: NSView {
        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }
        override func hitTest(_ point: NSPoint) -> NSView? {
            // Let controls above us win; only empty toolbar space starts a window drag.
            super.hitTest(point) == self ? self : nil
        }
    }
}

// MARK: Scan button

private struct ScanSplitButton: View {
    @Environment(AppState.self) private var state
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isSnapshotRendering) private var isSnapshot
    @State private var hovering = false

    private var isScanning: Bool { state.isScanning }

    private var gradient: LinearGradient {
        if isScanning {
            return LinearGradient(colors: [Color(red: 0.84, green: 0.31, blue: 0.32),
                                           Color(red: 0.66, green: 0.17, blue: 0.20)],
                                  startPoint: .top, endPoint: .bottom)
        }
        return LinearGradient(colors: [Color(red: 0.36, green: 0.65, blue: 1.0),
                                       Theme.accentDeep],
                              startPoint: .top, endPoint: .bottom)
    }

    var body: some View {
        HStack(spacing: 0) {
            Button {
                state.toggleScan()
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: isScanning ? "stop.fill" : "dot.radiowaves.left.and.right")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(width: 18)
                    Text(isScanning ? "Stop" : "Scan")
                        .font(.system(size: 12, weight: .semibold))
                        .kerning(0.2)
                }
                .foregroundStyle(.white)
                .frame(height: 38)
                .padding(.leading, 13)
                .padding(.trailing, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(isScanning ? "Stop the running scan" : "Scan the local network (⌘R)")

            Rectangle()
                .fill(Color.white.opacity(0.24))
                .frame(width: 1, height: 20)

            if isSnapshot {
                chevron
            } else {
                Menu {
                    Button("Rescan") { state.restartScan() }
                    Button("Scan range…") { state.configSheetVisible = true }
                    Divider()
                    Button("Stop") { Task { await state.stopScan() } }
                        .disabled(!state.isScanning)
                } label: {
                    chevron
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Scan options")
            }
        }
        .frame(height: 38)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(gradient)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Color.white.opacity(hovering ? 0.34 : 0.22), lineWidth: 1)
        )
        .shadow(color: (isScanning ? Theme.offline : Theme.accent).opacity(0.28), radius: 7, y: 2)
        .onHover { hovering = $0 }
        .accessibilityLabel(isScanning ? "Stop scan" : "Start scan")
    }

    private var chevron: some View {
        Image(systemName: "chevron.down")
            .font(.system(size: 8.5, weight: .bold))
            .foregroundStyle(.white.opacity(0.9))
            .frame(width: 24, height: 38)
            .contentShape(Rectangle())
    }
}

private struct ToolbarSeparator: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Rectangle()
            .fill(Theme.separator(scheme))
            .frame(width: 1, height: 28)
    }
}

// MARK: Center block

private struct ToolbarCenterBlock: View {
    @Environment(AppState.self) private var state
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 4) {
            Text(state.scanRangeTitle)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(Theme.textPrimary(scheme).opacity(0.88))
                .lineLimit(1)
                .truncationMode(.tail)

            ScanProgressRail(progress: state.progress)
                .frame(maxWidth: 300)
                .opacity(state.isScanning ? 1 : 0)
                .animation(.easeInOut(duration: 0.2), value: state.isScanning)

            Text(state.toolbarStatusText)
                .font(.system(size: 10, weight: .regular))
                .foregroundStyle(Theme.textSecondary(scheme))
                .monospacedDigit()
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .padding(.horizontal, 4)
    }
}

// MARK: Search

private struct SearchField: View {
    @Environment(AppState.self) private var state
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isSnapshotRendering) private var isSnapshot
    @FocusState private var isFocused: Bool

    var body: some View {
        @Bindable var state = state

        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(isFocused ? Theme.accent : Theme.textTertiary(scheme))

            if isSnapshot {
                Text(state.searchText.isEmpty ? "Search hosts" : state.searchText)
                    .font(.system(size: 11.5))
                    .foregroundStyle(state.searchText.isEmpty
                                     ? Theme.textTertiary(scheme)
                                     : Theme.textPrimary(scheme))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                TextField("Search hosts", text: $state.searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textPrimary(scheme))
                    .focused($isFocused)
                    .onSubmit { isFocused = true }
                    .onExitCommand {
                        if !state.searchText.isEmpty {
                            state.searchText = ""
                        } else {
                            isFocused = false
                        }
                    }
            }

            if !state.searchText.isEmpty {
                Button {
                    state.searchText = ""
                    isFocused = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textTertiary(scheme))
                }
                .buttonStyle(.plain)
                .help("Clear search")
            } else if !isFocused {
                Text("⌘F")
                    .font(Theme.mono(9, weight: .medium))
                    .foregroundStyle(Theme.textTertiary(scheme).opacity(0.8))
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1.5)
                    .background(
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(Color.primary.opacity(0.06))
                    )
            }
        }
        .padding(.horizontal, 10)
        .frame(minWidth: 150, idealWidth: 200, maxWidth: 200)
        .frame(height: 28)
        .background(
            Capsule().fill(Color.primary.opacity(scheme == .dark ? 0.055 : 0.045))
        )
        .overlay(
            Capsule().strokeBorder(isFocused ? Theme.accent.opacity(0.65) : Theme.separator(scheme),
                                   lineWidth: 1)
        )
        .overlay(
            Capsule().strokeBorder(Theme.accent.opacity(isFocused ? 0.18 : 0), lineWidth: 3)
                .padding(-1.5)
        )
        .onChange(of: state.focusSearchToken) { _, _ in isFocused = true }
        .help("Filter hosts by address, name, vendor, MAC or comment")
        .accessibilityLabel("Search hosts")
    }
}

// MARK: Chrome buttons

private struct ChromeLabel: View {
    var systemImage: String
    var title: String
    var isActive: Bool = false
    var showsChevron: Bool = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: systemImage)
                .font(.system(size: 11.5, weight: .medium))
                .frame(width: 14)
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .lineLimit(1)
            if showsChevron {
                Image(systemName: "chevron.down")
                    .font(.system(size: 7.5, weight: .bold))
                    .opacity(0.55)
                    .padding(.leading, 1)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .foregroundStyle(isActive ? Theme.accent : Theme.textPrimary(scheme).opacity(0.82))
        .padding(.horizontal, 9)
        .frame(height: 28)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isActive ? Theme.accent.opacity(0.13) : Color.primary.opacity(0.045))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(isActive ? Theme.accent.opacity(0.38) : Theme.separator(scheme),
                              lineWidth: 0.8)
        )
        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}

private struct ColumnsMenuButton: View {
    @Environment(AppState.self) private var state
    @Environment(\.isSnapshotRendering) private var isSnapshot

    var body: some View {
        if isSnapshot {
            ChromeLabel(systemImage: "rectangle.split.3x1", title: "Columns", showsChevron: true)
        } else {
            Menu {
                ForEach(state.columns) { column in
                    Toggle(column.title, isOn: Binding(
                        get: { column.isVisible },
                        set: { state.setColumnVisible(column.id, $0) }
                    ))
                }
                Divider()
                Button("Reset Columns") { state.resetColumns() }
            } label: {
                ChromeLabel(systemImage: "rectangle.split.3x1", title: "Columns", showsChevron: true)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Show or hide table columns")
        }
    }
}

private struct ExportMenuButton: View {
    @Environment(AppState.self) var state
    @Environment(\.isSnapshotRendering) private var isSnapshot

    var body: some View {
        if isSnapshot {
            ChromeLabel(systemImage: "square.and.arrow.up", title: "Export", showsChevron: true)
                .opacity(state.filteredHosts.isEmpty ? 0.5 : 1)
        } else {
            Menu {
                ForEach(HostExportFormat.allCases) { format in
                    Button("Export \(format.label)…") { state.export(format: format) }
                }
            } label: {
                ChromeLabel(systemImage: "square.and.arrow.up", title: "Export", showsChevron: true)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .disabled(state.filteredHosts.isEmpty)
            .help("Export the visible columns")
        }
    }
}

private struct DetailsToggleButton: View {
    @Environment(AppState.self) private var state

    var body: some View {
        Button {
            state.toggleInspector()
        } label: {
            ChromeLabel(systemImage: "sidebar.right", title: "Details", isActive: state.inspectorVisible)
        }
        .buttonStyle(.plain)
        .help(state.inspectorVisible ? "Hide the details pane (⌘⌥I)" : "Show the details pane (⌘⌥I)")
    }
}
