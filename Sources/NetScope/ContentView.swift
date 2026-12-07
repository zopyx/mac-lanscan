import SwiftUI
import AppKit
import NetScopeKit

struct ContentView: View {
    @Environment(AppState.self) private var state
    @Environment(\.colorScheme) private var scheme

    @State private var inspectorWidth: CGFloat = Theme.Metric.inspectorWidth

    var body: some View {
        @Bindable var state = state

        VStack(spacing: 0) {
            ToolbarBar()

            GeometryReader { proxy in
                HStack(spacing: 0) {
                    HostTable()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    if state.inspectorVisible {
                        InspectorDivider(width: $inspectorWidth)
                        InspectorView(
                            host: state.selectedHost,
                            publicInfo: state.publicInfo,
                            interfaces: state.interfaces,
                            portPreset: state.configuration.portPreset,
                            isPortScanning: state.isPortScanning,
                            onEditName: { newName in
                                guard let host = state.selectedHost else { return }
                                let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                                state.updateName(trimmed.isEmpty ? nil : trimmed, for: host.id)
                            },
                            onEditComments: { newComment in
                                guard let host = state.selectedHost else { return }
                                let trimmed = newComment.trimmingCharacters(in: .whitespacesAndNewlines)
                                state.updateComments(trimmed.isEmpty ? nil : trimmed, for: host.id)
                            },
                            onPortScan: { preset in
                                state.configuration.portPreset = preset
                                state.scanPortsForSelection(preset)
                            },
                            onCopy: { state.copyToPasteboard($0) })
                        .frame(width: inspectorWidth, height: proxy.size.height, alignment: .topLeading)
                        .background(Theme.panel(scheme))
                        .clipped()
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
            }

            StatusBar()
        }
        .background(Theme.page(scheme))
        .onAppear { HostKeyMonitor.install(state: state) }
        .onDisappear { HostKeyMonitor.remove() }
        .task {
            await state.bootstrap()
            if !state.hasScanned, !state.isScanning {
                await state.startScan()
            }
        }
        .sheet(item: $state.pendingEdit) { edit in
            HostEditRequestSheet(edit: edit)
                .environment(state)
        }
        .sheet(isPresented: $state.configSheetVisible) {
            ScanConfigSheet(
                interfaces: state.interfaces,
                configuration: $state.configuration,
                savedRanges: state.savedRanges,
                onScan: {
                    state.configSheetVisible = false
                    Task { await state.startScan() }
                },
                onSaveRange: { name in state.saveRange(named: name) },
                onDeleteRange: { state.deleteRange($0) },
                onDismiss: { state.configSheetVisible = false })
            .environment(state)
        }
        .sheet(isPresented: $state.helpVisible) {
            HelpSheet(onDismiss: { state.helpVisible = false })
        }
        .sheet(isPresented: $state.aboutVisible) {
            AboutSheet(onDismiss: { state.aboutVisible = false })
        }
        .sheet(isPresented: $state.columnsSheetVisible) {
            ColumnsSheet(columns: $state.columns, onDismiss: { state.columnsSheetVisible = false })
        }
        .alert("NetScope", isPresented: errorPresented) {
            Button("OK", role: .cancel) { state.errorMessage = nil }
        } message: {
            Text(state.errorMessage ?? "")
        }
    }

    private var errorPresented: Binding<Bool> {
        Binding(get: { state.errorMessage != nil },
                set: { if !$0 { state.errorMessage = nil } })
    }
}

// MARK: - Table keyboard shortcuts

/// ⌘A / ⌘C act on hosts when no text editor is focused. Keeping them out of the menu key
/// equivalents means copy and select-all still work inside the search field and sheets.
@MainActor
private enum HostKeyMonitor {
    private static var token: Any?

    static func install(state: AppState) {
        guard token == nil else { return }
        token = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.modifierFlags.contains(.command),
                  !event.modifierFlags.contains(.option),
                  !(NSApp.keyWindow?.firstResponder is NSTextView),
                  NSApp.keyWindow?.sheetParent == nil,
                  let key = event.charactersIgnoringModifiers?.lowercased() else {
                return event
            }
            switch key {
            case "a":
                state.selectAll()
                return nil
            case "c":
                state.copySelectedIP()
                return nil
            default:
                return event
            }
        }
    }

    static func remove() {
        if let token { NSEvent.removeMonitor(token) }
        token = nil
    }
}

// MARK: - Draggable inspector divider

private struct InspectorDivider: View {
    @Binding var width: CGFloat
    @Environment(\.colorScheme) private var scheme
    @State private var dragStart: CGFloat?
    @State private var hovering = false

    var body: some View {
        ZStack {
            Color.clear
            Rectangle()
                .fill(hovering ? Theme.accent.opacity(0.5) : Theme.separator(scheme))
                .frame(width: 1)
        }
        .frame(width: 7)
        .contentShape(Rectangle())
        .onHover { inside in
            hovering = inside
            if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
        }
        .gesture(
            DragGesture(minimumDistance: 1)
                .onChanged { value in
                    if dragStart == nil { dragStart = width }
                    let proposed = (dragStart ?? width) - value.translation.width
                    width = min(540, max(280, proposed))
                }
                .onEnded { _ in dragStart = nil }
        )
    }
}

// MARK: - Edit name / comment

private struct HostEditRequestSheet: View {
    let edit: HostEditRequest
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    @State private var text: String

    init(edit: HostEditRequest) {
        self.edit = edit
        _text = State(initialValue: edit.initialValue)
    }

    private var isName: Bool { edit.field == .name }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: isName ? "pencil" : "text.bubble")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 30, height: 30)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Theme.accent.opacity(0.12)))

                VStack(alignment: .leading, spacing: 2) {
                    Text(isName ? "Edit Hostname" : "Add Comment")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary(scheme))
                    Text(edit.hostLabel)
                        .font(Theme.mono(10.5))
                        .foregroundStyle(Theme.textSecondary(scheme))
                }
                Spacer()
            }
            .padding(.bottom, 16)

            if isName {
                TextField("Hostname", text: $text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.06)))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.separator(scheme), lineWidth: 1))
                    .onSubmit { save() }
            } else {
                TextEditor(text: $text)
                    .font(.system(size: 12))
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .frame(height: 76)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.06)))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.separator(scheme), lineWidth: 1))
            }

            Text(isName
                 ? "Shown instead of the discovered name. It is remembered per MAC address."
                 : "Notes stay local to this Mac and appear in the comments column.")
                .font(.system(size: 10.5))
                .foregroundStyle(Theme.textTertiary(scheme))
                .padding(.top, 7)

            HStack(spacing: 8) {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(isName ? "Save Name" : "Save Comment") { save() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
            .padding(.top, 18)
        }
        .padding(20)
        .frame(width: 400)
        .background(Theme.panel(scheme))
    }

    private func save() {
        state.commit(edit, value: text)
        dismiss()
    }
}
