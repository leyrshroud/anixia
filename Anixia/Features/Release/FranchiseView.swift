import SwiftUI
import AnixCore

struct FranchiseRoute: Hashable {
    let relatedId: Int
    let currentReleaseId: Int
    let name: String
    let totalCount: Int
}

/// One release on the franchise timeline: rail with a dot, poster, title and «category · year».
/// The release the user came from is marked «Вы здесь» and is not a link.
struct FranchiseTimelineRow: View {
    let release: Release
    let isCurrent: Bool
    var isFirst = false
    var isLast = false

    var body: some View {
        if isCurrent {
            content
        } else {
            NavigationLink(value: AppRoute.release(release.id)) {
                content
            }
            .buttonStyle(.plain)
        }
    }

    private var content: some View {
        HStack(spacing: 0) {
            ZStack {
                VStack(spacing: 0) {
                    Rectangle()
                        .fill(isFirst ? Color.clear : AnixColors.separator)
                        .frame(width: 2)
                    Rectangle()
                        .fill(isLast ? Color.clear : AnixColors.separator)
                        .frame(width: 2)
                }
                Circle()
                    .fill(isCurrent ? AnixColors.textPrimary : AnixColors.textSecondary)
                    .frame(width: isCurrent ? 9 : 6, height: isCurrent ? 9 : 6)
            }
            .frame(width: 34, height: 92)

            AsyncPosterImage(urlString: release.image)
                .frame(width: 48, height: 72)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(AnixColors.border, lineWidth: 1)
                )

            VStack(alignment: .leading, spacing: 3) {
                Text(release.displayTitle)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(AnixColors.textPrimary)
                    .lineLimit(2)
                if !meta.isEmpty {
                    Text(meta)
                        .font(.system(size: 13))
                        .foregroundStyle(AnixColors.textSecondary)
                }
            }
            .padding(.leading, 14)
            .frame(maxWidth: .infinity, alignment: .leading)

            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(AnixColors.textTertiary)
                .padding(.trailing, 14)
                .opacity(isCurrent ? 0 : 1)
        }
        .contentShape(Rectangle())
    }

    private var meta: String {
        let kind = isCurrent ? "Вы здесь" : release.category?.name
        return [kind, release.year.isEmpty ? nil : release.year]
            .compactMap { $0 }
            .joined(separator: " · ")
    }
}

/// Full-list row: bigger poster, episodes and rating, season and type tags, a short description.
struct FranchiseDetailedRow: View {
    let release: Release
    let isCurrent: Bool
    var isFirst = false
    var isLast = false

    private static let posterSize = CGSize(width: 84, height: 126)
    private static let verticalPadding: CGFloat = 12

    var body: some View {
        if isCurrent {
            content
        } else {
            NavigationLink(value: AppRoute.release(release.id)) {
                content
            }
            .buttonStyle(.plain)
        }
    }

