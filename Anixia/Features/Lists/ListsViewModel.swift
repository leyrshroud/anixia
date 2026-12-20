import Foundation
import AnixCore

/// Tabs of «Закладки» matching official Anixart v11 (`fragment_bookmark_tabs.xml`).
enum BookmarkTab: String, CaseIterable, Identifiable, Hashable {
    case collections
    case history
    case favorites
    case watching
    case inPlans
    case completed
    case holdOn
    case dropped

    var id: String { rawValue }

    var title: String {
        switch self {
        case .collections: return "Коллекции"
        case .history: return "История"
        case .favorites: return "Избранное"
        case .watching: return "Смотрю"
        case .inPlans: return "В планах"
        case .completed: return "Просмотрено"
        case .holdOn: return "Отложено"
        case .dropped: return "Брошено"
        }
    }

    var bookmarkType: BookmarkType? {
        switch self {
        case .watching: return .watching
        case .inPlans: return .inPlans
        case .completed: return .completed
        case .holdOn: return .holdOn
        case .dropped: return .dropped
        case .collections, .favorites, .history: return nil
        }
    }

    /// Same symbols as the release page: the bookmark tile is «Избранное», status tiles keep their own icons.
    var emptyIcon: String {
        switch self {
        case .collections: return "square.on.square"
        case .history: return "clock.arrow.circlepath"
        case .favorites: return "bookmark"
        default: return bookmarkType.map { $0.systemImage.replacingOccurrences(of: ".fill", with: "") } ?? "bookmark"
        }
    }

    var emptyMessage: String {
        switch self {
        case .collections: return "Создавайте свои коллекции или добавляйте чужие в избранное"
        case .favorites: return "Добавляйте релизы в избранное кнопкой с закладкой на странице релиза"
        case .history: return "Здесь появятся релизы, которые вы смотрели"
        default: return "Добавьте релиз в этот список кнопкой «В список» на его странице"
        }
    }
}

extension BookmarkSortType {
    /// Compact label matching official `item_extra_bookmarks.xml` pill (`По добавлению`, `По году`, `По названию`).
    var shortTitle: String {
        switch self {
        case .newToOldAddTime, .oldToNewAddTime: return "По добавлению"
        case .newToOldYear, .oldToNewYear: return "По году"
        case .alphabetAToZ, .alphabetZToA: return "По названию"
        }
    }
}

@MainActor
final class ListsViewModel: ObservableObject {
    @Published private(set) var sort: BookmarkSortType = .newToOldAddTime
    @Published private(set) var myCollections: [AnimeCollection] = []
    @Published private(set) var isLoadingMyCollections = false
    @Published private(set) var isPickingRandom = false

    let favoriteCollectionsPaginator = Paginator<AnimeCollection> { client, page in
        try await client.favoriteCollections(page: page)
    }

    private var paginators: [BookmarkTab: Paginator<Release>] = [:]
    private var loadedMyCollectionsProfileId: Int?

    func paginator(for tab: BookmarkTab) -> Paginator<Release> {
        if let existing = paginators[tab] { return existing }
        let created = Paginator<Release>(fetch: fetch(for: tab, sort: sort))
        paginators[tab] = created
        return created
    }

    func setSort(_ newSort: BookmarkSortType) {
        guard newSort != sort else { return }
        sort = newSort
        for (tab, paginator) in paginators {
            paginator.reset(fetch: fetch(for: tab, sort: newSort))
        }
    }

    func loadMyCollectionsIfNeeded(profileId: Int?, client: AnixClient) async {
        guard let profileId, profileId > 0 else {
            myCollections = []
            loadedMyCollectionsProfileId = nil
            return
        }
        guard profileId != loadedMyCollectionsProfileId || myCollections.isEmpty, !isLoadingMyCollections else { return }
        await loadMyCollections(profileId: profileId, client: client)
    }

    func loadMyCollections(profileId: Int, client: AnixClient) async {
        guard profileId > 0 else { return }
        isLoadingMyCollections = true
        defer { isLoadingMyCollections = false }
        if let res = try? await client.profileCollections(profileId: profileId, page: 0) {
            myCollections = res.content
            loadedMyCollectionsProfileId = profileId
        }
    }

    func pickRandomRelease(for tab: BookmarkTab, profileId: Int?, client: AnixClient) async -> Release? {
        guard !isPickingRandom else { return nil }
        isPickingRandom = true
        defer { isPickingRandom = false }

        do {
            if tab == .favorites {
                return try await client.randomFavoriteRelease(extendedMode: true)
            }
            if let status = tab.bookmarkType, let profileId, profileId > 0 {
                return try await client.randomProfileListRelease(profileId: profileId, status: status, extendedMode: true)
            }
        } catch {
            // Fall through to local random pick from loaded items
        }
        return paginator(for: tab).items.randomElement()
    }

    // MARK: Long-press actions (Anixart v11 texts)

    /// Removes the release from the tab's list: history, favorites or a status list.
    /// Returns the toast text; throws (and puts the card back) when the server refuses.
    func remove(_ release: Release, from tab: BookmarkTab, client: AnixClient) async throws -> String {
        let list = paginator(for: tab)
        let index = list.items.firstIndex(where: { $0.id == release.id }) ?? 0
        list.remove(id: release.id)
        do {
            switch tab {
            case .history:
                try await client.deleteHistory(releaseId: release.id)
                return "Удалено из истории просмотра"
            case .favorites:
                try await client.removeFavorite(releaseId: release.id)
                return "Удалено из избранного"
            default:
                guard let status = tab.bookmarkType else { return "" }
                try await client.removeFromBookmarkList(releaseId: release.id, status: status)
                return "Удалено из списка «\(status.title)»"
            }
        } catch {
            list.restore(release, at: index)
            throw error
        }
    }

    /// Moves the release to another status list (a release lives in one list at a time,
    /// so adding it to the new one is enough, as on the release page).
    func move(_ release: Release, from tab: BookmarkTab, to status: BookmarkType, client: AnixClient) async throws -> String {
        let list = paginator(for: tab)
        let index = list.items.firstIndex(where: { $0.id == release.id }) ?? 0
        list.remove(id: release.id)
        do {
            try await client.addToBookmarkList(releaseId: release.id, status: status)
        } catch {
            list.restore(release, at: index)
            throw error
        }
        // The target list reloads with the release the next time it is opened.
        if let target = BookmarkTab.allCases.first(where: { $0.bookmarkType == status }),
           let targetList = paginators[target] {
            targetList.reset()
        }
        return "Перенесено в «\(status.title)»"
    }

    /// Drops every cached list (sign-in / sign-out).
    func resetAll() {
        for (tab, paginator) in paginators {
            paginator.reset(fetch: fetch(for: tab, sort: sort))
        }
        myCollections = []
        favoriteCollectionsPaginator.reset()
    }

    private func fetch(for tab: BookmarkTab, sort: BookmarkSortType) -> Paginator<Release>.Fetch {
        switch tab {
        case .favorites:
            return { client, page in try await client.favorites(page: page, sort: sort) }
        case .history:
            return { client, page in try await client.history(page: page) }
        default:
            let status = tab.bookmarkType ?? .watching
            return { client, page in try await client.bookmarkList(status: status, page: page, sort: sort) }
        }
    }
}
