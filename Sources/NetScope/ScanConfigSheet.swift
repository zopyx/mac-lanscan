import SwiftUI
import NetScopeKit

/// Scan setup sheet: interface, range, resolvers, port scan and saved ranges.
struct ScanConfigSheet: View {
    private let interfaces: [InterfaceInfo]
    private let onScan: () -> Void
    private let onSaveRange: (String) -> Void
    private let onDeleteRange: (UUID) -> Void
    private let onDismiss: () -> Void
    @Binding private var configuration: ScanConfiguration
    private let savedRanges: [SavedRange]

    @Environment(\.colorScheme) private var scheme

    @State private var mode: RangeMode
    @State private var startText: String
    @State private var endText: String
    @State private var hostText: String
    @State private var showInterfaceMenu = false
    @State private var showPresets = false
    @State private var savingRange = false
    @State private var newRangeName = ""

    init(interfaces: [InterfaceInfo], configuration: Binding<ScanConfiguration>,
         savedRanges: [SavedRange], onScan: @escaping () -> Void,
         onSaveRange: @escaping (String) -> Void, onDeleteRange: @escaping (UUID) -> Void,
         onDismiss: @escaping () -> Void) {
        self.interfaces = interfaces
        self._configuration = configuration
        self.savedRanges = savedRanges
        self.onScan = onScan
        self.onSaveRange = onSaveRange
        self.onDeleteRange = onDeleteRange
        self.onDismiss = onDismiss

        let value = configuration.wrappedValue
        let start = value.startAddress ?? ""
        let end = value.endAddress ?? ""
        _startText = State(initialValue: start)
        _endText = State(initialValue: end)
        _hostText = State(initialValue: start == end ? start : "")
        _mode = State(initialValue: Self.initialMode(for: value, interfaces: interfaces))
    }

    // MARK: Body

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SheetHeader(title: "New Scan",
                        subtitle: "Sweeps the local subnet without root. Pick an interface and the addresses to probe.")
                .padding(.bottom, 18)

            interfaceSection
            .padding(.bottom, 16)

            rangeSection
            .padding(.bottom, 14)

            optionsSection
            .padding(.bottom, 16)

            savedRangesSection

            Spacer(minLength: 14)

