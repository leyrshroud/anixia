import SwiftUI
import UIKit
import AnixCore

// MARK: - Friends Sheet (`fragment_profile_friends.xml`)

struct ProfileFriendsSheet: View {
    let profileId: Int
    let isOwnProfile: Bool
    let friendCount: Int
    let onSelectFriend: (Int) -> Void
    let onFriendsChanged: () -> Void

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @StateObject private var paginator: Paginator<CommentAuthor>

    @State private var recommendations: [CommentAuthor] = []
    @State private var incomingRequests: [CommentAuthor] = []
    @State private var incomingTotal: Int = 0
    @State private var outgoingRequests: [CommentAuthor] = []
    @State private var outgoingTotal: Int = 0
    @State private var sentRecommendationIds: Set<Int> = []
    @State private var busyIds: Set<Int> = []
    @State private var isLoadingSections = false

    @State private var activeRequestsDirection: FriendRequestDirection?
    @State private var contactTarget: CommentAuthor?
    @State private var toast: String?

    init(
        profileId: Int,
        isOwnProfile: Bool,
        friendCount: Int,
        onSelectFriend: @escaping (Int) -> Void,
        onFriendsChanged: @escaping () -> Void
    ) {
        self.profileId = profileId
        self.isOwnProfile = isOwnProfile
        self.friendCount = friendCount
        self.onSelectFriend = onSelectFriend
        self.onFriendsChanged = onFriendsChanged
        _paginator = StateObject(wrappedValue: Paginator<CommentAuthor> { client, page in
            try await client.profileFriends(profileId: profileId, page: page)
        })
    }

    private var displayedFriendsCount: Int {
        if paginator.totalCount > 0 { return paginator.totalCount }
        if !paginator.items.isEmpty { return paginator.items.count }
        return friendCount
    }

