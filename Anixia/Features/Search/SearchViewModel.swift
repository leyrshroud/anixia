import SwiftUI
import AnixCore

@MainActor
final class SearchViewModel: ObservableObject {
    @Published var query = ""
    @Published private(set) var results: [Release] = []
    @Published private(set) var related: RelatedFranchise?
    @Published private(set) var isSearching = false
    @Published private(set) var isLoadingMore = false
    @Published private(set) var hasMore = false
    @Published private(set) var lastSearchedQuery = ""
    @Published var errorMessage: String?

    private var nextPage = 0
    private var generation = 0
    private var debounceTask: Task<Void, Never>?
    private var inFlightQuery: String?
    private weak var appState: AppState?

    private static let debounceNanoseconds: UInt64 = 350_000_000

    var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var hasSearched: Bool {
        !lastSearchedQuery.isEmpty
    }

    func bind(_ appState: AppState) {
        self.appState = appState
    }

    /// Called on every keystroke: debounces by 350 ms before hitting the API.
    func queryDidChange(_ newValue: String) {
        debounceTask?.cancel()
        let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            clearResults()
            return
        }
        guard trimmed != lastSearchedQuery, trimmed != inFlightQuery else { return }
        debounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: Self.debounceNanoseconds)
            guard !Task.isCancelled else { return }
            await self?.performSearch(trimmed, recordHistory: false)
        }
    }

    /// Immediate search (keyboard «Найти», tapping a recent chip).
    func submit() {
        debounceTask?.cancel()
        let trimmed = trimmedQuery
        guard !trimmed.isEmpty else { return }
        appState?.addSearchHistory(trimmed)
        if trimmed == lastSearchedQuery && !results.isEmpty { return }
        inFlightQuery = trimmed
        Task { [weak self] in
            await self?.performSearch(trimmed, recordHistory: false)
        }
    }

    func search(_ text: String) {
        query = text
        submit()
    }

    func refresh() async {
        let trimmed = trimmedQuery
        guard !trimmed.isEmpty else { return }
        await performSearch(trimmed, recordHistory: false)
    }

    func clearResults() {
        generation += 1
        debounceTask?.cancel()
        results = []
        related = nil
        hasMore = false
        isSearching = false
        isLoadingMore = false
        errorMessage = nil
        lastSearchedQuery = ""
        inFlightQuery = nil
        nextPage = 0
    }

    private func performSearch(_ text: String, recordHistory: Bool) async {
        guard let client = appState?.client else { return }
        generation += 1
        let token = generation
        isSearching = true
        errorMessage = nil
        inFlightQuery = text
        defer {
            if token == generation { inFlightQuery = nil }
        }
        do {
            let response = try await client.searchReleases(query: text, page: 0)
            guard token == generation else { return }
            results = Self.unique(response.releases)
            related = response.related
            hasMore = response.hasMorePages && !response.releases.isEmpty
            nextPage = 1
            lastSearchedQuery = text
            if recordHistory {
                appState?.addSearchHistory(text)
            }
        } catch {
            guard token == generation else { return }
            errorMessage = error.localizedDescription
            results = []
            related = nil
            hasMore = false
            lastSearchedQuery = text
        }
        isSearching = false
    }

    func loadMore() async {
        guard hasMore, !isSearching, !isLoadingMore, let client = appState?.client else { return }
        let token = generation
        let text = lastSearchedQuery
        let page = nextPage
        isLoadingMore = true
        do {
            let response = try await client.searchReleases(query: text, page: page)
            guard token == generation else { return }
            let known = Set(results.map(\.id))
            results.append(contentsOf: Self.unique(response.releases).filter { !known.contains($0.id) })
            hasMore = response.hasMorePages && !response.releases.isEmpty
            nextPage = page + 1
        } catch {
            guard token == generation else { return }
            hasMore = false
        }
        isLoadingMore = false
    }

    private static func unique(_ releases: [Release]) -> [Release] {
        var seen = Set<Int>()
        return releases.filter { seen.insert($0.id).inserted }
    }

    deinit {
        debounceTask?.cancel()
    }
}