            footer
        }
        .padding(.horizontal, 20)
        .padding(.top, 20)
        .padding(.bottom, 16)
        .frame(maxWidth: 520, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.panel(scheme))
        .onChange(of: mode) { _, _ in seedFieldsForMode() }
    }

    // MARK: Interface

    private var interfaceSection: some View {
        FormSection("Interface") {
            Button { showInterfaceMenu.toggle() } label: {
                HStack(spacing: 9) {
                    Image(systemName: Self.symbol(for: activeInterface))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.accent)
                        .frame(width: 16)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 6) {
                            Text(activeInterface?.displayName ?? "No interface")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(Theme.textPrimary(scheme))
                            if let name = activeInterface?.name {
                                Text(name)
                                    .font(Theme.mono(9.5))
                                    .foregroundStyle(Theme.textTertiary(scheme))
                            }
                            if activeInterface?.isPrimary == true {
                                PillBadge("PRIMARY", tint: Theme.accent)
                            }
                        }
                        Text(interfaceDetail)
                            .font(Theme.mono(10))
                            .foregroundStyle(Theme.textTertiary(scheme))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(Theme.textTertiary(scheme))
                }
                .padding(.horizontal, 9)
                .frame(height: 40)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.primary.opacity(0.05))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(Theme.separator(scheme), lineWidth: 0.8)
                )
                .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)
            .help("Choose the network interface to scan")
            .popover(isPresented: $showInterfaceMenu, arrowEdge: .bottom) {
                InterfaceMenu(interfaces: interfaces, selected: activeInterface?.name) { name in
                    configuration.interfaceName = name
                    showInterfaceMenu = false
                    seedFieldsForMode()
                }
                .padding(4)
            }
        }
    }

    private var interfaceDetail: String {
        guard let iface = activeInterface else { return "No IPv4 address" }
        var parts: [String] = []
        if let ip = iface.ipv4 { parts.append(ip) }
        if let ip = iface.ipv4, let mask = iface.netmask,
           let subnet = LocalSubnet.info(ipv4: ip, netmask: mask) {
            parts.append(subnet.cidr)
        }
        return parts.isEmpty ? "No IPv4 address" : parts.joined(separator: "  ·  ")
    }

    // MARK: Range

    private var rangeSection: some View {
        FormSection("Range") {
            VStack(alignment: .leading, spacing: 8) {
                SegmentedChoice(items: [SegmentItem(title: "This subnet", value: RangeMode.subnet),
                                        SegmentItem(title: "Custom range", value: RangeMode.custom),
                                        SegmentItem(title: "Single host", value: RangeMode.host)],
                                selection: $mode)

                Group {
                    switch mode {
                    case .subnet:
                        FieldShell {
                            HStack(spacing: 8) {
                                Text(subnetSummary)
                                    .font(Theme.mono(11))
                                    .foregroundStyle(Theme.textPrimary(scheme).opacity(0.85))
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                                Image(systemName: "lock")
                                    .font(.system(size: 9))
                                    .foregroundStyle(Theme.textTertiary(scheme))
                            }
                        }
                        .help("Derived from the selected interface")
                    case .custom:
                        HStack(spacing: 8) {
                            labelledField("Start", text: $startText, placeholder: "192.168.0.1")
                            labelledField("End", text: $endText, placeholder: "192.168.0.254")
                        }
                    case .host:
                        labelledField("Address", text: $hostText, placeholder: "192.168.0.42")
                    }
                }

                HintLine(text: validation.hint, isError: validation.isError)
            }
        }
    }

    private func labelledField(_ label: String, text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label.uppercased())
                .font(.system(size: 8.5, weight: .semibold))
                .kerning(0.5)
                .foregroundStyle(Theme.textTertiary(scheme))
            FieldShell {
                GhostField(placeholder: placeholder, text: text,
                           font: Theme.mono(11, weight: .medium),
                           color: Theme.textPrimary(scheme),
                           placeholderColor: Theme.textTertiary(scheme))
                    .help("IPv4 address")
            }
        }
    }

    private var subnetSummary: String {
        guard let iface = activeInterface,
              let ip = iface.ipv4, let mask = iface.netmask,
              let subnet = LocalSubnet.info(ipv4: ip, netmask: mask) else {
            return "No IPv4 subnet on this interface"
        }
        return subnet.cidr
    }

    // MARK: Options

    private var optionsSection: some View {
        FormSection("Options") {
            VStack(alignment: .leading, spacing: 6) {
                CheckRow(title: "Resolve names",
                         subtitle: "Reverse DNS, Bonjour/mDNS and NetBIOS names",
                         isOn: $configuration.resolvesNames)
                CheckRow(title: "Identify devices",
                         subtitle: "NDI — brand and model from Bonjour TXT records",
                         isOn: $configuration.identifiesDevices)
                CheckRow(title: "Scan TCP ports",
                         subtitle: "One connection per port; the preset below decides how many",
                         isOn: $configuration.portScanEnabled)

                HStack(spacing: 8) {
                    Text("Port preset")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary(scheme))
                    Spacer(minLength: 0)
                    Button { showPresets.toggle() } label: {
                        HStack(spacing: 6) {
                            Text(configuration.portPreset.label)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Theme.textPrimary(scheme).opacity(0.9))
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 8, weight: .semibold))
                                .foregroundStyle(Theme.textTertiary(scheme))
                        }
                        .padding(.horizontal, 9)
                        .frame(height: 24)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Color.primary.opacity(0.05))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(Theme.separator(scheme), lineWidth: 0.8)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(!configuration.portScanEnabled)
                    .popover(isPresented: $showPresets, arrowEdge: .bottom) {
                        PortPresetList(selection: configuration.portPreset) { preset in
                            configuration.portPreset = preset
                            showPresets = false
                        }
                        .padding(4)
                    }
                }
                .padding(.leading, 27)
                .padding(.top, 2)
                .opacity(configuration.portScanEnabled ? 1 : 0.4)
            }
        }
    }

    // MARK: Saved ranges

    private var savedRangesSection: some View {
        FormSection("Saved ranges") {
            VStack(alignment: .leading, spacing: 6) {
                VStack(spacing: 0) {
                    if savedRanges.isEmpty {
                        Text("No saved ranges yet. Save the current range to reuse it later.")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.textTertiary(scheme))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 9)
                    } else {
                        ForEach(Array(savedRanges.enumerated()), id: \.element.id) { index, range in
                            if index > 0 { Hairline(opacity: 0.6).padding(.leading, 10) }
                            savedRangeRow(range)
                        }
                    }
                }
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.primary.opacity(0.035))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(Theme.separator(scheme), lineWidth: 0.8)
                )

                if savingRange {
                    HStack(spacing: 8) {
                        FieldShell(height: 26) {
                            GhostField(placeholder: "Name this range…", text: $newRangeName,
                                       font: .system(size: 11),
                                       color: Theme.textPrimary(scheme),
                                       placeholderColor: Theme.textTertiary(scheme),
                                       focusesOnAppear: true,
                                       onSubmit: saveRange,
                                       onCancel: cancelSaveRange)
                        }
                        ActionButton("Save", kind: .primary, action: saveRange)
                            .disabled(newRangeName.trimmingCharacters(in: .whitespaces).isEmpty)
                        ActionButton("Cancel", kind: .quiet, action: cancelSaveRange)
                    }
                } else {
                    Button { savingRange = true } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "plus")
                                .font(.system(size: 9, weight: .semibold))
                            Text("Save current range as…")
                                .font(.system(size: 11))
                        }
                        .foregroundStyle(Theme.accent)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(validation.isError)
                    .opacity(validation.isError ? 0.45 : 1)
                    .padding(.leading, 1)
                    .help("Keep this range for one-click reuse")
                }
            }
        }
    }

    private func savedRangeRow(_ range: SavedRange) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(range.name)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Theme.textPrimary(scheme).opacity(0.9))
                Text(Self.summary(of: range.configuration))
                    .font(Theme.mono(9.5))
                    .foregroundStyle(Theme.textTertiary(scheme))
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Button { apply(range) } label: {
                Text("Apply")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Theme.accent)
                    .padding(.horizontal, 7)
                    .frame(height: 20)
                    .background(Capsule().fill(Theme.accent.opacity(0.12)))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("Load this range into the form")

            Button { onDeleteRange(range.id) } label: {
                Image(systemName: "trash")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textTertiary(scheme))
                    .frame(width: 18, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Delete saved range")
        }
        .padding(.horizontal, 10)
        .frame(height: 38)
    }

    private func apply(_ range: SavedRange) {
        configuration = range.configuration
        startText = range.configuration.startAddress ?? ""
        endText = range.configuration.endAddress ?? ""
        hostText = range.configuration.startAddress ?? ""
        mode = Self.initialMode(for: range.configuration, interfaces: interfaces)
    }

    private func saveRange() {
        let name = newRangeName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !validation.isError else { return }
        commitFields()
        onSaveRange(name)
        newRangeName = ""
        savingRange = false
    }

    private func cancelSaveRange() {
        newRangeName = ""
        savingRange = false
    }

    // MARK: Footer

    private var footer: some View {
        VStack(spacing: 0) {
            Hairline()
                .padding(.horizontal, -20)
                .padding(.bottom, 12)
            HStack(spacing: 10) {
                Text(footerSummary)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.textTertiary(scheme))
                    .lineLimit(1)
                Spacer(minLength: 8)
                ActionButton("Cancel", kind: .quiet, action: onDismiss)
                    .keyboardShortcut(.cancelAction)
                ActionButton("Start Scan", kind: .primary, systemImage: "play.fill", action: start)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(validation.isError)
                    .help("Start scanning (⌘⏎)")
            }
        }
    }

    private var footerSummary: String {
        switch validation {
        case .ok(let count, _, _):
            let label = count == 1 ? "1 address" : "\(count.formatted()) addresses"
            return "\(label) · \(activeInterface?.displayName ?? "automatic")"
        case .error:
            return "Fix the range to continue"
        }
    }

    // MARK: Actions

    private func start() {
        guard !validation.isError else { return }
        commitFields()
        configuration.interfaceName = activeInterface?.name
        onScan()
    }

    private func commitFields() {
        switch mode {
        case .subnet:
            if case .ok(_, let first, let last) = validation {
                configuration.startAddress = first
                configuration.endAddress = last
            }
        case .custom:
            configuration.startAddress = startText.trimmingCharacters(in: .whitespaces)
            configuration.endAddress = endText.trimmingCharacters(in: .whitespaces)
        case .host:
            let address = hostText.trimmingCharacters(in: .whitespaces)
            configuration.startAddress = address
            configuration.endAddress = address
        }
    }

    private func seedFieldsForMode() {
        guard let iface = activeInterface else { return }
        if case .ok(_, let first, let last) = Self.subnetValidation(iface) {
            if startText.isEmpty { startText = first }
            if endText.isEmpty { endText = last }
        }
        if hostText.isEmpty, let ip = iface.ipv4 { hostText = ip }
    }

    // MARK: Validation

    private enum ValidationResult {
        case ok(count: Int, first: String, last: String)
        case error(String)

        var isError: Bool { if case .error = self { return true }; return false }
        var hint: String {
            switch self {
            case .ok(let count, let first, let last):
                let label = count == 1 ? "1 address" : "\(count.formatted()) addresses"
                return "\(label) · \(first) – \(last)"
            case .error(let message):
                return message
            }
        }
    }

    private var validation: ValidationResult {
        switch mode {
        case .subnet:
            guard let iface = activeInterface else {
                return .error("No active network interface — connect to a network first.")
            }
            let result = Self.subnetValidation(iface)
            if case .error = result {
                return .error("This interface has no IPv4 subnet to scan.")
            }
            return result
        case .custom:
            let start = startText.trimmingCharacters(in: .whitespaces)
            let end = endText.trimmingCharacters(in: .whitespaces)
            if start.isEmpty || end.isEmpty {
                return .error("Enter a start and an end address.")
            }
            guard let a = IPv4Address(start), let b = IPv4Address(end) else {
                return .error("Both addresses must be valid IPv4, e.g. 192.168.0.10.")
            }
            guard a.raw <= b.raw else {
                return .error("The start address must come before the end address.")
            }
            let count = Int(b.raw - a.raw) + 1
            guard count <= 65_536 else {
                return .error("That is \(count.formatted()) addresses — the maximum is 65,536.")
            }
            return .ok(count: count, first: start, last: end)
        case .host:
            let value = hostText.trimmingCharacters(in: .whitespaces)
            if value.isEmpty {
                return .error("Enter the IPv4 address of the host to scan.")
            }
            guard let address = IPv4Address(value) else {
                return .error("That is not a valid IPv4 address, e.g. 192.168.0.42.")
            }
            return .ok(count: 1, first: address.description, last: address.description)
        }
    }

    private static func subnetValidation(_ iface: InterfaceInfo) -> ValidationResult {
        guard let ip = iface.ipv4, let mask = iface.netmask,
              let subnet = LocalSubnet.info(ipv4: ip, netmask: mask) else {
            return .error("No IPv4 subnet")
        }
        return .ok(count: subnet.count, first: subnet.first, last: subnet.last)
    }

    // MARK: Helpers

    private var activeInterface: InterfaceInfo? {
        if let name = configuration.interfaceName,
           let match = interfaces.first(where: { $0.name == name }) {
            return match
        }
        return interfaces.first(where: { $0.isPrimary }) ?? interfaces.first
    }

    private static func initialMode(for configuration: ScanConfiguration,
                                    interfaces: [InterfaceInfo]) -> RangeMode {
        let start = configuration.startAddress ?? ""
        let end = configuration.endAddress ?? ""
        if start.isEmpty && end.isEmpty { return .subnet }
        if !start.isEmpty && start == end { return .host }
        if !start.isEmpty && !end.isEmpty {
            let iface = configuration.interfaceName.flatMap { name in
                interfaces.first(where: { $0.name == name })
            } ?? interfaces.first(where: { $0.isPrimary })
            if let iface, case .ok(_, let first, let last) = subnetValidation(iface),
               start == first, end == last {
                return .subnet
            }
            return .custom
        }
        return .custom
    }

    private static func summary(of configuration: ScanConfiguration) -> String {
        guard let start = configuration.startAddress else { return "Automatic" }
        if start == configuration.endAddress { return start }
        return "\(start) – \(configuration.endAddress ?? "")"
    }

    private static func symbol(for iface: InterfaceInfo?) -> String {
        guard let iface else { return "network.slash" }
        let name = iface.displayName.lowercased() + " " + iface.name.lowercased()
        if name.contains("wi-fi") || name.contains("wifi") { return "wifi" }
        if name.contains("ethernet") || name.contains("lan") || name.contains("en") { return "cable.connector" }
        if name.contains("thunderbolt") || name.contains("bridge") { return "bolt.horizontal" }
        if iface.isLoopback { return "arrow.triangle.2.circlepath" }
        return "network"
    }
}

