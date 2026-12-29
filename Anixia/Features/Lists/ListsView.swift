import SwiftUI
import AnixCore

/// «Закладки»: shared header, floating tabs bar, the collections tab and release lists
/// with a `N всего | По добавлению ⌄ | 🔀` toolbar row.
struct ListsView: View {
    let reselectSignal: Int

    @EnvironmentObject private var appState: AppState
    @Environment(\.anixNavigator) private var navigator
    @StateObject private var viewModel = ListsViewModel()
    @ObservedObject private var remoteConfig = RemoteConfig.shared
    @AppStorage("anix.bookmarks.selectedTab") private var storedTab: String = BookmarkTab.watching.rawValue
    @State private var toast: String?

    private let scrollTopID = "bookmarks-top"

    private var selectedTab: BookmarkTab {
        BookmarkTab(rawValue: storedTab) ?? .watching
    }

    private var tabBinding: Binding<BookmarkTab> {
        Binding(get: { selectedTab }, set: { storedTab = $0.rawValue })
    }

    private func syncHistory(_ revision: Int) {
        Task { await viewModel.syncHistory(revision: revision, client: appState.client) }
    }

    var body: some View {
        VStack(spacing: 0) {
            MainHeaderBar()

            FloatingTabsBar(
                items: BookmarkTab.allCases,
                selection: tabBinding,
                snowCovered: remoteConfig.snowfall,
                title: \.title
            )
                .padding(.bottom, 10)

            if appState.isAuthenticated {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 0) {
                            Color.clear.frame(height: 0).id(scrollTopID)

                            if selectedTab == .collections {
                                BookmarkCollectionsTabBody(
                                    viewModel: viewModel,
                                    favoritePaginator: viewModel.favoriteCollectionsPaginator,
                                    onOpenCollection: { id in
                                        navigator.push(.collection(id))
                                    },
                                    onOpenHub: {
                                        navigator.push(.collectionsHub)
                                    },
                                    onCreateTap: {
                                        toast = "Создание коллекций пока доступно только в веб-версии и на Android"
                                    }
                                )
                            } else {
                                BookmarkListTabBody(
                                    tab: selectedTab,
                                    viewModel: viewModel,
                                    paginator: viewModel.paginator(for: selectedTab),
                                    onToast: { toast = $0 },
                                    onPickRandom: {
                                        Task {
                                            if let picked = await viewModel.pickRandomRelease(
                                                for: selectedTab,
                                                profileId: appState.currentProfile?.id,
                                                client: appState.client
                                            ), picked.id > 0 {
                                                navigator.push(.release(picked.id))
                                            } else {
                                                toast = "Список пуст"
                                            }
                                        }
                                    }
                                )
                                .id(selectedTab)
                            }

                            DockBottomSpacer()
                        }
                    }
                    .scrollIndicators(.hidden)
                    .refreshable {
                        if selectedTab == .collections {
                            if let profileId = appState.currentProfile?.id {
                                await viewModel.loadMyCollections(profileId: profileId, client: appState.client)
                            }
                            await viewModel.favoriteCollectionsPaginator.refresh(client: appState.client)
                        } else {
                            await viewModel.paginator(for: selectedTab).refresh(client: appState.client)
                        }
                    }
                    .onChange(of: selectedTab) { _ in
                        proxy.scrollTo(scrollTopID, anchor: .top)
                    }
                    .onChange(of: reselectSignal) { _ in
                        withAnimation(.easeInOut(duration: 0.3)) {
                            proxy.scrollTo(scrollTopID, anchor: .top)
                        }
                    }
                }
            } else {
                ScrollView {
                    EmptyStateView.invite(
                        title: "Ваши закладки",
                        message: "Войдите в аккаунт Anixart, чтобы вести списки «Смотрю», «В планах», коллекции, избранное и историю просмотра."
                    ) {
                        appState.showAuthSheet = true
                    }
                    .padding(.top, 40)
                }
            }
        }
        .onChange(of: appState.isAuthenticated) { _ in
            viewModel.resetAll()
        }
        .onAppear {
            syncHistory(appState.historyRevision)
            appState.bookmarkLookup = { [weak viewModel] id in viewModel?.place(of: id) }
        }
        .onReceive(appState.bookmarkRemoved) { viewModel.drop(releaseId: $0) }
        .onChange(of: appState.historyRevision) { syncHistory($0) }
        .anixToast($toast)
    }
}

// MARK: - Release list tab body