    var body: some View {
        VStack(spacing: 0) {
            AnixSheetGrip()
            HStack {
                Text(isOwnProfile ? "Друзья" : "Друзья (\(displayedFriendsCount))")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(AnixColors.textPrimary)
                Spacer()
                AnixIconButton("xmark", accessibilityLabel: "Закрыть", color: AnixColors.textSecondary) {
                    dismiss()
                }
            }
            .padding(.leading, 20)
            .padding(.trailing, 8)
            .padding(.bottom, 6)

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if isOwnProfile {
                        if !recommendations.isEmpty {
                            recommendationsSection
                        }
                        if !incomingRequests.isEmpty {
                            incomingSection
                        }
                        if !outgoingRequests.isEmpty {
                            outgoingSection
                        }
                    }

                    friendsListSection
                }
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .refreshable {
                await reloadAll()
            }
            .task(id: PaginatorLoadKey(paginator)) {
                await paginator.loadIfNeeded(client: appState.client)
            }
            .task {
                if isOwnProfile && appState.isAuthenticated {
                    await loadOwnSections()
                }
            }
        }
        .background(AnixColors.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .sheet(item: $activeRequestsDirection) { direction in
            FriendRequestsListSheet(
                direction: direction,
                onSelectProfile: { id in
                    activeRequestsDirection = nil
                    onSelectFriend(id)
                },
                onChanged: {
                    Task { await reloadAll() }
                    onFriendsChanged()
                }
            )
            .environmentObject(appState)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.hidden)
        }
        .sheet(item: $contactTarget) { target in
            ProfileContactsSheet(profileId: target.id, login: target.login)
                .environmentObject(appState)
                .presentationDetents([.medium])
                .presentationDragIndicator(.hidden)
        }
        .anixToast($toast)
    }

    // MARK: - Recommendations Rail

    private var recommendationsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Возможно, Вы подружитесь")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(AnixColors.textPrimary)
                .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(recommendations) { person in
                        let isSent = sentRecommendationIds.contains(person.id)
                        let isBusy = busyIds.contains(person.id)
                        VStack(spacing: 8) {
                            Button {
                                Haptics.tap()
                                onSelectFriend(person.id)
                            } label: {
                                VStack(spacing: 8) {
                                    AvatarView(urlString: person.avatar, size: 56)
                                    HStack(spacing: 3) {
                                        Text(person.login.isEmpty ? "Пользователь" : person.login)
                                            .font(.system(size: 13.5, weight: .semibold))
                                            .foregroundStyle(AnixColors.textPrimary)
                                            .lineLimit(1)
                                        ProfileMarks(
                                            isVerified: person.isVerified,
                                            isSponsor: person.isSponsor,
                                            badgeImage: person.badgeImage,
                                            badgeName: person.badgeName
                                        )
                                    }
                                }
                            }
                            .buttonStyle(.plain)

                            Button {
                                guard !isBusy else { return }
                                if isSent {
                                    Task { await cancelOutgoingRequest(person, fromRecommendations: true) }
                                } else {
                                    Task { await sendRequest(to: person) }
                                }
                            } label: {
                                Group {
                                    if isBusy {
                                        ProgressView()
                                            .tint(isSent ? AnixColors.textPrimary : AnixColors.watchButtonFg)
                                            .scaleEffect(0.75)
                                    } else {
                                        Text(isSent ? "Отправлено" : "Добавить")
                                            .font(.system(size: 12.5, weight: .semibold))
                                            .lineLimit(1)
                                    }
                                }
                                .foregroundStyle(isSent ? AnixColors.textSecondary : AnixColors.watchButtonFg)
                                .frame(maxWidth: .infinity)
                                .frame(height: 32)
                                .background(isSent ? AnixColors.background : AnixColors.watchButtonBg, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(12)
                        .frame(width: 134)
                        .background(AnixColors.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    // MARK: - Incoming Requests

    private var incomingSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader(
                title: "Заявки в друзья",
                count: incomingTotal > 0 ? incomingTotal : incomingRequests.count,
                showAll: (incomingTotal > incomingRequests.count || incomingRequests.count >= 5) ? {
                    activeRequestsDirection = .incoming
                } : nil
            )

            VStack(spacing: 2) {
                ForEach(incomingRequests) { person in
                    incomingRow(person)
                }
            }
        }
    }

    private func incomingRow(_ person: CommentAuthor) -> some View {
        let isBusy = busyIds.contains(person.id)
        return HStack(spacing: 12) {
            Button {
                Haptics.tap()
                onSelectFriend(person.id)
            } label: {
                AvatarView(urlString: person.avatar, size: 52)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 6) {
                Button {
                    Haptics.tap()
                    onSelectFriend(person.id)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            Text(person.login.isEmpty ? "Пользователь" : person.login)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(AnixColors.textPrimary)
                                .lineLimit(1)
                            ProfileMarks(
                                isVerified: person.isVerified,
                                isSponsor: person.isSponsor,
                                badgeImage: person.badgeImage,
                                badgeName: person.badgeName
                            )
                        }
                        if person.friendCount > 0 {
                            Text("\(person.friendCount) \(AnixFormat.plural(person.friendCount, "друг", "друга", "друзей"))")
                                .font(.system(size: 12.5))
                                .foregroundStyle(AnixColors.textSecondary)
                        }
                    }
                }
                .buttonStyle(.plain)

                HStack(spacing: 8) {
                    Button {
                        guard !isBusy else { return }
                        Task { await acceptIncoming(person) }
                    } label: {
                        Text("Принять")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(AnixColors.watchButtonFg)
                            .padding(.horizontal, 16)
                            .frame(height: 32)
                            .background(AnixColors.watchButtonBg, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(isBusy)

                    Button {
                        guard !isBusy else { return }
                        Task { await hideIncoming(person) }
                    } label: {
                        Text("Скрыть")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(AnixColors.textPrimary)
                            .padding(.horizontal, 16)
                            .frame(height: 32)
                            .background(AnixColors.surface, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(isBusy)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    // MARK: - Outgoing Requests

    private var outgoingSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader(
                title: "Исходящие заявки",
                count: outgoingTotal > 0 ? outgoingTotal : outgoingRequests.count,
                showAll: (outgoingTotal > outgoingRequests.count || outgoingRequests.count >= 5) ? {
                    activeRequestsDirection = .outgoing
                } : nil
            )

            VStack(spacing: 2) {
                ForEach(outgoingRequests) { person in
                    outgoingRow(person)
                }
            }
        }
    }

    private func outgoingRow(_ person: CommentAuthor) -> some View {
        let isBusy = busyIds.contains(person.id)
        return HStack(spacing: 12) {
            Button {
                Haptics.tap()
                onSelectFriend(person.id)
            } label: {
                AvatarView(urlString: person.avatar, size: 52)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 6) {
                Button {
                    Haptics.tap()
                    onSelectFriend(person.id)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            Text(person.login.isEmpty ? "Пользователь" : person.login)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(AnixColors.textPrimary)
                                .lineLimit(1)
                            ProfileMarks(
                                isVerified: person.isVerified,
                                isSponsor: person.isSponsor,
                                badgeImage: person.badgeImage,
                                badgeName: person.badgeName
                            )
                        }
                        if person.friendCount > 0 {
                            Text("\(person.friendCount) \(AnixFormat.plural(person.friendCount, "друг", "друга", "друзей"))")
                                .font(.system(size: 12.5))
                                .foregroundStyle(AnixColors.textSecondary)
                        }
                    }
                }
                .buttonStyle(.plain)

                Button {
                    guard !isBusy else { return }
                    Task { await cancelOutgoingRequest(person, fromRecommendations: false) }
                } label: {
                    Text("Отменить")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(AnixColors.textPrimary)
                        .padding(.horizontal, 16)
                        .frame(height: 32)
                        .background(AnixColors.surface, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(isBusy)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    // MARK: - Friends List

    private var friendsListSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            if isOwnProfile {
                sectionHeader(title: "Мои друзья", count: displayedFriendsCount, showAll: nil)
            }

            if paginator.items.isEmpty && (paginator.isLoading || !paginator.hasLoaded) {
                HStack {
                    Spacer()
                    ProgressView().tint(AnixColors.indicatorLabel).padding(.vertical, 28)
                    Spacer()
                }
            } else if paginator.items.isEmpty, let error = paginator.errorMessage {
                EmptyStateView.error(error) {
                    Task { await paginator.refresh(client: appState.client) }
                }
            } else if paginator.items.isEmpty {
                EmptyStateView(systemImage: "person.2", title: "Список друзей пуст")
            } else {
                LazyVStack(spacing: 2) {
                    ForEach(paginator.items) { friend in
                        friendRow(friend)
                            .onAppear {
                                Task { await paginator.loadMoreIfNeeded(current: friend, client: appState.client) }
                            }
                    }

                    PaginationFooter(
                        isLoading: paginator.isLoadingMore,
                        failed: paginator.loadMoreFailed
                    ) {
                        Task { await paginator.loadMore(client: appState.client) }
                    }
                }
            }
        }
    }

    private func friendRow(_ friend: CommentAuthor) -> some View {
        HStack(spacing: 12) {
            Button {
                Haptics.tap()
                onSelectFriend(friend.id)
            } label: {
                HStack(spacing: 12) {
                    ZStack(alignment: .bottomTrailing) {
                        AvatarView(urlString: friend.avatar, size: 48)
                        if friend.isOnline {
                            Circle()
                                .fill(AnixColors.votePositive)
                                .frame(width: 11, height: 11)
                                .overlay(Circle().strokeBorder(AnixColors.background, lineWidth: 2))
                        }
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            Text(friend.login.isEmpty ? "Пользователь" : friend.login)
                                .font(.system(size: 15.5, weight: .medium))
                                .foregroundStyle(AnixColors.textPrimary)
                                .lineLimit(1)
                            ProfileMarks(
                                isVerified: friend.isVerified,
                                isSponsor: friend.isSponsor,
                                badgeImage: friend.badgeImage,
                                badgeName: friend.badgeName
                            )
                        }
                        if friend.friendCount > 0 {
                            Text("\(friend.friendCount) \(AnixFormat.plural(friend.friendCount, "друг", "друга", "друзей"))")
                                .font(.system(size: 12.5))
                                .foregroundStyle(AnixColors.textSecondary)
                        }
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                Haptics.tap()
                contactTarget = friend
            } label: {
                Image(systemName: "bubble.left")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(AnixColors.textSecondary)
                    .frame(width: 38, height: 38)
                    .background(AnixColors.surface.opacity(0.7), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Контакты \(friend.login)")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private func sectionHeader(title: String, count: Int, showAll: (() -> Void)?) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(AnixColors.textPrimary)
            if count > 0 {
                Text("\(count)")
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(AnixColors.textSecondary)
                    .padding(.horizontal, 7)
                    .frame(height: 20)
                    .background(AnixColors.surface, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            Spacer()
            if let showAll {
                Button {
                    Haptics.tap()
                    showAll()
                } label: {
                    Text("Показать все")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(AnixColors.indicatorLabel)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
    }

    // MARK: - Networking

    private func reloadAll() async {
        let client = appState.client
        let refreshFriends = Task { await paginator.refresh(client: client) }
        if isOwnProfile && appState.isAuthenticated {
            let sections = Task { await loadOwnSections() }
            await refreshFriends.value
            await sections.value
        } else {
            await refreshFriends.value
        }
    }

    private func loadOwnSections() async {
        isLoadingSections = true
        defer { isLoadingSections = false }
        let client = appState.client
        let recTask = Task { try? await client.friendRecommendations() }
        let inTask = Task { try? await client.incomingFriendRequestsLast(count: 5) }
        let outTask = Task { try? await client.outgoingFriendRequestsLast(count: 5) }
        let recRes = await recTask.value
        let inRes = await inTask.value
        let outRes = await outTask.value
        if let recRes { recommendations = recRes.content }
        if let inRes {
            incomingRequests = inRes.content
            incomingTotal = inRes.totalCount
        }
        if let outRes {
            outgoingRequests = outRes.content
            outgoingTotal = outRes.totalCount
        }
    }

    private func sendRequest(to person: CommentAuthor) async {
        busyIds.insert(person.id)
        defer { busyIds.remove(person.id) }
        do {
            let res = try await appState.client.sendFriendRequest(profileId: person.id)
            if res.code == 2 || res.friendStatus == 2 {
                recommendations.removeAll { $0.id == person.id }
                toast = "Заявка принята"
                await paginator.refresh(client: appState.client)
                onFriendsChanged()
            } else {
                sentRecommendationIds.insert(person.id)
                if !outgoingRequests.contains(where: { $0.id == person.id }) {
                    outgoingRequests.insert(person, at: 0)
                    outgoingTotal += 1
                }
                toast = "Заявка отправлена"
            }
            Haptics.success()
        } catch {
            toast = error.localizedDescription
            Haptics.error()
        }
    }

    private func acceptIncoming(_ person: CommentAuthor) async {
        busyIds.insert(person.id)
        defer { busyIds.remove(person.id) }
        do {
            _ = try await appState.client.sendFriendRequest(profileId: person.id)
            incomingRequests.removeAll { $0.id == person.id }
            incomingTotal = max(0, incomingTotal - 1)
            toast = "Добавлен в друзья"
            await paginator.refresh(client: appState.client)
            onFriendsChanged()
            Haptics.success()
        } catch {
            toast = error.localizedDescription
            Haptics.error()
        }
    }

    private func hideIncoming(_ person: CommentAuthor) async {
        busyIds.insert(person.id)
        defer { busyIds.remove(person.id) }
        do {
            try await appState.client.hideFriendRequest(profileId: person.id)
            incomingRequests.removeAll { $0.id == person.id }
            incomingTotal = max(0, incomingTotal - 1)
            toast = "Заявка скрыта"
            Haptics.success()
        } catch {
            toast = error.localizedDescription
            Haptics.error()
        }
    }

    private func cancelOutgoingRequest(_ person: CommentAuthor, fromRecommendations: Bool) async {
        busyIds.insert(person.id)
        defer { busyIds.remove(person.id) }
        do {
            _ = try await appState.client.removeFriend(profileId: person.id)
            outgoingRequests.removeAll { $0.id == person.id }
            outgoingTotal = max(0, outgoingTotal - 1)
            if fromRecommendations || sentRecommendationIds.contains(person.id) {
                sentRecommendationIds.remove(person.id)
            }
            toast = "Заявка отменена"
            Haptics.success()
        } catch {
            toast = error.localizedDescription
            Haptics.error()
        }
    }
}

// MARK: - Full Paginated Friend Requests List Sheet

enum FriendRequestDirection: String, Identifiable {
    case incoming
    case outgoing

    var id: String { rawValue }
    var title: String {
        switch self {
        case .incoming: return "Заявки в друзья"
        case .outgoing: return "Исходящие заявки"
        }
    }
}

private struct FriendRequestsListSheet: View {
    let direction: FriendRequestDirection
    let onSelectProfile: (Int) -> Void
    let onChanged: () -> Void

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @StateObject private var paginator: Paginator<CommentAuthor>
    @State private var busyIds: Set<Int> = []
    @State private var removedIds: Set<Int> = []
    @State private var toast: String?

    init(
        direction: FriendRequestDirection,
        onSelectProfile: @escaping (Int) -> Void,
        onChanged: @escaping () -> Void
    ) {
        self.direction = direction
        self.onSelectProfile = onSelectProfile
        self.onChanged = onChanged
        _paginator = StateObject(wrappedValue: Paginator<CommentAuthor> { client, page in
            switch direction {
            case .incoming:
                return try await client.incomingFriendRequests(page: page)
            case .outgoing:
                return try await client.outgoingFriendRequests(page: page)
            }
        })
    }

    private var visibleItems: [CommentAuthor] {
        paginator.items.filter { !removedIds.contains($0.id) }
    }

    var body: some View {
        VStack(spacing: 0) {
            AnixSheetGrip()
            HStack {
                Text(direction.title)
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(AnixColors.textPrimary)
                Spacer()
                AnixIconButton("xmark", accessibilityLabel: "Закрыть", color: AnixColors.textSecondary) {
                    dismiss()
                }
            }
            .padding(.leading, 20)
            .padding(.trailing, 8)
            .padding(.bottom, 6)

            ScrollView {
                if visibleItems.isEmpty && (paginator.isLoading || !paginator.hasLoaded) {
                    ProgressView().tint(AnixColors.indicatorLabel).padding(.top, 36)
                } else if visibleItems.isEmpty, let error = paginator.errorMessage {
                    EmptyStateView.error(error) {
                        Task { await paginator.refresh(client: appState.client) }
                    }
                } else if visibleItems.isEmpty {
                    EmptyStateView(
                        systemImage: "person.badge.plus",
                        title: direction == .incoming ? "Заявок нет" : "Исходящих заявок нет"
                    )
                    .padding(.top, 24)
                } else {
                    LazyVStack(spacing: 4) {
                        ForEach(visibleItems) { person in
                            requestRow(person)
                                .onAppear {
                                    Task { await paginator.loadMoreIfNeeded(current: person, client: appState.client) }
                                }
                        }

                        PaginationFooter(
                            isLoading: paginator.isLoadingMore,
                            failed: paginator.loadMoreFailed
                        ) {
                            Task { await paginator.loadMore(client: appState.client) }
                        }
                    }
                    .padding(.bottom, 24)
                }
            }
            .refreshable {
                removedIds.removeAll()
                await paginator.refresh(client: appState.client)
            }
            .task(id: PaginatorLoadKey(paginator)) {
                await paginator.loadIfNeeded(client: appState.client)
            }
        }
        .background(AnixColors.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .anixToast($toast)
    }

    private func requestRow(_ person: CommentAuthor) -> some View {
        let isBusy = busyIds.contains(person.id)
        return HStack(spacing: 12) {
            Button {
                Haptics.tap()
                onSelectProfile(person.id)
            } label: {
                AvatarView(urlString: person.avatar, size: 52)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 6) {
                Button {
                    Haptics.tap()
                    onSelectProfile(person.id)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            Text(person.login.isEmpty ? "Пользователь" : person.login)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(AnixColors.textPrimary)
                                .lineLimit(1)
                            ProfileMarks(
                                isVerified: person.isVerified,
                                isSponsor: person.isSponsor,
                                badgeImage: person.badgeImage,
                                badgeName: person.badgeName
                            )
                        }
                        if person.friendCount > 0 {
                            Text("\(person.friendCount) \(AnixFormat.plural(person.friendCount, "друг", "друга", "друзей"))")
                                .font(.system(size: 12.5))
                                .foregroundStyle(AnixColors.textSecondary)
                        }
                    }
                }
                .buttonStyle(.plain)

                HStack(spacing: 8) {
                    if direction == .incoming {
                        Button {
                            guard !isBusy else { return }
                            Task { await performAccept(person) }
                        } label: {
                            Text("Принять")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(AnixColors.watchButtonFg)
                                .padding(.horizontal, 16)
                                .frame(height: 32)
                                .background(AnixColors.watchButtonBg, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(isBusy)

                        Button {
                            guard !isBusy else { return }
                            Task { await performHide(person) }
                        } label: {
                            Text("Скрыть")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(AnixColors.textPrimary)
                                .padding(.horizontal, 16)
                                .frame(height: 32)
                                .background(AnixColors.surface, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(isBusy)
                    } else {
                        Button {
                            guard !isBusy else { return }
                            Task { await performCancel(person) }
                        } label: {
                            Text("Отменить")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(AnixColors.textPrimary)
                                .padding(.horizontal, 16)
                                .frame(height: 32)
                                .background(AnixColors.surface, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(isBusy)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private func performAccept(_ person: CommentAuthor) async {
        busyIds.insert(person.id)
        defer { busyIds.remove(person.id) }
        do {
            _ = try await appState.client.sendFriendRequest(profileId: person.id)
            removedIds.insert(person.id)
            toast = "Добавлен в друзья"
            onChanged()
            Haptics.success()
        } catch {
            toast = error.localizedDescription
            Haptics.error()
        }
    }

    private func performHide(_ person: CommentAuthor) async {
        busyIds.insert(person.id)
        defer { busyIds.remove(person.id) }
        do {
            try await appState.client.hideFriendRequest(profileId: person.id)
            removedIds.insert(person.id)
            toast = "Заявка скрыта"
            onChanged()
            Haptics.success()
        } catch {
            toast = error.localizedDescription
            Haptics.error()
        }
    }

    private func performCancel(_ person: CommentAuthor) async {
        busyIds.insert(person.id)
        defer { busyIds.remove(person.id) }
        do {
            _ = try await appState.client.removeFriend(profileId: person.id)
            removedIds.insert(person.id)
            toast = "Заявка отменена"
            onChanged()
            Haptics.success()
        } catch {
            toast = error.localizedDescription
            Haptics.error()
        }
    }
}

// MARK: - Profile Contacts Sheet (`profile/social/{id}`)

struct ProfileContactsSheet: View {
    let profileId: Int
    let login: String
    var initialSocial: ProfileSocialResponse? = nil

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var social: ProfileSocialResponse?
    @State private var isLoading = false
    @State private var toast: String?

    private struct ContactEntry: Identifiable {
        let id: String
        let platform: String
        let handle: String
        let systemImage: String
        let accent: Color
        let url: URL?
    }

    private var entries: [ContactEntry] {
        guard let social else { return [] }
        var list: [ContactEntry] = []
        let tg = cleanHandle(social.tgPage)
        if !tg.isEmpty {
            list.append(ContactEntry(
                id: "tg",
                platform: "Telegram",
                handle: tg.hasPrefix("@") ? tg : "@\(tg)",
                systemImage: "paperplane.fill",
                accent: Color(hex: "#3AA3E3"),
                url: URL(string: "https://t.me/\(tg.trimmingCharacters(in: CharacterSet(charactersIn: "@")))")
            ))
        }
        let vk = cleanHandle(social.vkPage)
        if !vk.isEmpty {
            list.append(ContactEntry(
                id: "vk",
                platform: "ВКонтакте",
                handle: vk,
                systemImage: "globe",
                accent: Color(hex: "#4C8CE5"),
                url: URL(string: "https://vk.com/\(vk)")
            ))
        }
        let discord = social.discordPage.trimmingCharacters(in: .whitespacesAndNewlines)
        if !discord.isEmpty {
            list.append(ContactEntry(
                id: "discord",
                platform: "Discord",
                handle: discord,
                systemImage: "headphones",
                accent: Color(hex: "#7A86F5"),
                url: nil
            ))
        }
        let inst = cleanHandle(social.instPage)
        if !inst.isEmpty {
            let bare = inst.trimmingCharacters(in: CharacterSet(charactersIn: "@"))
            list.append(ContactEntry(
                id: "inst",
                platform: "Instagram",
                handle: "@\(bare)",
                systemImage: "camera",
                accent: Color(hex: "#E15C8A"),
                url: URL(string: "https://instagram.com/\(bare)")
            ))
        }
        let tt = cleanHandle(social.ttPage)
        if !tt.isEmpty {
            let bare = tt.trimmingCharacters(in: CharacterSet(charactersIn: "@"))
            list.append(ContactEntry(
                id: "tt",
                platform: "TikTok",
                handle: "@\(bare)",
                systemImage: "music.note",
                accent: AnixColors.textPrimary,
                url: URL(string: "https://www.tiktok.com/@\(bare)")
            ))
        }
        return list
    }

    var body: some View {
        VStack(spacing: 0) {
            AnixSheetGrip()
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Контакты")
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(AnixColors.textPrimary)
                    if !login.isEmpty {
                        Text(login)
                            .font(.system(size: 13))
                            .foregroundStyle(AnixColors.textSecondary)
                    }
                }
                Spacer()
                AnixIconButton("xmark", accessibilityLabel: "Закрыть", color: AnixColors.textSecondary) {
                    dismiss()
                }
            }
            .padding(.leading, 20)
            .padding(.trailing, 8)
            .padding(.bottom, 10)

            if isLoading {
                Spacer()
                ProgressView().tint(AnixColors.indicatorLabel)
                Spacer()
            } else if entries.isEmpty {
                Spacer()
                EmptyStateView(
                    systemImage: "bubble.left",
                    title: "Пользователь не указал контакты"
                )
                Spacer()
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(entries) { entry in
                            HStack(spacing: 14) {
                                Image(systemName: entry.systemImage)
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(entry.accent)
                                    .frame(width: 40, height: 40)
                                    .background(entry.accent.opacity(0.14), in: Circle())

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.platform)
                                        .font(.system(size: 13))
                                        .foregroundStyle(AnixColors.textSecondary)
                                    Text(entry.handle)
                                        .font(.system(size: 15.5, weight: .semibold))
                                        .foregroundStyle(AnixColors.textPrimary)
                                        .lineLimit(1)
                                }

                                Spacer()

                                Button {
                                    Haptics.success()
                                    UIPasteboard.general.string = entry.handle
                                    toast = "Скопировано"
                                } label: {
                                    Image(systemName: "doc.on.doc")
                                        .font(.system(size: 15, weight: .medium))
                                        .foregroundStyle(AnixColors.textSecondary)
                                        .frame(width: 36, height: 36)
                                        .background(AnixColors.background, in: Circle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Скопировать \(entry.platform)")

                                if let url = entry.url {
                                    Button {
                                        Haptics.tap()
                                        openURL(url)
                                    } label: {
                                        Image(systemName: "arrow.up.right")
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundStyle(AnixColors.watchButtonFg)
                                            .frame(width: 36, height: 36)
                                            .background(AnixColors.watchButtonBg, in: Circle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Открыть \(entry.platform)")
                                }
                            }
                            .padding(12)
                            .background(AnixColors.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                    }
                    .padding(.horizontal, AnixLayout.horizontalPadding)
                    .padding(.bottom, 24)
                }
            }
        }
        .background(AnixColors.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .task {
            if let initialSocial {
                social = initialSocial
                return
            }
            isLoading = true
            if profileId == appState.currentProfile?.id {
                // Own profile: v11 has `profile/preference/social` for this.
                social = try? await appState.client.mySocialPages()
            } else {
                social = try? await appState.client.profileSocial(profileId: profileId)
            }
            isLoading = false
        }
        .anixToast($toast)
    }

    private func cleanHandle(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["https://", "http://", "www.", "t.me/", "vk.com/", "instagram.com/", "tiktok.com/"] {
            if s.lowercased().hasPrefix(prefix) {
                s = String(s.dropFirst(prefix.count))
            }
        }
        return s.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }
}
