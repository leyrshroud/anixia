import Foundation
import AnixCore

/// «Обзор» (Discover) data: hub sections, weekly collections and weekly comments.
@MainActor
final class OverviewViewModel: ObservableObject {
    @Published private(set) var interesting: [InterestingItem] = []
    @Published private(set) var watching: [Release] = []
    @Published private(set) var discussing: [Release] = []
    @Published private(set) var recommendations: [Release] = []
    @Published private(set) var weeklyCollections: [AnimeCollection] = []
    @Published private(set) var weeklyComments: [ReleaseComment] = []
    @Published private(set) var isLoading = false
    @Published private(set) var hasLoaded = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var isRandomLoading = false

    var isEmpty: Bool {
        interesting.isEmpty && watching.isEmpty && discussing.isEmpty
            && recommendations.isEmpty && weeklyCollections.isEmpty && weeklyComments.isEmpty
    }

    func loadIfNeeded(client: AnixClient) async {
        guard !hasLoaded, !isLoading else { return }
        await load(client: client)
    }

    func load(client: AnixClient) async {
        isLoading = true
        errorMessage = nil

        async let hubTask = try? client.discoverHub()
        async let collectionsTask = try? client.collectionHub()
        async let commentsTask = try? client.discoverCommentsWeek()
        let (hub, collectionHub, comments) = await (hubTask, collectionsTask, commentsTask)

        if let hub {
            interesting = hub.interesting.filter { !$0.isHidden }
            watching = hub.watching
            discussing = hub.discussing
            recommendations = hub.recommendations
        } else {
            // Hub unavailable: fall back to the individual Discover endpoints.
            async let interestingTask = try? client.discoverInteresting()
            async let watchingTask = try? client.discoverWatching(page: 0)
            async let discussingTask = try? client.discoverDiscussing()
            async let recommendationsTask = try? client.discoverRecommendations(page: 0)
            let (i, w, d, r) = await (interestingTask, watchingTask, discussingTask, recommendationsTask)
            interesting = (i?.content ?? []).filter { !$0.isHidden }
            watching = w?.content ?? []
            discussing = d?.content ?? []
            recommendations = r?.content ?? []
        }

        if let collectionHub {
            weeklyCollections = collectionHub.weekly.isEmpty ? collectionHub.recommended : collectionHub.weekly
        }
        if let comments {
            weeklyComments = comments
        }

        if isEmpty {
            errorMessage = "Сервер не вернул данные. Проверьте соединение или смените зеркало API в настройках."
        }
        isLoading = false
        hasLoaded = true
    }

    /// Fetches a random release id for the «Случайное» tile.
    func randomReleaseId(client: AnixClient) async -> Int? {
        guard !isRandomLoading else { return nil }
        isRandomLoading = true
        defer { isRandomLoading = false }
        return try? await client.randomRelease().id
    }
}
