import Foundation
import AnixCore

/// Generic page loader for any `PageableResponse` endpoint.
///
/// - Keeps items de-duplicated by `id`.
/// - Uses a generation token so stale responses (after a tab/filter switch) are dropped.
/// - Exposes mutation helpers for optimistic updates (votes, deletes, inserts).
@MainActor
final class Paginator<Item: Identifiable & Decodable & Sendable>: ObservableObject {
    typealias Fetch = (AnixClient, Int) async throws -> PageableResponse<Item>

    @Published private(set) var items: [Item] = []
    @Published private(set) var isLoading = false
    @Published private(set) var isLoadingMore = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var loadMoreFailed = false
    @Published private(set) var hasLoaded = false
    @Published private(set) var hasMore = true
    @Published private(set) var totalCount = 0

    private var nextPage = 0
    private var generation = 0
    private var fetch: Fetch

    init(fetch: @escaping Fetch) {
        self.fetch = fetch
    }

    /// Drops everything (optionally swapping the endpoint) so the next `loadIfNeeded` starts fresh.
    func reset(fetch newFetch: Fetch? = nil) {
        generation += 1
        if let newFetch { fetch = newFetch }
        items = []
        nextPage = 0
        hasLoaded = false
        hasMore = true
        isLoading = false
        isLoadingMore = false
        errorMessage = nil
        loadMoreFailed = false
        totalCount = 0
    }

    func loadIfNeeded(client: AnixClient) async {
        guard !hasLoaded, !isLoading else { return }
        await loadFirstPage(client: client)
    }

    func refresh(client: AnixClient) async {
        await loadFirstPage(client: client)
    }

    private func loadFirstPage(client: AnixClient) async {
        generation += 1
        let token = generation
        isLoading = true
        errorMessage = nil
        loadMoreFailed = false
        do {
            let response = try await fetch(client, 0)
            guard token == generation else { return }
            items = Self.dedupe(response.content)
            nextPage = 1
            totalCount = max(response.totalCount, items.count)
            hasMore = !items.isEmpty && Self.morePagesExpected(response)
            hasLoaded = true
            isLoading = false
        } catch {
            guard token == generation else { return }
            isLoading = false
            if Self.isCancellation(error) { return }
            errorMessage = error.localizedDescription
            hasLoaded = true
        }
    }

    /// Triggers the next page when `item` is among the last few loaded.
    func loadMoreIfNeeded(current item: Item, client: AnixClient) async {
        guard hasLoaded, hasMore, !isLoading, !isLoadingMore, !loadMoreFailed else { return }
        guard let index = items.firstIndex(where: { $0.id == item.id }), index >= items.count - 6 else { return }
        await loadMore(client: client)
    }

    func loadMore(client: AnixClient) async {
        guard hasMore, !isLoading, !isLoadingMore else { return }
        let token = generation
        isLoadingMore = true
        loadMoreFailed = false
        do {
            let response = try await fetch(client, nextPage)
            guard token == generation else { return }
            let existing = Set(items.map(\.id))
            let fresh = response.content.filter { !existing.contains($0.id) }
            items.append(contentsOf: fresh)
            nextPage += 1
            hasMore = !fresh.isEmpty && Self.morePagesExpected(response)
            isLoadingMore = false
        } catch {
            guard token == generation else { return }
            isLoadingMore = false
            if !Self.isCancellation(error) {
                loadMoreFailed = true
            }
        }
    }

    // MARK: Optimistic mutations

    func replace(_ item: Item) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[index] = item
    }

    func remove(id: Item.ID) {
        items.removeAll { $0.id == id }
        totalCount = max(0, totalCount - 1)
    }

    /// Puts an item back at its old position (undo of `remove` when the request failed).
    func restore(_ item: Item, at index: Int) {
        guard !items.contains(where: { $0.id == item.id }) else { return }
        items.insert(item, at: min(max(index, 0), items.count))
        totalCount += 1
    }

    func prepend(_ item: Item) {
        items.removeAll { $0.id == item.id }
        items.insert(item, at: 0)
        totalCount += 1
    }

    // MARK: Helpers

    private static func dedupe(_ list: [Item]) -> [Item] {
        var seen = Set<Item.ID>()
        return list.filter { seen.insert($0.id).inserted }
    }

    private static func morePagesExpected(_ response: PageableResponse<Item>) -> Bool {
        if response.totalPageCount > 1 {
            return response.currentPage + 1 < response.totalPageCount
        }
        // Some endpoints omit paging metadata: keep going while pages look full.
        return response.content.count >= 20
    }

    private static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if let urlError = error as? URLError, urlError.code == .cancelled { return true }
        return false
    }
}
