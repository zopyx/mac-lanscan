import SwiftUI
import AppKit

struct MenuCommands: Commands {
    let state: AppState

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Scan") { state.restartScan() }
                .keyboardShortcut("r", modifiers: .command)
            Button("Scan Range…") { state.configSheetVisible = true }
                .keyboardShortcut(",", modifiers: .command)
            Button("Save Current Range…") {
                state.saveRange(named: state.configuration.rangeDescription)
            }
        }

        CommandGroup(replacing: .importExport) {
            Button("Export CSV…") { state.export(format: .csv) }
                .keyboardShortcut("e", modifiers: .command)
            Menu("Export As") {
                ForEach(HostExportFormat.allCases) { format in
                    Button("\(format.label)…") { state.export(format: format) }
                }
            }
        }

        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Find") { state.focusSearch() }
                .keyboardShortcut("f", modifiers: .command)
            // ⌘C copies the selected host's address when the table has focus; the shortcut is
            // handled by HostKeyMonitor so it does not shadow copy inside text fields.
            Button("Copy IPv4 Address") { state.copySelectedIP() }
                .disabled(state.selectedHost == nil)
        }

        CommandGroup(replacing: .appInfo) {
            Button("About NetScope") { state.aboutVisible = true }
        }

        CommandGroup(after: .sidebar) {
            Button(state.inspectorVisible ? "Hide Details" : "Show Details") {
                state.toggleInspector()
            }
            .keyboardShortcut("i", modifiers: [.command, .option])

            Menu("Columns") {
                ForEach(state.columns) { column in
                    Toggle(column.title, isOn: Binding(
                        get: { column.isVisible },
                        set: { state.setColumnVisible(column.id, $0) }
                    ))
                }
                Divider()
                Button("Customize Columns…") { state.columnsSheetVisible = true }
                Button("Reset Columns") { state.resetColumns() }
                Button("Reset Column Widths") {
                    for column in state.columns { state.resetColumnWidth(column.id) }
                }
            }
        }

        CommandMenu("Scan") {
            Button(state.isScanning ? "Stop Scan" : "Start Scan") { state.toggleScan() }
                .keyboardShortcut(.return, modifiers: .command)
            Divider()
            Button("Rescan") {
                state.restartScan()
            }
            Menu("Scan Ports for Selection") {
                ForEach(HostPortPresetMenu.entries, id: \.title) { entry in
                    Button(entry.title) { state.scanPortsForSelection(entry.preset) }
                }
            }
            .disabled(state.selectedHost == nil || state.isScanning)
        }

        CommandGroup(replacing: .help) {
            Button("NetScope Help") { state.helpVisible = true }
                .keyboardShortcut("?", modifiers: .command)
        }
    }
}
