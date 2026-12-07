import SwiftUI
import NetScopeKit

/// Help: shortcuts, search syntax, the ping colour legend and the local-network
/// permission note. Rendered as a static sheet, no window needed.
struct HelpSheet: View {
    private let onDismiss: () -> Void

    @Environment(\.colorScheme) private var scheme

    init(onDismiss: @escaping () -> Void) {
        self.onDismiss = onDismiss
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SheetHeader(title: "NetScope Help",
                        subtitle: "Shortcuts, search syntax and how to read the status lamps.")

            HStack(alignment: .top, spacing: 18) {
                shortcuts
                pingLegend
                    .frame(width: 196)
            }

            searchSyntax
            permissionNote

            Spacer(minLength: 10)

            HStack {
                Text("NetScope sweeps ARP + TCP first; names and ports fill in as the scan continues.")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textTertiary(scheme))
                    .lineLimit(2)
                Spacer(minLength: 8)
                ActionButton("Done", kind: .primary, action: onDismiss)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 540)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.panel(scheme))
    }

    // MARK: Shortcuts

    private var shortcuts: some View {
        VStack(alignment: .leading, spacing: 7) {
            SectionCaption("Keyboard shortcuts")
            VStack(spacing: 0) {
                shortcut(keys: ["⌘", "R"], title: "Scan again")
                Hairline(opacity: 0.55)
                shortcut(keys: ["⌘", "⌥", "I"], title: "Show or hide details")
                Hairline(opacity: 0.55)
                shortcut(keys: ["⌘", "F"], title: "Focus search")
                Hairline(opacity: 0.55)
                shortcut(keys: ["⌘", "E"], title: "Export visible columns")
                Hairline(opacity: 0.55)
                shortcut(keys: ["⌘", ","], title: "Scan settings")
            }
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(0.028))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Theme.separator(scheme), lineWidth: 0.8)
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func shortcut(keys: [String], title: String) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textPrimary(scheme).opacity(0.85))
            Spacer(minLength: 6)
            HStack(spacing: 3) {
                ForEach(keys, id: \.self) { KeyCap(text: $0) }
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
    }

    // MARK: Ping legend

    private var pingLegend: some View {
        VStack(alignment: .leading, spacing: 7) {
            SectionCaption("Ping colours")
            VStack(alignment: .leading, spacing: 9) {
                legendRow(.online, title: "Online", detail: "ICMP echo answered")
                legendRow(.noPing, title: "Ping blocked", detail: "Seen via ARP, NDP or a port")
                legendRow(.offline, title: "Offline", detail: "No reply at all")
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(0.028))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Theme.separator(scheme), lineWidth: 0.8)
            )

            Text("Hover any dot to see its state again.")
                .font(.system(size: 10))
                .foregroundStyle(Theme.textTertiary(scheme))
                .padding(.top, 2)
        }
    }

    private func legendRow(_ state: PingState, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 7) {
            StatusDot(state: state, size: 7, showsHalo: false)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.textPrimary(scheme).opacity(0.88))
                Text(detail)
                    .font(.system(size: 9.5))
                    .foregroundStyle(Theme.textTertiary(scheme))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: Search

    private var searchSyntax: some View {
        VStack(alignment: .leading, spacing: 7) {
            SectionCaption("Search syntax")
            VStack(alignment: .leading, spacing: 6) {
                syntaxRow(token: "-printer", explanation: "Exclude matches — any field containing “printer” disappears.")
                syntaxRow(token: "\"Living Room TV\"", explanation: "Exact phrase, spaces included.")
                syntaxRow(token: "apple tv", explanation: "Words match anywhere in a row, in any order — “TV” alone is enough.")
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(0.028))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Theme.separator(scheme), lineWidth: 0.8)
            )
        }
    }

    private func syntaxRow(token: String, explanation: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            Text(token)
                .font(Theme.mono(10.5, weight: .medium))
                .foregroundStyle(Theme.accent.opacity(0.95))
                .padding(.horizontal, 5)
                .padding(.vertical, 1.5)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Theme.accent.opacity(0.10))
                )
                .frame(width: 122, alignment: .leading)
            Text(explanation)
                .font(.system(size: 10.5))
                .foregroundStyle(Theme.textSecondary(scheme))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    // MARK: Permission note

    private var permissionNote: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: "lock.shield")
                .font(.system(size: 13, weight: .regular))
                .foregroundStyle(Theme.accent)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                Text("Local Network permission")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary(scheme).opacity(0.9))
                Text("macOS asks once, the first time NetScope scans. If you dismissed the prompt, allow NetScope under System Settings › Privacy & Security › Local Network, then scan again.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.textSecondary(scheme))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Theme.accent.opacity(0.07))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Theme.accent.opacity(0.16), lineWidth: 0.8)
        )
    }
}
