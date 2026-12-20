import SwiftUI
import AnixCore

/// Dedicated Collections Hub screen pushed from Discover's «Коллекции» tile.
struct CollectionsHubView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.anixNavigator) private var navigator

    @State private var hub: CollectionHubResponse?
    @State private var isLoadingHub = false
    @StateObject private var paginator = Paginator<AnimeCollection> { client, page in
        try await client.collections(page: page, where: 1, sort: 1)
    }

    private let gridColumns = [
        GridItem(.flexible(), spacing: 12, alignment: .top),
        GridItem(.flexible(), spacing: 12, alignment: .top),
    ]

    var body: some View {
        VStack(spacing: 0) {
            AnixNavHeader(title: "Коллекции")

            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if let hub {
                        if !hub.weekly.isEmpty {
                            collectionRail(title: "Коллекции недели", items: hub.weekly)
                        }
                        if !hub.my.isEmpty {
                            collectionRail(title: "Мои коллекции", items: hub.my)
                        }
                        if !hub.recommended.isEmpty {
                            collectionRail(title: "Рекомендуемые", items: hub.recommended)
                        }
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        AnixSectionHeader("Все коллекции")

                        if paginator.items.isEmpty && (paginator.isLoading || !paginator.hasLoaded) {
                            LazyVGrid(columns: gridColumns, spacing: 16) {
                                ForEach(0..<6, id: \.self) { _ in
                                    VStack(alignment: .leading, spacing: 8) {
                                        SkeletonView(height: 105, cornerRadius: 14)
                                        SkeletonView(width: 120, height: 14, cornerRadius: 4)
                                    }
                                }
                            }
                            .padding(.horizontal, AnixLayout.horizontalPadding)
                        } else if paginator.items.isEmpty, let error = paginator.errorMessage {
                            EmptyStateView.error(error) {
                                Task { await paginator.refresh(client: appState.client) }
                            }
                        } else if paginator.items.isEmpty {
                            EmptyStateView(
                                systemImage: "rectangle.stack",
                                title: "Коллекции не найдены"
                            )
                        } else {
                            LazyVGrid(columns: gridColumns, spacing: 16) {
                                ForEach(paginator.items) { collection in
                                    Button {
                                        Haptics.tap()
                                        navigator.push(.collection(collection.id))
                                    } label: {
                                        CollectionCardView(collection: collection)
                                    }
                                    .buttonStyle(.plain)
                                    .onAppear {
                                        Task { await paginator.loadMoreIfNeeded(current: collection, client: appState.client) }
                                    }
                                }
                            }
                            .padding(.horizontal, AnixLayout.horizontalPadding)

                            PaginationFooter(
                                isLoading: paginator.isLoadingMore,
                                failed: paginator.loadMoreFailed
                            ) {
                                Task { await paginator.loadMore(client: appState.client) }
                            }
                        }
                    }
                }
                .padding(.top, 10)
                .padding(.bottom, 32)
            }
            .scrollIndicators(.hidden)
            .refreshable {
                await loadHub()
                await paginator.refresh(client: appState.client)
            }
        }
        .task {
            if hub == nil && !isLoadingHub {
                await loadHub()
            }
        }
        .task(id: PaginatorLoadKey(paginator)) {
            await paginator.loadIfNeeded(client: appState.client)
        }
    }

    private func loadHub() async {
        isLoadingHub = true
        hub = try? await appState.client.collectionHub()
        isLoadingHub = false
    }

    private func collectionRail(title: String, items: [AnimeCollection]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            AnixSectionHeader(title)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(items) { collection in
                        Button {
                            Haptics.tap()
                            navigator.push(.collection(collection.id))
                        } label: {
                            CollectionCardView(collection: collection, width: 172)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, AnixLayout.horizontalPadding)
                .padding(.top, 6)
            }
        }
    }
}
