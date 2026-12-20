import SwiftUI

/// iOS 16 `Layout` that wraps children onto new lines (genre chips, filter chips).
struct FlowLayout: Layout {
    var horizontalSpacing: CGFloat = 8
    var verticalSpacing: CGFloat = 8
    var alignment: HorizontalAlignment = .leading

    struct Cache {
        var sizes: [CGSize] = []
    }

    func makeCache(subviews: Subviews) -> Cache {
        Cache(sizes: subviews.map { $0.sizeThatFits(.unspecified) })
    }

    func updateCache(_ cache: inout Cache, subviews: Subviews) {
        cache.sizes = subviews.map { $0.sizeThatFits(.unspecified) }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        let rows = computeRows(maxWidth: maxWidth, sizes: cache.sizes)
        let height = rows.reduce(CGFloat(0)) { $0 + $1.height } + verticalSpacing * CGFloat(max(rows.count - 1, 0))
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        let rows = computeRows(maxWidth: bounds.width, sizes: cache.sizes)
        var y = bounds.minY
        for row in rows {
            let leftover = bounds.width - row.width
            var x: CGFloat
            switch alignment {
            case .center: x = bounds.minX + leftover / 2
            case .trailing: x = bounds.minX + leftover
            default: x = bounds.minX
            }
            for index in row.indices {
                let size = cache.sizes[index]
                let clampedWidth = min(size.width, bounds.width)
                subviews[index].place(
                    at: CGPoint(x: x, y: y + (row.height - size.height) / 2),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(width: clampedWidth, height: size.height)
                )
                x += clampedWidth + horizontalSpacing
            }
            y += row.height + verticalSpacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func computeRows(maxWidth: CGFloat, sizes: [CGSize]) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for (index, size) in sizes.enumerated() {
            let itemWidth = min(size.width, maxWidth)
            let projected = current.indices.isEmpty ? itemWidth : current.width + horizontalSpacing + itemWidth
            if projected > maxWidth && !current.indices.isEmpty {
                rows.append(current)
                current = Row(indices: [index], width: itemWidth, height: size.height)
            } else {
                current.indices.append(index)
                current.width = projected
                current.height = max(current.height, size.height)
            }
        }
        if !current.indices.isEmpty {
            rows.append(current)
        }
        return rows
    }
}

/// `FlowStack { chips }` lays its children out with `FlowLayout`.
/// The `@ViewBuilder` content is evaluated **eagerly in `init`** and stored as a value,
/// so no escaping closure ever captures a non-escaping builder parameter.
struct FlowStack<Content: View>: View {
    var horizontalSpacing: CGFloat
    var verticalSpacing: CGFloat
    var alignment: HorizontalAlignment
    private let content: Content

    init(
        horizontalSpacing: CGFloat = 8,
        verticalSpacing: CGFloat = 8,
        alignment: HorizontalAlignment = .leading,
        @ViewBuilder content: () -> Content
    ) {
        self.horizontalSpacing = horizontalSpacing
        self.verticalSpacing = verticalSpacing
        self.alignment = alignment
        self.content = content()
    }

    var body: some View {
        FlowLayout(horizontalSpacing: horizontalSpacing, verticalSpacing: verticalSpacing, alignment: alignment)
            .callAsFunction {
                content
            }
    }
}

/// Selectable capsule chip: outlined `#33FFFFFF` at rest, `#494458` / `#E8DEF7` when selected.
struct AnixChip: View {
    let title: String
    var systemImage: String? = nil
    var isSelected: Bool = false
    var selectedFill: Color? = nil
    var selectedForeground: Color? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        if let action {
            Button {
                Haptics.selection()
                action()
            } label: {
                label
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        } else {
            label
        }
    }

    private var label: some View {
        HStack(spacing: 6) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 12, weight: .semibold))
            }
            Text(title)
                .font(.system(size: 14, weight: .medium))
                .lineLimit(1)
        }
        .padding(.horizontal, 14)
        .frame(height: 34)
        .foregroundStyle(isSelected ? (selectedForeground ?? AnixColors.indicatorLabel) : AnixColors.textBody)
        .background(Capsule().fill(isSelected ? (selectedFill ?? AnixColors.indicator) : Color.clear))
        .overlay(Capsule().strokeBorder(isSelected ? Color.clear : AnixColors.chipBorder, lineWidth: 1))
        .contentShape(Capsule())
        .animation(.easeInOut(duration: 0.15), value: isSelected)
    }
}