// MARK: - Range mode

extension ScanConfigSheet {
    enum RangeMode: Hashable {
        case subnet, custom, host
    }
}

// MARK: - Popup contents

private func ifaceSubnet(_ iface: InterfaceInfo) -> String {
    guard let ip = iface.ipv4, let mask = iface.netmask,
          let subnet = LocalSubnet.info(ipv4: ip, netmask: mask) else { return "" }
    return subnet.cidr
}

private struct InterfaceMenu: View {
    var interfaces: [InterfaceInfo]
    var selected: String?
    var onPick: (String) -> Void

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(interfaces) { iface in
                let active = iface.name == selected
                Button { onPick(iface.name) } label: {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(Theme.accent)
                            .frame(width: 10)
                            .opacity(active ? 1 : 0)
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 5) {
                                Text(iface.displayName)
                                    .font(.system(size: 11.5, weight: active ? .semibold : .regular))
                                    .foregroundStyle(Theme.textPrimary(scheme))
                                if iface.isPrimary { PillBadge("PRIMARY") }
                            }
                            Text([iface.ipv4 ?? "no IPv4", ifaceSubnet(iface)]
                                .filter { !$0.isEmpty }
                                .joined(separator: "  ·  "))
                                .font(Theme.mono(9.5))
                                .foregroundStyle(Theme.textTertiary(scheme))
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .frame(width: 286, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Theme.panelRaised(scheme))
    }
}

private struct PortPresetList: View {
    var selection: PortPreset
    var onPick: (PortPreset) -> Void

    @Environment(\.colorScheme) private var scheme

    private var items: [(PortPreset, String, String)] {
        [(.common, "Common ports", "22 · 80 · 443 · 445 · 548 · 631 · 7000 · 9100"),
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
                    .frame(width: 236, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Theme.panelRaised(scheme))
    }
}
