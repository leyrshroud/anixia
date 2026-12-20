import SwiftUI
import AnixCore

/// Compact horizontal release row (franchise lists, search history, profile history):
/// `56×84` poster, bold title, category · year line and the card subtitle.
struct ReleaseRowView: View {
    let release: Release
    var isCurrent: Bool = false

    private var metaLine: String {
        var parts: [String] = []
        if let category = release.category?.name, !category.isEmpty { parts.append(category) }
        if !release.year.isEmpty { parts.append(release.year) }
        if let season = release.seasonDisplayName, release.year.isEmpty { parts.append(season) }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 12) {
            AsyncPosterImage(urlString: release.image)
                .frame(width: 56, height: 84)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(AnixColors.border, lineWidth: 1)
                )

            VStack(alignment: .leading, spacing: 4) {
                Text(release.displayTitle)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(AnixColors.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                if !metaLine.isEmpty {
                    Text(metaLine)
                        .font(.system(size: 13))
                        .foregroundStyle(AnixColors.textSecondary)
                        .lineLimit(1)
                }
                HStack(spacing: 6) {
                    Text(release.posterCardSubtitle)
                        .font(.system(size: 13))
                        .foregroundStyle(AnixColors.textSecondary)
                        .lineLimit(1)
                    if let type = release.bookmarkType {
                        Text(type.title)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(type.bubbleTextColor)
                            .padding(.horizontal, 8)
                            .frame(height: 18)
                            .background(type.bubbleColor, in: Capsule())
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if isCurrent {
                Text("Вы здесь")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(AnixColors.indicatorLabel)
                    .padding(.horizontal, 8)
                    .frame(height: 22)
                    .background(AnixColors.indicator, in: Capsule())
            } else {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AnixColors.textTertiary)
            }
        }
        .padding(10)
        .background(isCurrent ? AnixColors.indicator.opacity(0.35) : AnixColors.surfaceBlock,
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .contentShape(Rectangle())
    }
}
