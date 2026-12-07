import SwiftUI
import NetScopeKit

/// Column visibility and order. Mirrors the table exactly, and the order is the
/// order used by CSV / TSV / PSV exports.
struct ColumnsSheet: View {
    @Binding private var columns: [ColumnOption]
    private let onDismiss: () -> Void

    @Environment(\.colorScheme) private var scheme
    @State private var draggingID: String?
    @State private var dragShift = 0

    private let rowHeight: CGFloat = 30

    init(columns: Binding<[ColumnOption]>, onDismiss: @escaping () -> Void) {
        self._columns = columns
        self.onDismiss = onDismiss
    }

    private var visibleCount: Int { columns.filter(\.isVisible).count }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                SheetHeader(title: "Columns",
                            subtitle: "Drag to reorder. Unchecked columns are hidden from the table and exports.")
                Spacer(minLength: 8)
                Text("\(visibleCount) of \(columns.count)")
                    .font(Theme.mono(10))
                    .foregroundStyle(Theme.textTertiary(scheme))
                    .padding(.top, 2)
            }
            .padding(.bottom, 10)

            HStack(spacing: 14) {
                Button { setAllVisible() } label: {
                    Text("Show all").font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.accent)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Make every column visible")

                Button { reset() } label: {
                    Text("Reset").font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.textSecondary(scheme))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Restore the default columns and order")

                Spacer(minLength: 0)
            }
            .padding(.bottom, 8)

            VStack(spacing: 0) {
                ForEach(Array(columns.enumerated()), id: \.element.id) { index, column in
                    if index > 0 {
                        Hairline(opacity: 0.5).padding(.leading, 28)
                    }
                    columnRow(column)
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(0.028))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Theme.separator(scheme), lineWidth: 0.8)
            )

            HStack(spacing: 5) {
                Image(systemName: "info.circle")
                    .font(.system(size: 9.5))
                Text("Column order applies to the table and to CSV, TSV and PSV exports.")
                    .font(.system(size: 10.5))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(Theme.textTertiary(scheme))
            .padding(.top, 8)

            Spacer(minLength: 8)

            HStack {
                Spacer()
                ActionButton("Done", kind: .primary, action: onDismiss)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 360)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.panel(scheme))
    }

    // MARK: Row

    private func columnRow(_ column: ColumnOption) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Theme.textTertiary(scheme).opacity(1.25))
                .frame(width: 12, height: rowHeight)
                .contentShape(Rectangle())
                .help("Drag to reorder")
                .gesture(reorderGesture(for: column))

            Button { toggle(column.id) } label: {
                HStack(spacing: 8) {
                    CheckBox(isOn: column.isVisible)
                    Text(column.title)
                        .font(.system(size: 11.5, weight: column.isVisible ? .medium : .regular))
                        .foregroundStyle(column.isVisible
                                         ? Theme.textPrimary(scheme).opacity(0.9)
                                         : Theme.textTertiary(scheme))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(column.isVisible ? "Hide \(column.title)" : "Show \(column.title)")
        }
        .padding(.horizontal, 9)
        .frame(height: rowHeight)
        .opacity(draggingID == column.id ? 0.5 : 1)
    }

    // MARK: Reorder

    private func reorderGesture(for column: ColumnOption) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .local)
            .onChanged { value in
                if draggingID == nil { draggingID = column.id }
                let shift = Int((value.translation.height / rowHeight).rounded())
                guard shift != dragShift else { return }
                let direction = shift > dragShift ? 1 : -1
                let steps = abs(shift - dragShift)
                guard let current = columns.firstIndex(where: { $0.id == column.id }) else { return }
                var index = current
                for _ in 0..<steps {
                    let target = index + direction
                    guard columns.indices.contains(target) else { break }
                    move(from: IndexSet(integer: index),
                         to: target > index ? target + 1 : target)
                    index = target
                }
                dragShift = shift
            }
            .onEnded { _ in
                draggingID = nil
                dragShift = 0
            }
    }

    // MARK: Actions

    /// Same semantics as SwiftUI's `onMove`; the row handle drives it directly.
    private func move(from source: IndexSet, to destination: Int) {
        withAnimation(.easeOut(duration: 0.12)) {
            columns.move(fromOffsets: source, toOffset: destination)
        }
    }

    private func toggle(_ id: String) {
        guard let index = columns.firstIndex(where: { $0.id == id }) else { return }
        columns[index].isVisible.toggle()
    }

    private func setAllVisible() {
        for index in columns.indices { columns[index].isVisible = true }
    }

    private func reset() {
        columns = ColumnOption.defaults
    }
}
