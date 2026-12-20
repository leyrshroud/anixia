import Foundation
import AnixCore

/// Home («Главная») state: one cached `Paginator` per `HomeTabPreset` so switching tabs is
/// instant, plus the user-editable «Моя вкладка» filter.
@MainActor
final class CatalogViewModel: ObservableObject {
    private(set) var paginators: [HomeTabPreset: Paginator<Release>] = [:]
    private var myTabFilter: FilterRequest?

    init() {
        for preset in HomeTabPreset.allCases where preset != .myTab {
            paginators[preset] = Paginator(fetch: Self.fetch(for: preset.defaultFilter))
        }
        paginators[.myTab] = Paginator(fetch: Self.fetch(for: HomeTabPreset.myTab.defaultFilter))
    }

    func paginator(for preset: HomeTabPreset) -> Paginator<Release> {
        if let existing = paginators[preset] { return existing }
        let created = Paginator<Release>(fetch: Self.fetch(for: preset.defaultFilter))
        paginators[preset] = created
        return created
    }

    /// Re-targets «Моя вкладка» whenever the saved custom filter changes.
    func applyMyTabFilter(_ filter: FilterRequest) {
        guard filter != myTabFilter else { return }
        myTabFilter = filter
        paginator(for: .myTab).reset(fetch: Self.fetch(for: filter))
    }

    /// Clears cached «Моя вкладка» results when the custom tab is reset.
    func clearMyTab() {
        let fallback = HomeTabPreset.myTab.defaultFilter
        myTabFilter = fallback
        paginator(for: .myTab).reset(fetch: Self.fetch(for: fallback))
    }

    private static func fetch(for filter: FilterRequest) -> Paginator<Release>.Fetch {
        { client, page in
            try await client.filterReleases(filter, page: page, extendedMode: true)
        }
    }
}
