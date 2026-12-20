import SwiftUI

/// Pulsing placeholder modifier used by every skeleton shape.
struct SkeletonPulse: ViewModifier {
    @State private var isDimmed = false

    func body(content: Content) -> some View {
        content
            .opacity(isDimmed ? 0.45 : 1)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                    isDimmed = true
                }
            }
    }
}

extension View {
    func skeletonPulse() -> some View {
        modifier(SkeletonPulse())
    }
}

/// A single rounded skeleton block.
struct SkeletonView: View {
    var width: CGFloat? = nil
    var height: CGFloat? = nil
    var cornerRadius: CGFloat = 8

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(AnixColors.surface)
            .frame(width: width, height: height)
            .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
            .skeletonPulse()
            .accessibilityHidden(true)
    }
}

/// Skeleton for `ReleasePosterCard`: 2:3 poster + two text lines.
struct SkeletonCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(AnixColors.surface)
                .aspectRatio(AnixLayout.posterAspectRatio, contentMode: .fit)
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(AnixColors.surface)
                .frame(height: 12)
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(AnixColors.surface)
                .frame(width: 60, height: 10)
        }
        .skeletonPulse()
        .accessibilityHidden(true)
    }
}

/// 3-column skeleton grid used while the first page is loading.
struct SkeletonGrid: View {
    var count: Int = 12

    var body: some View {
        LazyVGrid(columns: AnixLayout.posterColumns, spacing: AnixLayout.gridVerticalSpacing) {
            ForEach(0..<count, id: \.self) { _ in
                SkeletonCard()
            }
        }
        .padding(.horizontal, AnixLayout.horizontalPadding)
        .accessibilityLabel("Загрузка")
    }
}

/// Horizontal skeleton rail.
struct SkeletonRail: View {
    var itemWidth: CGFloat = AnixLayout.railCardWidth
    var count: Int = 5

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(0..<count, id: \.self) { _ in
                    SkeletonCard()
                        .frame(width: itemWidth)
                }
            }
            .padding(.horizontal, AnixLayout.horizontalPadding)
        }
        .disabled(true)
    }
}

/// Skeleton for a comment row.
struct SkeletonCommentRow: View {
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Circle()
                .fill(AnixColors.surface)
                .frame(width: 42, height: 42)
            VStack(alignment: .leading, spacing: 8) {
                SkeletonView(width: 120, height: 12, cornerRadius: 4)
                SkeletonView(height: 12, cornerRadius: 4)
                SkeletonView(width: 180, height: 12, cornerRadius: 4)
            }
        }
        .padding(.horizontal, AnixLayout.horizontalPadding)
        .padding(.vertical, 12)
        .skeletonPulse()
    }
}
