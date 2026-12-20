import SwiftUI
import AnixCore

/// What «Все списки» in a profile opens: whose lists and how many releases each one holds.
struct ProfileListsRoute: Hashable {
    let profileId: Int
    let login: String
    let isOwnProfile: Bool
    let counts: [BookmarkType: Int]

    init(profile: Profile, isOwnProfile: Bool) {
        self.profileId = profile.id
        self.login = profile.login
        self.isOwnProfile = isOwnProfile
        self.counts = [
            .watching: profile.watchingCount,
            .inPlans: profile.planCount,
            .completed: profile.completedCount,
            .holdOn: profile.holdOnCount,
            .dropped: profile.droppedCount,
        ]
    }

    /// The first list that has something in it, like the original screen.
    var initialStatus: BookmarkType {
        BookmarkType.allCases.first { (counts[$0] ?? 0) > 0 } ?? .watching
    }
}

@MainActor
final class ProfileListsModel: ObservableObject {
    @Published private(set) var sort: BookmarkSortType = .newToOldAddTime
    @Published private(set) var isPickingRandom = false

    private let profileId: Int
    private var paginators: [BookmarkType: Paginator<Release>] = [:]

    init(profileId: Int) {
        self.profileId = profileId
    }

    func paginator(for status: BookmarkType) -> Paginator<Release> {
        if let existing = paginators[status] { return existing }
        let created = Paginator<Release>(fetch: fetch(for: status, sort: sort))
        paginators[status] = created
        return created
    }

    func setSort(_ newSort: BookmarkSortType) {
        guard newSort != sort else { return }
        sort = newSort
        for (status, paginator) in paginators {
            paginator.reset(fetch: fetch(for: status, sort: newSort))
        }
    }

    func pickRandom(status: BookmarkType, client: AnixClient) async -> Release? {
        isPickingRandom = true
        defer { isPickingRandom = false }
        return try? await client.randomProfileListRelease(profileId: profileId, status: status)
    }

    private func fetch(for status: BookmarkType, sort: BookmarkSortType) -> Paginator<Release>.Fetch {
        let profileId = profileId
        return { client, page in
            try await client.profileBookmarkList(profileId: profileId, status: status, page: page, sort: sort)
        }
    }
}

/// «Списки просмотра» of any profile (`title_profile_lists`): tabs Смотрю … Брошено,
/// the `N всего | сортировка | 🔀` row and a poster grid, as in «Закладки».
struct ProfileListsView: View {
    let route: ProfileListsRoute

    @EnvironmentObject private var appState: AppState
    @Environment(\.anixNavigator) private var navigator
    @StateObject private var model: ProfileListsModel
    @State private var status: BookmarkType
    @State private var toast: String?

    init(route: ProfileListsRoute) {
        self.route = route
        _model = StateObject(wrappedValue: ProfileListsModel(profileId: route.profileId))
        _status = State(initialValue: route.initialStatus)
    }

    var body: some View {
        VStack(spacing: 0) {
            AnixNavHeader(
                title: "Списки просмотра",
                subtitle: route.isOwnProfile ? nil : route.login
            )

            FloatingTabsBar(items: BookmarkType.allCases, selection: $status, title: { tabTitle($0) })
                .padding(.bottom, 10)

            ScrollView {
                ProfileListTabBody(
                    status: status,
                    model: model,
                    paginator: model.paginator(for: status),
                    onPickRandom: { pickRandom() }
                )
                .id(status)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .refreshable {
                await model.paginator(for: status).refresh(client: appState.client)
            }
        }
        .anixToast($toast)
    }

    private func tabTitle(_ type: BookmarkType) -> String {
        let count = route.counts[type] ?? 0
        return count > 0 ? "\(type.title) \(count)" : type.title
    }

    private func pickRandom() {
        Task {
            if let picked = await model.pickRandom(status: status, client: appState.client), picked.id > 0 {
                navigator.push(.release(picked.id))
            } else {
                toast = "Список пуст"
            }
        }
    }
}

private struct ProfileListTabBody: View {
    let status: BookmarkType
    @ObservedObject var model: ProfileListsModel
    @ObservedObject var paginator: Paginator<Release>
    let onPickRandom: () -> Void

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

                Menu {
                    ForEach(BookmarkSortType.allCases) { option in
                        Button {
                            Haptics.selection()
                            model.setSort(option)
                        } label: {
                            HStack {
                                Text(option.title)
                                if model.sort == option {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "line.3.horizontal.decrease")
                            .font(.system(size: 13, weight: .semibold))
                        Text(model.sort.shortTitle)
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
                        if model.isPickingRandom {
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
                .disabled(model.isPickingRandom || paginator.items.isEmpty)
                .accessibilityLabel("Случайный релиз")
            }
            .padding(.horizontal, AnixLayout.horizontalPadding)
            .padding(.top, 2)

            PaginatedReleaseGrid(
                paginator: paginator,
                emptyIcon: status.systemImage,
                emptyTitle: "В списке «\(status.title)» пусто"
            )
        }
    }
}
