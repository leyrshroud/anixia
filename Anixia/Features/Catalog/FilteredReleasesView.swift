import SwiftUI
import AnixCore

/// Ad-hoc filtered catalog page (Discover «Топ» / «Фильтр»), with an editable filter.
struct FilteredReleasesView: View {
    let route: FilteredListRoute

    @EnvironmentObject private var appState: AppState
    @StateObject private var paginator: Paginator<Release>
    @State private var currentFilter: FilterRequest
    @State private var showFilters = false

    init(route: FilteredListRoute) {
        self.route = route
        self._currentFilter = State(initialValue: route.filter)
        self._paginator = StateObject(wrappedValue: Paginator(fetch: Self.fetch(for: route.filter)))
    }

    var body: some View {
        VStack(spacing: 0) {
            AnixNavHeader(title: route.title, subtitle: currentFilter.sort.title) {
                Button {
                    Haptics.tap()
                    showFilters = true
                } label: {
                    AnixHeaderIcon(
                        systemName: "slider.horizontal.3",
                        color: currentFilter.isEmpty ? AnixColors.textBody : AnixColors.indicatorLabel
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Изменить фильтр")
            }

            ScrollView {
                PaginatedReleaseGrid(paginator: paginator, emptyTitle: "Ничего не найдено")
                    .padding(.top, 8)
                    .padding(.bottom, 24)
            }
            .refreshable {
                await paginator.refresh(client: appState.client)
            }
        }
        .sheet(isPresented: $showFilters) {
            FiltersSheetView(title: "Фильтр", initial: currentFilter) { filter in
                currentFilter = filter
                paginator.reset(fetch: Self.fetch(for: filter))
            }
            .environmentObject(appState)
        }
    }

    private static func fetch(for filter: FilterRequest) -> Paginator<Release>.Fetch {
        { client, page in
            try await client.filterReleases(filter, page: page, extendedMode: true)
        }
    }
}
