import SwiftUI
import AnixCore

// MARK: - Poster card (`item_release_card.xml`)

/// Official v11 grid card: clean 2:3 poster (radius 16, hairline rim, **no rating chip**),
/// optional status bubble overlapping the poster's bottom edge, 2-line title and a
/// `12 эп · 4.7` subtitle with a tiny gold star only for favorites.
struct ReleasePosterCard: View {
    let release: Release
    var width: CGFloat? = nil
    var showsStatus: Bool = true

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            poster
                .padding(.bottom, 12)

            Text(release.displayTitle)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(AnixColors.textPrimary)
                .multilineTextAlignment(.leading)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 4) {
                Text(release.posterCardSubtitle)
                    .font(.system(size: 13))
                    .foregroundStyle(AnixColors.textSecondary)
                    .lineLimit(1)
                if release.isFavorite {
                    Image(systemName: "star.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(AnixColors.favoriteGold)
                        .accessibilityLabel("В избранном")
                }
            }
            .padding(.top, 2)
        }
        .frame(width: width)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var poster: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return Color.clear
            .aspectRatio(AnixLayout.posterAspectRatio, contentMode: .fit)
            .overlay(AsyncPosterImage(urlString: release.image))
            .clipShape(shape)
            .overlay(shape.strokeBorder(AnixColors.border, lineWidth: 1))
            .overlay(alignment: .bottom) {
                if showsStatus, let type = release.bookmarkType {
                    StatusBubble(type: type)
                        .offset(y: 10)
                }
            }
    }
}

/// `ReleasePosterCard` wrapped in a navigation link to the release page.
struct ReleaseCardLink: View {
    let release: Release
    var width: CGFloat? = nil