    private var content: some View {
        HStack(alignment: .top, spacing: 14) {
            AsyncPosterImage(urlString: release.image)
                .frame(width: Self.posterSize.width, height: Self.posterSize.height)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(AnixColors.border, lineWidth: 1)
                )

            VStack(alignment: .leading, spacing: 6) {
                Text(release.displayTitle)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(AnixColors.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                HStack(spacing: 4) {
                    Text(release.posterCardSubtitle)
                        .font(.system(size: 14))
                        .foregroundStyle(AnixColors.textSecondary)
                        .lineLimit(1)
                    if release.grade > 0 && !release.isAnnouncedRelease {
                        Image(systemName: "star.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(AnixColors.textSecondary)
                    }
                }

                if !tags.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(tags, id: \.self) { tag in
                            Text(tag)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(isCurrent ? AnixColors.indicatorLabel : AnixColors.textBody)
                                .lineLimit(1)
                                .padding(.horizontal, 9)
                                .frame(height: 24)
                                .background(
                                    isCurrent ? AnixColors.indicator : AnixColors.surface,
                                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                                )
                        }
                    }
                }

                if !descriptionText.isEmpty {
                    Text(descriptionText)
                        .font(.system(size: 13))
                        .foregroundStyle(AnixColors.textSecondary.opacity(0.85))
                        .lineSpacing(1.5)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(AnixColors.textTertiary)
                .frame(height: Self.posterSize.height)
                .opacity(isCurrent ? 0 : 1)
        }
        .padding(.vertical, Self.verticalPadding)
        .padding(.trailing, 14)
        .padding(.leading, 34)
        .background(alignment: .leading) { rail }
        .background(isCurrent ? AnixColors.indicator.opacity(0.18) : Color.clear)
        .contentShape(Rectangle())
    }

    /// Timeline line through the row with a dot level with the poster's middle.
    private var rail: some View {
        let dotY = Self.verticalPadding + Self.posterSize.height / 2
        let dot: CGFloat = isCurrent ? 9 : 6
        return VStack(spacing: 0) {
            Rectangle()
                .fill(isFirst ? Color.clear : AnixColors.separator)
                .frame(width: 2, height: dotY)
            Rectangle()
                .fill(isLast ? Color.clear : AnixColors.separator)
                .frame(width: 2)
                .frame(maxHeight: .infinity)
        }
        .overlay(alignment: .top) {
            Circle()
                .fill(isCurrent ? AnixColors.textPrimary : AnixColors.textSecondary)
                .frame(width: dot, height: dot)
                .offset(y: dotY - dot / 2)
        }
        .frame(width: 34)
    }

    private var tags: [String] {
        var result: [String] = []
        if !release.isAnnouncedRelease, !release.year.isEmpty {
            if let season = release.seasonDisplayName?.lowercased() {
                result.append("\(season) \(release.year) г.")
            } else {
                result.append("\(release.year) г.")
            }
        }
        if let category = release.category?.name, !category.isEmpty {
            result.append(category)
        }
        return result
    }

    private var descriptionText: String {
        HTMLText.plain(release.description).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// «Все N частей»: the whole franchise as one timeline, loaded page by page.
struct FranchiseView: View {
    let route: FranchiseRoute

    @EnvironmentObject private var appState: AppState
    @StateObject private var paginator: Paginator<Release>

    init(route: FranchiseRoute) {
        self.route = route
        let relatedId = route.relatedId
        self._paginator = StateObject(wrappedValue: Paginator { client, page in
            try await client.relatedReleases(relatedId: relatedId, page: page)
        })
    }

    var body: some View {
        VStack(spacing: 0) {
            AnixNavHeader(title: "Связанные релизы", subtitle: subtitle)

            ScrollView {
                content
                    .padding(.horizontal, AnixLayout.horizontalPadding)
                    .padding(.top, 8)
                    .padding(.bottom, 24)
                    .anixReadableWidth()
            }
            .refreshable {
                await paginator.refresh(client: appState.client)
            }
        }
        .task(id: PaginatorLoadKey(paginator)) {
            await paginator.loadIfNeeded(client: appState.client)
        }
    }

    private var subtitle: String? {
        let count = max(paginator.totalCount, route.totalCount)
        guard count > 0 else { return nil }
        return "\(count) \(AnixFormat.plural(count, "часть", "части", "частей"))"
    }

    @ViewBuilder
    private var content: some View {
        if !paginator.hasLoaded && paginator.items.isEmpty {
            ProgressView()
                .tint(AnixColors.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
        } else if paginator.items.isEmpty, let error = paginator.errorMessage {
            EmptyStateView.error(error) {
                Task { await paginator.refresh(client: appState.client) }
            }
        } else if paginator.items.isEmpty {
            EmptyStateView(systemImage: "film.stack", title: "Других частей нет")
        } else {
            VStack(spacing: 0) {
                LazyVStack(spacing: 0) {
                    ForEach(Array(paginator.items.enumerated()), id: \.element.id) { index, release in
                        FranchiseDetailedRow(
                            release: release,
                            isCurrent: release.id == route.currentReleaseId,
                            isFirst: index == 0,
                            isLast: index == paginator.items.count - 1 && !paginator.hasMore
                        )
                        .onAppear {
                            Task { await paginator.loadMoreIfNeeded(current: release, client: appState.client) }
                        }
                    }
                }
                .background(AnixColors.card)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(AnixColors.border, lineWidth: 1)
                )

                PaginationFooter(
                    isLoading: paginator.isLoadingMore,
                    failed: paginator.loadMoreFailed
                ) {
                    Task { await paginator.loadMore(client: appState.client) }
                }
            }
        }
    }
}
