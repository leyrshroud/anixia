import SwiftUI
import AnixCore

// MARK: - Profile Search ViewModel

@MainActor
final class ProfileSearchViewModel: ObservableObject {
    @Published var query = ""
    @Published private(set) var results: [CommentAuthor] = []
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
            await self?.performSearch(trimmed)
        }
    }

    func submit() {
        debounceTask?.cancel()
        let trimmed = trimmedQuery
        guard !trimmed.isEmpty else { return }
        if trimmed == lastSearchedQuery && !results.isEmpty { return }
        inFlightQuery = trimmed
        Task { [weak self] in
            await self?.performSearch(trimmed)
        }
    }

    func refresh() async {
        let trimmed = trimmedQuery
        guard !trimmed.isEmpty else { return }
        await performSearch(trimmed)
    }

    func clearResults() {
        generation += 1
        debounceTask?.cancel()
        results = []
        hasMore = false
        isSearching = false
        isLoadingMore = false
        errorMessage = nil
        lastSearchedQuery = ""
        inFlightQuery = nil
        nextPage = 0
    }

    private func performSearch(_ text: String) async {
        guard let client = appState?.client else { return }
        generation += 1
        let token = generation
        isSearching = true
        errorMessage = nil
        inFlightQuery = text
        defer {
            if token == generation {
                inFlightQuery = nil
                isSearching = false
            }
        }
        do {
            let response = try await client.searchProfiles(query: text, page: 0)
            guard token == generation else { return }
            results = Self.unique(response.content)
            hasMore = response.hasMorePages && !response.content.isEmpty
            nextPage = 1
            lastSearchedQuery = text
        } catch {
            guard token == generation else { return }
            errorMessage = error.localizedDescription
            results = []
            hasMore = false
            lastSearchedQuery = text
        }
    }

    func loadMore() async {
        guard hasMore, !isLoadingMore, !isSearching, !lastSearchedQuery.isEmpty else { return }
        guard let client = appState?.client else { return }
        let token = generation
        let queryToFetch = lastSearchedQuery
        let page = nextPage
        isLoadingMore = true
        defer {
            if token == generation { isLoadingMore = false }
        }
        do {
            let response = try await client.searchProfiles(query: queryToFetch, page: page)
            guard token == generation else { return }
            results = Self.unique(results + response.content)
            hasMore = response.hasMorePages && !response.content.isEmpty
            nextPage = page + 1
        } catch {
            // Keep existing items on pagination error.
        }
    }

    private static func unique(_ items: [CommentAuthor]) -> [CommentAuthor] {
        var seen = Set<Int>()
        return items.filter { $0.id > 0 && seen.insert($0.id).inserted }
    }
}

// MARK: - Profile Search Sheet («Поиск пользователей»)

struct ProfileSearchSheet: View {
    let onSelectProfile: (Int) -> Void

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @StateObject private var viewModel = ProfileSearchViewModel()
    @FocusState private var isSearchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            AnixSheetGrip()

            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(AnixColors.textSecondary)
                    TextField(
                        "",
                        text: $viewModel.query,
                        prompt: Text("Поиск пользователей").foregroundColor(AnixColors.textTertiary)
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
                }
                .padding(.horizontal, 14)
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
        .background(AnixColors.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .onAppear {
            viewModel.bind(appState)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                isSearchFocused = true
            }
        }
        .onChange(of: viewModel.query) { newValue in
            viewModel.queryDidChange(newValue)
        }
    }

    @ViewBuilder
    private var content: some View {
        if !viewModel.hasSearched && !viewModel.isSearching {
            EmptyStateView(
                systemImage: "person.2",
                title: "Поиск пользователей",
                message: "Введите никнейм пользователя, чтобы найти его профиль."
            )
            .padding(.top, 48)
        } else if viewModel.isSearching && viewModel.results.isEmpty {
            ProgressView()
                .tint(AnixColors.indicatorLabel)
                .frame(maxWidth: .infinity)
                .padding(.top, 48)
        } else if let error = viewModel.errorMessage, viewModel.results.isEmpty {
            EmptyStateView.error(error) {
                viewModel.submit()
            }
            .padding(.top, 32)
        } else if viewModel.results.isEmpty {
            EmptyStateView(
                systemImage: "magnifyingglass",
                title: "Пользователи не найдены",
                message: "По запросу «\(viewModel.lastSearchedQuery)» никого не найдено."
            )
            .padding(.top, 48)
        } else {
            LazyVStack(spacing: 0) {
                ForEach(viewModel.results) { user in
                    profileRow(user)
                        .onAppear {
                            if user.id == viewModel.results.last?.id {
                                Task { await viewModel.loadMore() }
                            }
                        }
                }

                PaginationFooter(isLoading: viewModel.isLoadingMore, failed: false) {
                    Task { await viewModel.loadMore() }
                }
            }
            .padding(.top, 4)
        }
    }

    private func profileRow(_ user: CommentAuthor) -> some View {
        Button {
            Haptics.tap()
            onSelectProfile(user.id)
        } label: {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    ZStack(alignment: .bottomTrailing) {
                        AvatarView(urlString: user.avatar, size: 46)
                        if user.isOnline {
                            Circle()
                                .fill(AnixColors.votePositive)
                                .frame(width: 11, height: 11)
                                .overlay(Circle().strokeBorder(AnixColors.background, lineWidth: 2))
                        }
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 5) {
                            Text(user.login.isEmpty ? "Пользователь" : user.login)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(AnixColors.textPrimary)
                                .lineLimit(1)
                            ProfileMarks(
                                isVerified: user.isVerified,
                                isSponsor: user.isSponsor,
                                badgeImage: user.badgeImage,
                                badgeName: user.badgeName
                            )
                        }

                        if user.isOnline {
                            Text("в сети")
                                .font(.system(size: 12.5))
                                .foregroundStyle(AnixColors.votePositive)
                        } else if user.friendCount > 0 {
                            Text("\(user.friendCount) \(AnixFormat.plural(user.friendCount, "друг", "друга", "друзей"))")
                                .font(.system(size: 12.5))
                                .foregroundStyle(AnixColors.textSecondary)
                        }
                    }

                    Spacer(minLength: 8)

                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(AnixColors.textTertiary)
                }
                .padding(.horizontal, AnixLayout.horizontalPadding)
                .padding(.vertical, 10)
                .contentShape(Rectangle())

                Rectangle()
                    .fill(AnixColors.border)
                    .frame(height: 1)
                    .padding(.leading, 74)
            }
        }
        .buttonStyle(.plain)
    }
}