    var body: some View {
        NavigationLink(value: AppRoute.release(release.id)) {
            ReleasePosterCard(release: release, width: width)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - List row (`item_release.xml`)

/// «Списком» row from the official v11 list mode: `104×156` poster with the status bubble,
/// 2-line title, `episodes · rating ★` line and up to 4 lines of description.
struct ReleaseListRow: View {
    let release: Release

    private var descriptionText: String {
        HTMLText.plain(release.description).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            poster

            VStack(alignment: .leading, spacing: 4) {
                Text(release.displayTitle)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(AnixColors.textPrimary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 4) {
                    Text(release.posterCardSubtitle)
                        .font(.system(size: 14))
                        .foregroundStyle(AnixColors.textSecondary)
                        .lineLimit(1)
                    if release.grade > 0 {
                        Image(systemName: "star.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(AnixColors.textSecondary)
                    }
                    if release.isFavorite {
                        Image(systemName: "bookmark.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(AnixColors.favoriteGold)
                            .accessibilityLabel("В избранном")
                    }
                }

                if !descriptionText.isEmpty {
                    Text(descriptionText)
                        .font(.system(size: 13.5))
                        .foregroundStyle(AnixColors.textSecondary.opacity(0.85))
                        .lineSpacing(2)
                        .lineLimit(4)
                        .multilineTextAlignment(.leading)
                        .padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, AnixLayout.horizontalPadding)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var poster: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return AsyncPosterImage(urlString: release.image)
            .frame(width: 104, height: 156)
            .clipShape(shape)
            .overlay(shape.strokeBorder(AnixColors.border, lineWidth: 1))
            .overlay(alignment: .bottom) {
                if let type = release.bookmarkType {
                    StatusBubble(type: type)
                        .offset(y: 10)
                }
            }
            .padding(.bottom, release.bookmarkType == nil ? 0 : 10)
    }
}

struct ReleaseListRowLink: View {
    let release: Release

    var body: some View {
        NavigationLink(value: AppRoute.release(release.id)) {
            ReleaseListRow(release: release)
        }
        .buttonStyle(.plain)
    }
}

/// Skeleton for the list mode.
struct SkeletonReleaseList: View {
    var rows = 5

    var body: some View {
        VStack(spacing: 16) {
            ForEach(0..<rows, id: \.self) { _ in
                HStack(alignment: .top, spacing: 14) {
                    SkeletonView(width: 104, height: 156, cornerRadius: 16)
                    VStack(alignment: .leading, spacing: 8) {
                        SkeletonView(width: 190, height: 16, cornerRadius: 4)
                        SkeletonView(width: 120, height: 13, cornerRadius: 4)
                        SkeletonView(height: 12, cornerRadius: 4).padding(.top, 6)
                        SkeletonView(height: 12, cornerRadius: 4)
                        SkeletonView(width: 150, height: 12, cornerRadius: 4)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, AnixLayout.horizontalPadding)
            }
        }
        .padding(.top, 8)
    }
}

// MARK: - Horizontal rail

/// Horizontal carousel of `112pt` poster cards (Discover sections, recommendations).
struct ReleaseRail: View {
    let releases: [Release]
    var cardWidth: CGFloat = AnixLayout.railCardWidth

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 10) {
                ForEach(releases) { release in
                    ReleaseCardLink(release: release, width: cardWidth)
                }
            }
            .padding(.horizontal, AnixLayout.horizontalPadding)
        }
    }
}

// MARK: - Paginated 3-column grid

/// 3-column grid driven by a `Paginator<Release>`: skeleton on first load, error / empty
/// states, infinite scrolling with a retry footer. Pull-to-refresh is owned by the parent
/// `ScrollView` (call `paginator.refresh`).
struct PaginatedReleaseGrid: View {
    @ObservedObject var paginator: Paginator<Release>
    var emptyIcon: String = "square.stack.3d.up"
    var emptyTitle: String = "Здесь пока пусто"
    var emptyMessage: String? = nil
    /// Long-press menu of a release (Закладки: remove, move to another list).
    var itemMenu: ((Release) -> AnyView)? = nil

    @EnvironmentObject private var appState: AppState

    private var viewType: ReleaseViewType { appState.settings.appearance.releaseViewType }

    var body: some View {
        Group {
            if paginator.items.isEmpty && (paginator.isLoading || !paginator.hasLoaded) {
                if viewType == .list {
                    SkeletonReleaseList()
                } else {
                    SkeletonGrid()
                }
            } else if paginator.items.isEmpty, let error = paginator.errorMessage {
                EmptyStateView.error(error) {
                    Task { await paginator.refresh(client: appState.client) }
                }
            } else if paginator.items.isEmpty {
                EmptyStateView(systemImage: emptyIcon, title: emptyTitle, message: emptyMessage)
            } else {
                VStack(spacing: 0) {
                    if viewType == .list {
                        LazyVStack(spacing: 8) {
                            ForEach(paginator.items) { release in
                                ReleaseListRowLink(release: release)
                                    .modifier(ReleaseItemMenuModifier(menu: itemMenu.map { $0(release) }))
                                    .onAppear {
                                        Task { await paginator.loadMoreIfNeeded(current: release, client: appState.client) }
                                    }
                            }
                        }
                    } else {
                        LazyVGrid(columns: AnixLayout.posterColumns, spacing: AnixLayout.gridVerticalSpacing) {
                            ForEach(paginator.items) { release in
                                ReleaseCardLink(release: release)
                                    .modifier(ReleaseItemMenuModifier(menu: itemMenu.map { $0(release) }))
                                    .onAppear {
                                        Task { await paginator.loadMoreIfNeeded(current: release, client: appState.client) }
                                    }
                            }
                        }
                        .padding(.horizontal, AnixLayout.horizontalPadding)
                    }

                    PaginationFooter(
                        isLoading: paginator.isLoadingMore,
                        failed: paginator.loadMoreFailed
                    ) {
                        Task { await paginator.loadMore(client: appState.client) }
                    }
                }
            }
        }
        .task(id: PaginatorLoadKey(paginator)) {
            await paginator.loadIfNeeded(client: appState.client)
        }
    }
}

/// Adds the long-press menu only when there is one (a plain card otherwise).
private struct ReleaseItemMenuModifier: ViewModifier {
    let menu: AnyView?

    func body(content: Content) -> some View {
        if let menu {
            content
                .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 12, style: .continuous))
                .contextMenu { menu }
        } else {
            content
        }
    }
}

/// `.task(id:)` key that re-fires when the paginator object changes **or** is reset.
struct PaginatorLoadKey: Hashable {
    let object: ObjectIdentifier
    let hasLoaded: Bool

    @MainActor
    init<Item: Identifiable & Decodable & Sendable>(_ paginator: Paginator<Item>) {
        self.object = ObjectIdentifier(paginator)
        self.hasLoaded = paginator.hasLoaded
    }
}

/// Spinner / retry row shown under paginated lists.
struct PaginationFooter: View {
    let isLoading: Bool
    let failed: Bool
    let retry: () -> Void

    var body: some View {
        Group {
            if isLoading {
                ProgressView()
                    .tint(AnixColors.textSecondary)
            } else if failed {
                Button {
                    Haptics.tap()
                    retry()
                } label: {
                    Label("Повторить загрузку", systemImage: "arrow.clockwise")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(AnixColors.indicatorLabel)
                        .padding(.horizontal, 16)
                        .frame(height: 36)
                        .background(AnixColors.indicator, in: Capsule())
                }
                .buttonStyle(.plain)
            } else {
                Color.clear
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 56)
    }
}
