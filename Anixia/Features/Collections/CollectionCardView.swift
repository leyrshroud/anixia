import SwiftUI
import AnixCore

/// Stacked-cover collection card matching official Anixart v11 `item_collection.xml`.
struct CollectionCardView: View {
    let collection: AnimeCollection
    var width: CGFloat? = nil

    private var coverURL: String {
        if !collection.image.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return collection.image
        }
        return collection.releases.first?.image ?? ""
    }

    private var displayedReleaseCount: Int {
        collection.releaseCount > 0 ? collection.releaseCount : collection.releases.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            stackedCover
                .padding(.top, 8)

            VStack(alignment: .leading, spacing: 5) {
                Text(collection.title.isEmpty ? "Без названия" : collection.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(AnixColors.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                HStack(spacing: 6) {
                    if let creator = collection.creator, !creator.login.isEmpty {
                        AvatarView(urlString: creator.avatar, size: 18)
                        Text(creator.login)
                            .font(.system(size: 12.5))
                            .foregroundStyle(AnixColors.textSecondary)
                            .lineLimit(1)
                    }
                    if displayedReleaseCount > 0 {
                        if let creator = collection.creator, !creator.login.isEmpty {
                            Text("·")
                                .font(.system(size: 12.5))
                                .foregroundStyle(AnixColors.textTertiary)
                        }
                        Text("\(displayedReleaseCount) \(Self.releasesPlural(displayedReleaseCount))")
                            .font(.system(size: 12.5))
                            .foregroundStyle(AnixColors.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 2)
        }
        .frame(width: width)
        .contentShape(Rectangle())
    }

    private var stackedCover: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return ZStack(alignment: .top) {
            // Back stack card
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(AnixColors.surface.opacity(0.6))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(AnixColors.border, lineWidth: 1)
                )
                .padding(.horizontal, 16)
                .frame(height: 18)
                .offset(y: -8)

            // Middle stack card
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(AnixColors.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(AnixColors.border, lineWidth: 1)
                )
                .padding(.horizontal, 8)
                .frame(height: 18)
                .offset(y: -4)

            // Main 16:9 cover
            Color.clear
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .overlay {
                    if coverURL.isEmpty {
                        ZStack {
                            AnixColors.iconContainer.opacity(0.4)
                            Image(systemName: "rectangle.stack.fill")
                                .font(.system(size: 24))
                                .foregroundStyle(AnixColors.indicatorLabel.opacity(0.75))
                        }
                    } else {
                        AsyncPosterImage(urlString: coverURL)
                    }
                }
                .clipShape(shape)
                .overlay(shape.strokeBorder(AnixColors.border, lineWidth: 1))
                .overlay(alignment: .topTrailing) {
                    if collection.isPrivate {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(6)
                            .background(Color.black.opacity(0.62), in: Circle())
                            .padding(8)
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    if collection.favoritesCount > 0 || collection.commentCount > 0 {
                        HStack(spacing: 8) {
                            HStack(spacing: 3) {
                                Image(systemName: collection.isFavorite ? "bookmark.fill" : "bookmark")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(collection.isFavorite ? AnixColors.favoriteGold : .white.opacity(0.92))
                                Text(AnixFormat.compact(collection.favoritesCount))
                                    .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(.white.opacity(0.92))
                            }
                            if collection.commentCount > 0 {
                                HStack(spacing: 3) {
                                    Image(systemName: "bubble.left")
                                        .font(.system(size: 10.5, weight: .medium))
                                        .foregroundStyle(.white.opacity(0.92))
                                    Text(AnixFormat.compact(collection.commentCount))
                                        .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                                        .foregroundStyle(.white.opacity(0.92))
                                }
                            }
                        }
                        .padding(.horizontal, 8)
                        .frame(height: 24)
                        .background(Color.black.opacity(0.68), in: Capsule())
                        .padding(8)
                    }
                }
        }
    }

    private static func releasesPlural(_ count: Int) -> String {
        let mod100 = abs(count) % 100
        let mod10 = mod100 % 10
        if mod100 >= 11 && mod100 <= 19 { return "релизов" }
        switch mod10 {
        case 1: return "релиз"
        case 2, 3, 4: return "релиза"
        default: return "релизов"
        }
    }
}
