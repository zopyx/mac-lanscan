import SwiftUI
import NetScopeKit

struct StatusBar: View {
    @Environment(AppState.self) private var state
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            HStack(spacing: 10) {
                HStack(spacing: 7) {
                    PulseDot(active: state.isScanning)
                    Text(state.resultCountText)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Theme.textSecondary(scheme))
                        .monospacedDigit()
                    if !state.searchText.trimmingCharacters(in: .whitespaces).isEmpty {
                        Text("FILTERED")
                            .font(.system(size: 8, weight: .bold))
                            .kerning(0.5)
                            .foregroundStyle(Theme.accent)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Theme.accent.opacity(0.14)))
                    }
                }

                Spacer(minLength: 12)

                HStack(spacing: 10) {
                    HStack(spacing: 5) {
                        Image(systemName: interfaceGlyph)
                            .font(.system(size: 9.5))
                            .foregroundStyle(Theme.textTertiary(scheme))
                        Text(state.interfaceSummary)
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.textSecondary(scheme))
                            .lineLimit(1)
                    }
                    .help(interfaceTooltip)

                    Rectangle()
                        .fill(Theme.separator(scheme))
                        .frame(width: 1, height: 12)

                    PublicIPChip()
                }
            }

            Text(centerText)
                .font(.system(size: 10))
                .foregroundStyle(Theme.textTertiary(scheme))
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.horizontal, 14)
        .frame(height: Theme.Metric.statusBarHeight)
        .frame(maxWidth: .infinity)
        .background(
            ZStack {
                Theme.panel(scheme)
                LinearGradient(colors: [Color.clear, Color.black.opacity(scheme == .dark ? 0.12 : 0.02)],
                               startPoint: .top, endPoint: .bottom)
            }
        )
        .overlay(alignment: .top) {
            Rectangle().fill(Theme.separator(scheme)).frame(height: 1)
        }
    }

    private var centerText: String {
        if state.isScanning, state.scanTotal > 0 {
            let percent = Int(state.progress * 100)
            return "\(state.phase) · \(percent)% · \(state.scanCompleted) / \(state.scanTotal)"
        }
        if state.hasScanned {
            return "\(state.phase) · \(state.onlineCount) responding of \(state.hosts.count)"
        }
        return "Idle"
    }

    private var interfaceGlyph: String {
        guard let name = state.primaryInterface?.name else { return "network" }
        switch name {
        case "en0": return "wifi"
        case "en1", "en5": return "cable.connector"
        default: return state.primaryInterface?.isLoopback == true ? "arrow.triangle.2.circlepath" : "network"
        }
    }

    private var interfaceTooltip: String {
        guard let iface = state.primaryInterface else { return "No active network interface" }
        var lines = ["\(iface.displayName) (\(iface.name))"]
        if let ip = iface.ipv4 { lines.append("IPv4 \(ip)") }
        if let mask = iface.netmask { lines.append("Mask \(mask)") }
        if let ip = iface.ipv4, let mask = iface.netmask,
           let subnet = IPv4Subnet(address: ip, netmask: mask),
           let prefix = AppState.prefixLength(mask) {
            lines.append("Subnet \(subnet.network)/\(prefix)")
        }
        if let mac = iface.mac { lines.append("MAC \(mac)") }
        return lines.joined(separator: "\n")
    }
}

// MARK: - Pulse dot

private struct PulseDot: View {
    var active: Bool
    @Environment(\.colorScheme) private var scheme
    @State private var animating = false

    var body: some View {
        ZStack {
            if active {
                Circle()
                    .fill(Theme.online.opacity(0.28))
                    .frame(width: 13, height: 13)
                    .scaleEffect(animating ? 1.0 : 0.55)
                    .opacity(animating ? 0.0 : 1.0)
                    .animation(.easeOut(duration: 1.2).repeatForever(autoreverses: false), value: animating)
            }
            Circle()
                .fill(active ? Theme.online : Theme.textTertiary(scheme).opacity(0.55))
                .frame(width: 6, height: 6)
        }
        .frame(width: 13, height: 13)
        .onAppear { animating = true }
        .help(active ? "Scan in progress" : "Idle")
    }
}

// MARK: - Public IP

private struct PublicIPChip: View {
    @Environment(AppState.self) private var state
    @Environment(\.colorScheme) private var scheme
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "globe")
                .font(.system(size: 9.5))
                .foregroundStyle(Theme.accent.opacity(0.9))
            Text(state.publicAddressLabel)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(Theme.textTertiary(scheme))
            Text(state.publicAddress ?? "—")
                .font(Theme.mono(9.5, weight: .medium))
                .foregroundStyle(state.publicAddress == nil
                                 ? Theme.textTertiary(scheme)
                                 : Theme.textSecondary(scheme))
                .monospacedDigit()
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: 132, alignment: .trailing)
            if let code = state.publicInfo?.countryCode {
                Text(code)
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(Theme.textTertiary(scheme))
                    .padding(.horizontal, 3)
                    .padding(.vertical, 1)
                    .background(RoundedRectangle(cornerRadius: 2.5).fill(Color.primary.opacity(0.07)))
            }
        }
        .padding(.horizontal, 7)
        .frame(height: 19)
        .background(
            Capsule().fill(Color.primary.opacity(hovering ? 0.06 : 0.035))
        )
        .overlay(
            Capsule().strokeBorder(Theme.separator(scheme), lineWidth: 0.8)
        )
        .contentShape(Capsule())
        .onHover { hovering = $0 }
        .onTapGesture {
            if let ip = state.publicAddress { state.copyToPasteboard(ip) }
        }
        .help(publicTooltip)
    }

    private var publicTooltip: String {
        guard let info = state.publicInfo else { return "Public address unavailable" }
        var lines = ["Click to copy \(info.ipv4 == nil && info.ipv6 != nil ? "the public IPv6" : "the public IPv4") address"]
        if let isp = info.isp { lines.append(isp) }
        if let city = info.city, let country = info.country { lines.append("\(city), \(country)") }
        if let asn = info.asn { lines.append(asn) }
        return lines.joined(separator: "\n")
    }
}