private struct BookmarkListTabBody: View {
    let tab: BookmarkTab
    @ObservedObject var viewModel: ListsViewModel
    @ObservedObject var paginator: Paginator<Release>
    let onToast: (String) -> Void
    let onPickRandom: () -> Void

    @EnvironmentObject private var appState: AppState

    private var displayedTotal: Int {
        paginator.totalCount > 0 ? paginator.totalCount : paginator.items.count
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                Text("\(displayedTotal) всего")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(AnixColors.textSecondary)
                    .lineLimit(1)

                Spacer(minLength: 8)

                if tab != .history {
                    Menu {
                        ForEach(BookmarkSortType.allCases) { option in
                            Button {
                                Haptics.selection()
                                viewModel.setSort(option)
                            } label: {
                                HStack {
                                    Text(option.title)
                                    if viewModel.sort == option {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "line.3.horizontal.decrease")
                                .font(.system(size: 13, weight: .semibold))
                            Text(viewModel.sort.shortTitle)
                                .font(.system(size: 13.5, weight: .medium))
                                .lineLimit(1)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .foregroundStyle(AnixColors.textSecondaryLight)
                        .padding(.horizontal, 14)
                        .frame(height: 36)
                        .background(AnixColors.surface, in: Capsule())
                        .overlay(Capsule().strokeBorder(AnixColors.border, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Сортировка")

                    Button {
                        Haptics.tap()
                        onPickRandom()
                    } label: {
                        Group {
                            if viewModel.isPickingRandom {
                                ProgressView()
                                    .tint(AnixColors.textSecondaryLight)
                                    .scaleEffect(0.8)
                            } else {
                                Image(systemName: "shuffle")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(AnixColors.textSecondaryLight)
                            }
                        }
                        .frame(width: 44, height: 36)
                        .background(AnixColors.surface, in: Capsule())
                        .overlay(Capsule().strokeBorder(AnixColors.border, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .disabled(viewModel.isPickingRandom || paginator.items.isEmpty)
                    .accessibilityLabel("Случайный релиз")
                }
            }
            .padding(.horizontal, AnixLayout.horizontalPadding)
            .padding(.top, 2)

            PaginatedReleaseGrid(
                paginator: paginator,
                emptyIcon: tab.emptyIcon,
                emptyTitle: "Список пуст",
                emptyMessage: tab.emptyMessage,
                itemMenu: { release in AnyView(itemMenu(for: release)) }
            )
        }
    }

    // MARK: Long-press menu

    /// Long press on a release: put it into another list or remove it from this one
    /// without opening the release.
    @ViewBuilder
    private func itemMenu(for release: Release) -> some View {
        switch tab {
        case .history:
            listSection("Добавить в список", for: release, current: release.bookmarkType)
            Button(role: .destructive) {
                run {
                    let message = try await viewModel.remove(release, from: tab, client: appState.client)
                    appState.removeWatchProgress(for: release.id)
                    return message
                }
            } label: {
                destructiveLabel("Удалить из истории", icon: "trash")
            }
        case .favorites:
            listSection("Добавить в список", for: release, current: release.bookmarkType)
            Button(role: .destructive) {
                run { try await viewModel.remove(release, from: tab, client: appState.client) }
            } label: {
                destructiveLabel("Удалить из избранного", icon: "bookmark.slash")
            }
        default:
            if let current = tab.bookmarkType {
                listSection("Перенести в список", for: release, current: current)
                Button(role: .destructive) {
                    run { try await viewModel.remove(release, from: tab, client: appState.client) }
                } label: {
                    destructiveLabel("Удалить из «\(current.title)»", icon: "trash")
                }
            }
        }
    }

    private func listSection(_ title: String, for release: Release, current: BookmarkType?) -> some View {
        Section(title) {
            ForEach(BookmarkType.allCases.filter { $0 != current }) { status in
                Button {
                    run { try await viewModel.move(release, from: tab, to: status, client: appState.client) }
                } label: {
                    Label { Text(status.title) } icon: { MenuIcon.list(status) }
                }
            }
        }
    }

    private func destructiveLabel(_ title: String, icon: String) -> some View {
        Label { Text(title) } icon: { MenuIcon.destructive(icon) }
    }

    private func run(_ action: @escaping () async throws -> String) {
        Task {
            do {
                let message = try await action()
                Haptics.success()
                if !message.isEmpty { onToast(message) }
            } catch {
                Haptics.error()
                onToast(error.localizedDescription)
            }
        }
    }
}

// MARK: - Collections tab body

private struct BookmarkCollectionsTabBody: View {
    @ObservedObject var viewModel: ListsViewModel
    @ObservedObject var favoritePaginator: Paginator<AnimeCollection>
    let onOpenCollection: (Int) -> Void
    let onOpenHub: () -> Void
    let onCreateTap: () -> Void

    @EnvironmentObject private var appState: AppState

    private var gridColumns: [GridItem] { AnixLayout.collectionColumns }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 8) {
                Button {
                    Haptics.tap()
                    onOpenHub()
                } label: {
                    HStack(spacing: 4) {
                        Text("Все коллекции")
                            .font(.system(size: 13.5, weight: .medium))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(AnixColors.textSecondaryLight)
                    .padding(.horizontal, 14)
                    .frame(height: 36)
                    .background(AnixColors.surface, in: Capsule())
                    .overlay(Capsule().strokeBorder(AnixColors.border, lineWidth: 1))
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    Haptics.tap()
                    onCreateTap()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "plus")
                            .font(.system(size: 13, weight: .semibold))
                        Text("Создать")
                            .font(.system(size: 13.5, weight: .medium))
                    }
                    .foregroundStyle(AnixColors.textSecondaryLight)
                    .padding(.horizontal, 14)
                    .frame(height: 36)
                    .background(AnixColors.surface, in: Capsule())
                    .overlay(Capsule().strokeBorder(AnixColors.border, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, AnixLayout.horizontalPadding)
            .padding(.top, 2)

            if !viewModel.myCollections.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    AnixSectionHeader("Мои коллекции", count: viewModel.myCollections.count)

                    LazyVGrid(columns: gridColumns, spacing: 16) {
                        ForEach(viewModel.myCollections) { collection in
                            Button {
                                Haptics.tap()
                                onOpenCollection(collection.id)
                            } label: {
                                CollectionCardView(collection: collection)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, AnixLayout.horizontalPadding)
                }
            }

            VStack(alignment: .leading, spacing: 12) {
                AnixSectionHeader("Избранные коллекции", count: favoritePaginator.totalCount)

                if favoritePaginator.items.isEmpty && (favoritePaginator.isLoading || !favoritePaginator.hasLoaded || viewModel.isLoadingMyCollections) {
                    LazyVGrid(columns: gridColumns, spacing: 16) {
                        ForEach(0..<4, id: \.self) { _ in
                            VStack(alignment: .leading, spacing: 8) {
                                SkeletonView(height: 105, cornerRadius: 14)
                                SkeletonView(width: 120, height: 14, cornerRadius: 4)
                            }
                        }
                    }
                    .padding(.horizontal, AnixLayout.horizontalPadding)
                } else if favoritePaginator.items.isEmpty, let error = favoritePaginator.errorMessage, viewModel.myCollections.isEmpty {
                    EmptyStateView.error(error) {
                        Task { await favoritePaginator.refresh(client: appState.client) }
                    }
                } else if favoritePaginator.items.isEmpty {
                    EmptyStateView(
                        systemImage: BookmarkTab.collections.emptyIcon,
                        title: viewModel.myCollections.isEmpty ? "Нет коллекций" : "Нет избранных коллекций",
                        message: BookmarkTab.collections.emptyMessage
                    )
                } else {
                    LazyVGrid(columns: gridColumns, spacing: 16) {
                        ForEach(favoritePaginator.items) { collection in
                            Button {
                                Haptics.tap()
                                onOpenCollection(collection.id)
                            } label: {
                                CollectionCardView(collection: collection)
                            }
                            .buttonStyle(.plain)
                            .onAppear {
                                Task { await favoritePaginator.loadMoreIfNeeded(current: collection, client: appState.client) }
                            }
                        }
                    }
                    .padding(.horizontal, AnixLayout.horizontalPadding)

                    PaginationFooter(
                        isLoading: favoritePaginator.isLoadingMore,
                        failed: favoritePaginator.loadMoreFailed
                    ) {
                        Task { await favoritePaginator.loadMore(client: appState.client) }
                    }
                }
            }
        }
        .task(id: appState.currentProfile?.id) {
            await viewModel.loadMyCollectionsIfNeeded(
                profileId: appState.currentProfile?.id,
                client: appState.client
            )
        }
        .task(id: PaginatorLoadKey(favoritePaginator)) {
            await favoritePaginator.loadIfNeeded(client: appState.client)
        }
    }
}
