import SwiftUI
import AnixCore

/// Search modal.
struct SearchView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.anixNavigator) private var navigator
    @StateObject private var viewModel = SearchViewModel()
    @FocusState private var isSearchFocused: Bool
    @State private var showFilters = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(AnixColors.textSecondary)
                    TextField(
                        "",
                        text: $viewModel.query,
                        prompt: Text("Поиск аниме...").foregroundColor(AnixColors.textTertiary)
                    )
                    .font(.system(size: 16))
                    .foregroundStyle(AnixColors.textPrimary)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                    .submitLabel(.search)
                    .focused($isSearchFocused)
                    .onSubmit {
                        viewModel.submit()
                    }
                    if !viewModel.query.isEmpty {
                        Button {
                            viewModel.query = ""
                            viewModel.clearResults()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 16))
                                .foregroundStyle(AnixColors.textTertiary)
                        }
                        .buttonStyle(.plain)
                    }

                    Button {
                        Haptics.tap()
                        isSearchFocused = false
                        showFilters = true
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(AnixColors.textSecondary)
                            .frame(width: 32, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Фильтр")
                }
                .padding(.leading, 14)
                .padding(.trailing, 6)
                .frame(height: 44)
                .background(AnixColors.surface, in: Capsule())
                .overlay(Capsule().strokeBorder(AnixColors.border, lineWidth: 1))

                Button {
                    Haptics.tap()
                    dismiss()
                } label: {
                    Text("Отмена")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(AnixColors.indicatorLabel)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, AnixLayout.horizontalPadding)
            .padding(.vertical, 10)
            .background(AnixColors.background)

            ScrollView {
                content
                    .padding(.bottom, 32)
            }
            .scrollDismissesKeyboard(.interactively)
            .refreshable {
                await viewModel.refresh()
            }
        }
        .onAppear {
            viewModel.bind(appState)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                isSearchFocused = true
            }
        }
        .onChange(of: viewModel.query) { newValue in
            viewModel.queryDidChange(newValue)
        }
        .sheet(isPresented: $showFilters) {
            FiltersSheetView(title: "Фильтр", initial: FilterRequest(sort: .popularDesc)) { filter in
                navigator.push(.filtered(FilteredListRoute(title: "Фильтр", filter: filter)))
            }
            .environmentObject(appState)
        }
    }

    @ViewBuilder
    private var content: some View {
        if !viewModel.hasSearched && !viewModel.isSearching {
            historySection
        } else if viewModel.isSearching && viewModel.results.isEmpty {
            SkeletonGrid()
                .padding(.top, 12)
        } else if let error = viewModel.errorMessage, viewModel.results.isEmpty {
            EmptyStateView.error(error) {
                viewModel.submit()
            }
            .padding(.top, 32)
        } else if viewModel.results.isEmpty {
            EmptyStateView(
                systemImage: "magnifyingglass",
                title: "Ничего не найдено",
                message: "Попробуйте изменить запрос «\(viewModel.lastSearchedQuery)»."
            )
            .padding(.top, 48)
        } else {
            VStack(alignment: .leading, spacing: 16) {
                if let related = viewModel.related {
                    FranchiseCard(franchise: related)
                        .padding(.horizontal, AnixLayout.horizontalPadding)
                }

                if appState.settings.appearance.releaseViewType == .list {
                    LazyVStack(spacing: 8) {
                        ForEach(viewModel.results) { release in
                            ReleaseListRowLink(release: release)
                                .onAppear {
                                    if release.id == viewModel.results.last?.id {
                                        Task { await viewModel.loadMore() }
                                    }
                                }
                        }
                    }
                } else {
                    LazyVGrid(columns: AnixLayout.posterColumns, spacing: AnixLayout.gridVerticalSpacing) {
                        ForEach(viewModel.results) { release in
                            ReleaseCardLink(release: release)
                                .onAppear {
                                    if release.id == viewModel.results.last?.id {
                                        Task { await viewModel.loadMore() }
                                    }
                                }
                        }
                    }
                    .padding(.horizontal, AnixLayout.horizontalPadding)
                }

                PaginationFooter(isLoading: viewModel.isLoadingMore, failed: false) {
                    Task { await viewModel.loadMore() }
                }
            }
            .padding(.top, 10)
        }
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !appState.settings.searchHistory.isEmpty {
                HStack {
                    Text("История поиска")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(AnixColors.textPrimary)
                    Spacer()
                    Button("Очистить") {
                        Haptics.tap()
                        appState.clearSearchHistory()
                    }
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(AnixColors.textSecondary)
                    .buttonStyle(.plain)
                }

                FlowStack(horizontalSpacing: 8, verticalSpacing: 8) {
                    ForEach(appState.settings.searchHistory, id: \.self) { query in
                        AnixChip(title: query, isSelected: false) {
                            viewModel.search(query)
                        }
                    }
                }
            } else {
                EmptyStateView(
                    systemImage: "magnifyingglass",
                    title: "Найдите аниме",
                    message: "Введите название на русском, японском или английском."
                )
                .padding(.top, 40)
            }
        }
        .padding(.horizontal, AnixLayout.horizontalPadding)
        .padding(.top, 12)
    }
}

struct FranchiseCard: View {
    let franchise: RelatedFranchise

    var body: some View {
        HStack(spacing: 12) {
            AsyncPosterImage(urlString: franchise.image.isEmpty ? (franchise.images.first ?? "") : franchise.image)
                .frame(width: 56, height: 80)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(AnixColors.border, lineWidth: 1)
                )

            VStack(alignment: .leading, spacing: 4) {
                Text("ФРАНШИЗА")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(AnixColors.indicatorLabel)
                    .padding(.horizontal, 7)
                    .frame(height: 18)
                    .background(AnixColors.indicator, in: Capsule())
                Text(franchise.displayName)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(AnixColors.textPrimary)
                    .lineLimit(2)
                if franchise.releaseCount > 0 {
                    Text("\(franchise.releaseCount) \(AnixFormat.plural(franchise.releaseCount, "релиз", "релиза", "релизов"))")
                        .font(.system(size: 12))
                        .foregroundStyle(AnixColors.textSecondary)
                }
            }
            Spacer()
        }
        .padding(12)
        .anixCard(radius: 16, fill: AnixColors.card)
    }
}
