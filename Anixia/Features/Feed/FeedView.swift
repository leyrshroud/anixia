import SwiftUI
import UIKit
import AnixCore

enum FeedTab: String, CaseIterable, Identifiable, Hashable {
    case myFeed
    case latest
    case channels

    var id: String { rawValue }
}

@MainActor
final class FeedViewModel: ObservableObject {
    @Published var dateFilter: FeedDateFilter = .latest
    @Published private(set) var subscribedChannels: [FeedChannel] = []
    @Published private(set) var recommendedChannels: [FeedChannel] = []
    @Published private(set) var ownChannels: [FeedChannel] = []
    @Published private(set) var isLoadingChannels = false
    @Published var toast: String?

    let myFeedPaginator = Paginator<FeedArticle> { client, page in
        try await client.feedArticles(page: page, latestOnly: false, date: .latest)
    }

    let latestPaginator = Paginator<FeedArticle> { client, page in
        try await client.feedArticles(page: page, latestOnly: true)
    }

    var railChannels: [FeedChannel] {
        subscribedChannels.isEmpty ? recommendedChannels : subscribedChannels
    }

    func changeDateFilter(_ newFilter: FeedDateFilter, client: AnixClient, isAuthenticated: Bool) async {
        guard newFilter != dateFilter else { return }
        dateFilter = newFilter
        myFeedPaginator.reset { client, page in
            try await client.feedArticles(page: page, latestOnly: false, date: newFilter)
        }
        if isAuthenticated {
            await myFeedPaginator.loadIfNeeded(client: client)
        }
    }

    func loadChannelsIfNeeded(client: AnixClient, isAuthenticated: Bool) async {
        guard subscribedChannels.isEmpty && recommendedChannels.isEmpty && !isLoadingChannels else { return }
        await loadChannels(client: client, isAuthenticated: isAuthenticated)
    }

    func loadChannels(client: AnixClient, isAuthenticated: Bool) async {
        isLoadingChannels = true
        defer { isLoadingChannels = false }

        async let recTask = try? client.recommendedChannels(page: 0, isBlog: false, excludeSubscribed: false)
        if isAuthenticated {
            async let subTask = try? client.subscribedChannels(page: 0)
            async let ownTask = try? client.managedChannels(page: 0)
            let (rec, sub, own) = await (recTask, subTask, ownTask)
            recommendedChannels = rec?.content ?? []
            subscribedChannels = sub?.content ?? []
            ownChannels = own ?? []
        } else {
            let rec = await recTask
            recommendedChannels = rec?.content ?? []
            subscribedChannels = []
            ownChannels = []
        }
    }

    /// A channel the user just created: put it at the top of «Мои каналы».
    func addOwnChannel(_ channel: FeedChannel) {
        guard channel.id > 0, !channel.isBlog else { return }
        if !ownChannels.contains(where: { $0.id == channel.id }) {
            ownChannels.insert(channel, at: 0)
        }
        updateChannel(channel)
    }

    /// Refreshes a channel wherever it is already listed. Never adds it to «Мои каналы»:
    /// opening, subscribing to or muting someone else's channel must not make it «mine».
    func updateChannel(_ channel: FeedChannel) {
        if let idx = ownChannels.firstIndex(where: { $0.id == channel.id }) {
            ownChannels[idx] = channel
        }
        if let idx = subscribedChannels.firstIndex(where: { $0.id == channel.id }) {
            subscribedChannels[idx] = channel
        }
        if let idx = recommendedChannels.firstIndex(where: { $0.id == channel.id }) {
            recommendedChannels[idx] = channel
        }
    }

    func removeOwnChannel(id: Int) {
        ownChannels.removeAll { $0.id == id }
        subscribedChannels.removeAll { $0.id == id }
        recommendedChannels.removeAll { $0.id == id }
    }

    func resetForAuthChange(isAuthenticated: Bool) {
        let filter = dateFilter
        myFeedPaginator.reset { client, page in
            try await client.feedArticles(page: page, latestOnly: false, date: filter)
        }
        if !isAuthenticated {
            subscribedChannels = []
            ownChannels = []
        }
    }

    func vote(_ article: FeedArticle, tapped: CommentVoteType, in paginator: Paginator<FeedArticle>, client: AnixClient) async {
        guard tapped != .none else { return }
        let next = CommentVoting.next(current: article.voteType, tapped: tapped)
        let optimistic = article.applyingVote(next)
        paginator.replace(optimistic)
        do {
            try await client.voteArticle(articleId: article.id, vote: tapped)
        } catch {
            paginator.replace(article)
            toast = error.localizedDescription
            Haptics.error()
        }
    }

    func toggleSubscription(for channel: FeedChannel, client: AnixClient) async {
        let target = !channel.isSubscribed
        applyChannelSubscription(channelId: channel.id, subscribed: target)
        do {
            if target {
                try await client.subscribeChannel(channelId: channel.id)
                toast = "Вы подписались на «\(channel.title)»"
            } else {
                try await client.unsubscribeChannel(channelId: channel.id)
                toast = "Вы отписались от «\(channel.title)»"
            }
            Haptics.success()
        } catch {
            applyChannelSubscription(channelId: channel.id, subscribed: !target)
            toast = error.localizedDescription
            Haptics.error()
        }
    }

    func toggleChannelMute(for channel: FeedChannel, client: AnixClient) async -> FeedChannel {
        let target = !channel.isMuted
        do {
            if target {
                try await client.muteChannel(channelId: channel.id)
                toast = "Канал скрыт из ленты и поиска"
            } else {
                try await client.unmuteChannel(channelId: channel.id)
                toast = "Скрытие канала отменено"
            }
            Haptics.success()
            let updated = channel.updatingMuted(target)
            updateChannel(updated)
            return updated
        } catch {
            toast = error.localizedDescription
            Haptics.error()
            return channel
        }
    }

    func toggleChannelNotifications(for channel: FeedChannel, client: AnixClient) async -> FeedChannel {
        let target = !channel.isNotificationsEnabled
        do {
            if target {
                try await client.enableChannelNotifications(channelId: channel.id)
                toast = "Уведомления о новых записях включены"
            } else {
                try await client.disableChannelNotifications(channelId: channel.id)
                toast = "Уведомления о новых записях выключены"
            }
            Haptics.success()
            let updated = channel.updatingNotifications(target)
            updateChannel(updated)
            return updated
        } catch {
            toast = "Не удалось изменить уведомления, попробуйте ещё раз"
            Haptics.error()
            return channel
        }
    }

    private func applyChannelSubscription(channelId: Int, subscribed: Bool) {
        subscribedChannels = subscribedChannels.map {
            $0.id == channelId ? $0.updatingSubscription(subscribed) : $0
        }
        recommendedChannels = recommendedChannels.map {
            $0.id == channelId ? $0.updatingSubscription(subscribed) : $0
        }
        ownChannels = ownChannels.map {
            $0.id == channelId ? $0.updatingSubscription(subscribed) : $0
        }
        if let match = myFeedPaginator.items.first(where: { $0.channel?.id == channelId }) {
            myFeedPaginator.replace(match.updatingChannelSubscribed(subscribed))
        }
        if let match = latestPaginator.items.first(where: { $0.channel?.id == channelId }) {
            latestPaginator.replace(match.updatingChannelSubscribed(subscribed))
        }
    }
}

/// Official Anixart v11 «Лента» tab (`fragment_feed_tabs.xml` + `item_feed_filter_date.xml` + `item_article_preview.xml`).
struct FeedView: View {
    let reselectSignal: Int

    @EnvironmentObject private var appState: AppState
    @Environment(\.anixNavigator) private var navigator
    @StateObject private var viewModel = FeedViewModel()
    @State private var selectedTab: FeedTab = .myFeed
    @State private var showAllChannelsSheet = false
    @State private var selectedChannel: FeedChannel?
    @State private var showCreateChannelSheet = false
    @State private var editingChannel: FeedChannel?

    private let scrollTopID = "feed-top"

    var body: some View {
        VStack(spacing: 0) {
            MainHeaderBar()

            feedTabsBar
                .padding(.horizontal, AnixLayout.horizontalPadding)
                .padding(.bottom, 8)

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        Color.clear.frame(height: 0).id(scrollTopID)

                        switch selectedTab {
                        case .myFeed:
                            myFeedContent
                        case .latest:
                            latestContent
                        case .channels:
                            channelsTabContent
                        }

                        DockBottomSpacer()
                    }
                    .anixReadableWidth()
                }
                .scrollIndicators(.hidden)
                .refreshable {
                    switch selectedTab {
                    case .myFeed:
                        await viewModel.loadChannels(client: appState.client, isAuthenticated: appState.isAuthenticated)
                        if appState.isAuthenticated {
                            await viewModel.myFeedPaginator.refresh(client: appState.client)
                        } else {
                            await viewModel.latestPaginator.refresh(client: appState.client)
                        }
                    case .latest:
                        await viewModel.latestPaginator.refresh(client: appState.client)
                    case .channels:
                        await viewModel.loadChannels(client: appState.client, isAuthenticated: appState.isAuthenticated)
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
        }
        .task {
            await viewModel.loadChannelsIfNeeded(client: appState.client, isAuthenticated: appState.isAuthenticated)
        }
        .onChange(of: appState.isAuthenticated) { authed in
            viewModel.resetForAuthChange(isAuthenticated: authed)
            Task {
                await viewModel.loadChannels(client: appState.client, isAuthenticated: authed)
            }
        }
        .sheet(isPresented: $showAllChannelsSheet) {
            AllChannelsSheet(
                viewModel: viewModel,
                onSelectChannel: { channel in
                    showAllChannelsSheet = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        selectedChannel = channel
                    }
                }
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .sheet(item: $selectedChannel) { channel in
            ChannelDetailSheet(
                channel: channel,
                onToggleSubscribe: { target in
                    guard appState.isAuthenticated else {
                        appState.showAuthSheet = true
                        return
                    }
                    Task { await viewModel.toggleSubscription(for: target, client: appState.client) }
                },
                onToggleNotifications: { target in
                    guard appState.isAuthenticated else {
                        appState.showAuthSheet = true
                        return target
                    }
                    return await viewModel.toggleChannelNotifications(for: target, client: appState.client)
                },
                onToggleMute: { target in
                    guard appState.isAuthenticated else {
                        appState.showAuthSheet = true
                        return target
                    }
                    return await viewModel.toggleChannelMute(for: target, client: appState.client)
                },
                onChannelUpdated: { updated in
                    viewModel.updateChannel(updated)
                },
                onChannelDeleted: { deletedId in
                    viewModel.removeOwnChannel(id: deletedId)
                    selectedChannel = nil
                },
                onOpenArticle: { article in
                    selectedChannel = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        navigator.push(.article(article))
                    }
                },
                onOpenProfile: { profileId in
                    selectedChannel = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        navigator.push(.profile(profileId))
                    }
                }
            )
            .environmentObject(appState)
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .fullScreenCover(isPresented: $showCreateChannelSheet) {
            ChannelEditorSheet(mode: .create) { created in
                viewModel.addOwnChannel(created)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    selectedChannel = created
                }
            }
            .environmentObject(appState)
        }
        .fullScreenCover(item: $editingChannel) { channel in
            ChannelEditorSheet(
                mode: .edit(channel),
                onSaved: { updated in
                    viewModel.updateChannel(updated)
                },
                onDeleted: { deletedId in
                    viewModel.removeOwnChannel(id: deletedId)
                }
            )
            .environmentObject(appState)
        }
        .anixToast($viewModel.toast)
    }

    // MARK: - Compact Left-Aligned Capsule Tab Bar (`fragment_feed_tabs.xml`)

    private var feedTabsBar: some View {
        HStack {
            HStack(spacing: 2) {
                feedTabButton(.myFeed) {
                    Text("Моя лента")
                        .font(.system(size: 13.5, weight: selectedTab == .myFeed ? .semibold : .medium))
                        .padding(.horizontal, 14)
                }
                feedTabButton(.latest) {
                    Text("Свежее")
                        .font(.system(size: 13.5, weight: selectedTab == .latest ? .semibold : .medium))
                        .padding(.horizontal, 14)
                }
                feedTabButton(.channels) {
                    Image(systemName: selectedTab == .channels ? "star.fill" : "star")
                        .font(.system(size: 14, weight: .medium))
                        .padding(.horizontal, 13)
                }
            }
            .padding(3)
            .background(AnixColors.surface.opacity(0.6), in: Capsule())
            .overlay(Capsule().strokeBorder(AnixColors.border, lineWidth: 1))

            Spacer()
        }
    }

    private func feedTabButton<Label: View>(_ tab: FeedTab, @ViewBuilder label: () -> Label) -> some View {
        let isSelected = selectedTab == tab
        return Button {
            Haptics.selection()
            withAnimation(.easeInOut(duration: 0.18)) {
                selectedTab = tab
            }
        } label: {
            label()
                .foregroundStyle(isSelected ? AnixColors.indicatorLabel : AnixColors.textSecondaryLight)
                .frame(height: 32)
                .background(
                    Group {
                        if isSelected {
                            Capsule().fill(AnixColors.indicator)
                        }
                    }
                )
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Tab 1: Моя лента

    private var myFeedContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            filterDateRow
            channelsRail

            if appState.isAuthenticated {
                FeedArticlesList(
                    paginator: viewModel.myFeedPaginator,
                    emptyIcon: "newspaper",
                    emptyTitle: "Лента пока пуста",
                    emptyMessage: "Подпишитесь на каналы выше или откройте вкладку «Свежее».",
                    onOpenArticle: { navigator.push(.article($0)) },
                    onOpenChannel: { selectedChannel = $0 },
                    onOpenProfile: { navigator.push(.profile($0)) },
                    onVote: { article, tapped in
                        Task { await viewModel.vote(article, tapped: tapped, in: viewModel.myFeedPaginator, client: appState.client) }
                    },
                    onToggleSubscribe: { channel in
                        Task { await viewModel.toggleSubscription(for: channel, client: appState.client) }
                    }
                )
            } else {
                signInCompactBanner

                FeedArticlesList(
                    paginator: viewModel.latestPaginator,
                    emptyIcon: "newspaper",
                    emptyTitle: "Пока пусто",
                    emptyMessage: "Записи скоро появятся.",
                    onOpenArticle: { navigator.push(.article($0)) },
                    onOpenChannel: { selectedChannel = $0 },
                    onOpenProfile: { navigator.push(.profile($0)) },
                    onVote: { _, _ in appState.showAuthSheet = true },
                    onToggleSubscribe: { _ in appState.showAuthSheet = true }
                )
            }
        }
        .padding(.top, 2)
    }

    private var filterDateRow: some View {
        HStack {
            Menu {
                ForEach(FeedDateFilter.allCases) { option in
                    Button {
                        Haptics.selection()
                        Task {
                            await viewModel.changeDateFilter(
                                option,
                                client: appState.client,
                                isAuthenticated: appState.isAuthenticated
                            )
                        }
                    } label: {
                        HStack {
                            Text(option.title)
                            if viewModel.dateFilter == option {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(viewModel.dateFilter.title)
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(AnixColors.textPrimary)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(AnixColors.textSecondaryLight)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Spacer()

            Button {
                Haptics.tap()
                showAllChannelsSheet = true
            } label: {
                Text("Все")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(AnixColors.indicatorLabel)
                    .padding(.vertical, 6)
                    .padding(.horizontal, 8)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, AnixLayout.horizontalPadding)
    }

    @ViewBuilder
    private var channelsRail: some View {
        let channels = viewModel.railChannels
        if !channels.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(channels) { channel in
                        Button {
                            Haptics.tap()
                            selectedChannel = channel
                        } label: {
                            VStack(spacing: 6) {
                                ZStack(alignment: .topTrailing) {
                                    AvatarView(
                                        urlString: channel.avatar,
                                        size: 68,
                                        animationURL: channel.avatarAnimation
                                    )
                                    .overlay(
                                        Circle()
                                            .strokeBorder(AnixColors.border, lineWidth: 1)
                                    )

                                    if channel.recentArticleCount > 0 {
                                        Circle()
                                            .fill(AnixColors.badgeRed)
                                            .frame(width: 10, height: 10)
                                            .overlay(
                                                Circle()
                                                    .strokeBorder(AnixColors.card, lineWidth: 2)
                                            )
                                            .offset(x: -3, y: 3)
                                    }
                                }

                                Text(channel.title.isEmpty ? "Канал" : channel.title)
                                    .font(.system(size: 12))
                                    .foregroundStyle(AnixColors.textPrimary)
                                    .lineLimit(1)
                                    .frame(width: 74)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
            }
            .padding(.vertical, 12)
            .background(AnixColors.card.opacity(0.65), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(AnixColors.border, lineWidth: 1)
            )
            .padding(.horizontal, AnixLayout.horizontalPadding)
        } else if viewModel.isLoadingChannels {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(0..<5, id: \.self) { _ in
                        VStack(spacing: 6) {
                            SkeletonView(width: 68, height: 68, cornerRadius: 34)
                            SkeletonView(width: 58, height: 12, cornerRadius: 4)
                        }
                    }
                }
                .padding(.horizontal, 12)
            }
            .padding(.vertical, 12)
            .background(AnixColors.card.opacity(0.65), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .padding(.horizontal, AnixLayout.horizontalPadding)
        }
    }

    private var signInCompactBanner: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Персональная лента")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(AnixColors.textPrimary)
                Text("Войдите, чтобы видеть посты ваших подписок.")
                    .font(.system(size: 12))
                    .foregroundStyle(AnixColors.textSecondary)
            }
            Spacer(minLength: 8)
            Button {
                appState.showAuthSheet = true
            } label: {
                Text("Войти")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AnixColors.watchButtonFg)
                    .padding(.horizontal, 14)
                    .frame(height: 32)
                    .background(AnixColors.watchButtonBg, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .anixCard(radius: 16, fill: AnixColors.card)
        .padding(.horizontal, AnixLayout.horizontalPadding)
    }

    // MARK: - Tab 2: Свежее

    private var latestContent: some View {
        FeedArticlesList(
            paginator: viewModel.latestPaginator,
            emptyIcon: "newspaper",
            emptyTitle: "Пока пусто",
            emptyMessage: "Пока нет свежих записей.",
            onOpenArticle: { navigator.push(.article($0)) },
            onOpenChannel: { selectedChannel = $0 },
            onOpenProfile: { navigator.push(.profile($0)) },
            onVote: { article, tapped in
                guard appState.isAuthenticated else {
                    appState.showAuthSheet = true
                    return
                }
                Task { await viewModel.vote(article, tapped: tapped, in: viewModel.latestPaginator, client: appState.client) }
            },
            onToggleSubscribe: { channel in
                guard appState.isAuthenticated else {
                    appState.showAuthSheet = true
                    return
                }
                Task { await viewModel.toggleSubscription(for: channel, client: appState.client) }
            }
        )
        .padding(.top, 4)
    }

    // MARK: - Tab 3: ☆ Мои каналы / Управление каналами

    private var channelsTabContent: some View {
        Group {
            if !appState.isAuthenticated {
                EmptyStateView.invite(
                    title: "Управление каналами",
                    message: "Войдите в аккаунт, чтобы создать свой канал и публиковать записи."
                ) {
                    appState.showAuthSheet = true
                }
                .padding(.top, 56)
            } else if viewModel.isLoadingChannels && viewModel.ownChannels.isEmpty {
                VStack(spacing: 10) {
                    ForEach(0..<3, id: \.self) { _ in
                        HStack(spacing: 12) {
                            SkeletonView(width: 52, height: 52, cornerRadius: 26)
                            VStack(alignment: .leading, spacing: 6) {
                                SkeletonView(width: 160, height: 15, cornerRadius: 4)
                                SkeletonView(width: 110, height: 12, cornerRadius: 4)
                            }
                            Spacer()
                        }
                        .padding(14)
                        .background(AnixColors.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }
                .padding(.horizontal, AnixLayout.horizontalPadding)
                .padding(.top, 16)
            } else if viewModel.ownChannels.isEmpty {
                VStack(spacing: 14) {
                    // The original Anixart mascot (`item_own_channels_empty`).
                    Image("OwnChannelsEmpty")
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(width: 196, height: 196)
                        .accessibilityHidden(true)
                        .padding(.bottom, 6)

                    Text("Ой, а управлять-то нечем!")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(AnixColors.textPrimary)
                        .multilineTextAlignment(.center)

                    Text("Создай свой первый канал прямо сейчас")
                        .font(.system(size: 15))
                        .foregroundStyle(AnixColors.textSecondary)
                        .multilineTextAlignment(.center)

                    Button {
                        Haptics.tap()
                        showCreateChannelSheet = true
                    } label: {
                        Text("Создать")
                            .font(.system(size: 15.5, weight: .semibold))
                            .foregroundStyle(AnixColors.watchButtonFg)
                            .frame(minWidth: 200)
                            .frame(height: 48)
                            .background(AnixColors.watchButtonBg, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 10)
                }
                .padding(.horizontal, 32)
                .padding(.top, 72)
                .frame(maxWidth: .infinity)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        HStack(spacing: 8) {
                            Text("Мои каналы")
                                .font(.system(size: 19, weight: .bold))
                                .foregroundStyle(AnixColors.textPrimary)
                            Text("\(viewModel.ownChannels.count)")
                                .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                                .foregroundStyle(AnixColors.textSecondaryLight)
                                .padding(.horizontal, 8)
                                .frame(height: 22)
                                .background(AnixColors.surface, in: Capsule())
                        }

                        Spacer()

                        Button {
                            Haptics.tap()
                            showCreateChannelSheet = true
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "plus")
                                    .font(.system(size: 12, weight: .bold))
                                Text("Создать")
                                    .font(.system(size: 13.5, weight: .semibold))
                            }
                            .foregroundStyle(AnixColors.watchButtonFg)
                            .padding(.horizontal, 14)
                            .frame(height: 34)
                            .background(AnixColors.watchButtonBg, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, AnixLayout.horizontalPadding)

                    VStack(spacing: 8) {
                        ForEach(viewModel.ownChannels) { channel in
                            managedChannelCard(channel)
                        }
                    }
                    .padding(.horizontal, AnixLayout.horizontalPadding)
                }
                .padding(.top, 8)
            }
        }
    }

    private func managedChannelCard(_ channel: FeedChannel) -> some View {
        HStack(spacing: 12) {
            Button {
                Haptics.tap()
                selectedChannel = channel
            } label: {
                HStack(spacing: 12) {
                    AvatarView(urlString: channel.avatar, size: 52, animationURL: channel.avatarAnimation)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 5) {
                            Text(channel.title.isEmpty ? "Канал" : channel.title)
                                .font(.system(size: 15.5, weight: .semibold))
                                .foregroundStyle(AnixColors.textPrimary)
                                .lineLimit(1)
                            if channel.isVerified {
                                Image(systemName: "checkmark.seal.fill")
                                    .font(.system(size: 13))
                                    .foregroundStyle(AnixColors.verifiedBlue)
                            }
                        }

                        HStack(spacing: 6) {
                            Text(roleLabel(for: channel))
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(AnixColors.indicatorLabel)
                                .padding(.horizontal, 7)
                                .frame(height: 19)
                                .background(AnixColors.indicator.opacity(0.65), in: Capsule())

                            Text("\(AnixFormat.compact(channel.subscriberCount)) подписч. · \(AnixFormat.compact(channel.articleCount)) зап.")
                                .font(.system(size: 12.5))
                                .foregroundStyle(AnixColors.textSecondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                Haptics.tap()
                editingChannel = channel
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(AnixColors.textSecondaryLight)
                    .frame(width: 38, height: 38)
                    .background(AnixColors.surface, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Настройки канала")
        }
        .padding(12)
        .background(AnixColors.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(AnixColors.border, lineWidth: 1)
        )
    }

    private func roleLabel(for channel: FeedChannel) -> String {
        if channel.isBlog { return "Блог" }
        if channel.isChannelCreator { return "Создатель" }
        return "Админ"
    }
}

// MARK: - Feed Articles List

private struct FeedArticlesList: View {
    @ObservedObject var paginator: Paginator<FeedArticle>
    let emptyIcon: String
    let emptyTitle: String
    let emptyMessage: String
    let onOpenArticle: (FeedArticle) -> Void
    let onOpenChannel: (FeedChannel) -> Void
    let onOpenProfile: (Int) -> Void
    let onVote: (FeedArticle, CommentVoteType) -> Void
    let onToggleSubscribe: (FeedChannel) -> Void
    var onPinToggle: ((FeedArticle) -> Void)? = nil
    var onEditArticle: ((FeedArticle) -> Void)? = nil
    var onDeleteArticle: ((FeedArticle) -> Void)? = nil

    @EnvironmentObject private var appState: AppState

    var body: some View {
        Group {
            if paginator.items.isEmpty && (paginator.isLoading || !paginator.hasLoaded) {
                VStack(spacing: 10) {
                    ForEach(0..<3, id: \.self) { _ in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 10) {
                                SkeletonView(width: 36, height: 36, cornerRadius: 18)
                                VStack(alignment: .leading, spacing: 4) {
                                    SkeletonView(width: 130, height: 14, cornerRadius: 4)
                                    SkeletonView(width: 80, height: 11, cornerRadius: 4)
                                }
                            }
                            .padding(.horizontal, 16)
                            SkeletonView(width: 240, height: 14, cornerRadius: 4)
                                .padding(.horizontal, 16)
                            SkeletonView(height: 220, cornerRadius: 0)
                        }
                        .padding(.vertical, 14)
                        .background(AnixColors.card)
                    }
                }
            } else if paginator.items.isEmpty, let error = paginator.errorMessage {
                EmptyStateView.error(error) {
                    Task { await paginator.refresh(client: appState.client) }
                }
                .padding(.top, 32)
            } else if paginator.items.isEmpty {
                EmptyStateView(
                    systemImage: emptyIcon,
                    title: emptyTitle,
                    message: emptyMessage
                )
                .padding(.top, 40)
            } else {
                LazyVStack(spacing: 8) {
                    ForEach(paginator.items) { article in
                        FeedPostCard(
                            article: article,
                            onOpenArticle: { onOpenArticle(article) },
                            onOpenChannel: {
                                if let ch = article.channel, ch.id > 0 {
                                    onOpenChannel(ch)
                                }
                            },
                            onOpenProfile: onOpenProfile,
                            onVote: { tapped in onVote(article, tapped) },
                            onToggleSubscribe: {
                                if let ch = article.channel, ch.id > 0 {
                                    onToggleSubscribe(ch)
                                }
                            },
                            onPinToggle: onPinToggle.map { cb in { cb(article) } },
                            onEditArticle: onEditArticle.map { cb in { cb(article) } },
                            onDeleteArticle: onDeleteArticle.map { cb in { cb(article) } }
                        )
                        .onAppear {
                            Task { await paginator.loadMoreIfNeeded(current: article, client: appState.client) }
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
        .task(id: PaginatorLoadKey(paginator)) {
            await paginator.loadIfNeeded(client: appState.client)
        }
    }
}

// MARK: - Feed Post Card (`item_article_preview.xml`, exact match to Screenshot #2)

private struct FeedPostCard: View {
    let article: FeedArticle
    let onOpenArticle: () -> Void
    let onOpenChannel: () -> Void
    let onOpenProfile: (Int) -> Void
    let onVote: (CommentVoteType) -> Void
    let onToggleSubscribe: () -> Void
    var onPinToggle: (() -> Void)? = nil
    var onEditArticle: (() -> Void)? = nil
    var onDeleteArticle: (() -> Void)? = nil

    private var shareURL: URL? {
        URL(string: "https://anixart.tv/article/\(article.id)")
    }

    private var inlineBlocks: [FeedArticleBlock] {
        Array(article.blocks.prefix(4))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Header
            HStack(spacing: 10) {
                Button(action: onOpenChannel) {
                    HStack(spacing: 10) {
                        if article.isPinned {
                            Image(systemName: "pin.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(AnixColors.textTertiary)
                                .rotationEffect(.degrees(45))
                        }
                        AvatarView(
                            urlString: article.channel?.avatar ?? article.author?.avatar ?? "",
                            size: 36
                        )
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 4) {
                                Text(article.channel?.title ?? article.author?.login ?? "Запись")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(AnixColors.textPrimary)
                                    .lineLimit(1)
                                if article.channel?.isVerified == true || article.author?.isVerified == true {
                                    Image(systemName: "checkmark.seal.fill")
                                        .font(.system(size: 12))
                                        .foregroundStyle(AnixColors.verifiedBlue)
                                }
                            }
                            Text(FeedDateFormatter.articleTimestamp(article.creationDate))
                                .font(.system(size: 12))
                                .foregroundStyle(AnixColors.textTertiary)
                                .lineLimit(1)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer(minLength: 6)

                if let ch = article.channel, ch.id > 0 {
                    Button {
                        Haptics.tap()
                        onToggleSubscribe()
                    } label: {
                        Text(ch.isSubscribed ? "Вы подписаны" : "Подписаться")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(ch.isSubscribed ? AnixColors.textSecondaryLight : AnixColors.textPrimary)
                            .padding(.horizontal, 12)
                            .frame(height: 30)
                            .background(
                                ch.isSubscribed ? AnixColors.surfaceBlock : AnixColors.surface,
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(AnixColors.border, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                }

                Menu {
                    Button(action: onOpenArticle) {
                        Label("Открыть запись", systemImage: "doc.text")
                    }
                    if let onPinToggle {
                        Button(action: onPinToggle) {
                            Label(
                                article.isPinned ? "Открепить" : "Закрепить",
                                systemImage: article.isPinned ? "pin.slash" : "pin"
                            )
                        }
                    }
                    if let onEditArticle {
                        Button(action: onEditArticle) {
                            Label("Редактировать", systemImage: "pencil")
                        }
                    }
                    if let shareURL {
                        ShareLink(item: shareURL) {
                            Label("Поделиться", systemImage: "square.and.arrow.up")
                        }
                    }
                    Button {
                        UIPasteboard.general.string = "https://anixart.tv/article/\(article.id)"
                        Haptics.success()
                    } label: {
                        Label("Скопировать ссылку", systemImage: "doc.on.doc")
                    }
                    if let onDeleteArticle {
                        Divider()
                        Button(role: .destructive, action: onDeleteArticle) {
                            Label("Удалить запись", systemImage: "trash")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(AnixColors.textSecondary)
                        .rotationEffect(.degrees(90))
                        .frame(width: 28, height: 34)
                        .contentShape(Rectangle())
                }
            }
            .padding(.horizontal, 16)

            // Body (inline rich EditorJS blocks)
            VStack(alignment: .leading, spacing: 8) {
                if article.blocks.isEmpty {
                    if !article.title.isEmpty {
                        Text(FeedHTML.stripTags(article.title))
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(AnixColors.textPrimary)
                            .padding(.horizontal, 16)
                    }
                    if !article.summaryText.isEmpty {
                        Text(FeedHTML.attributedString(from: article.summaryText, fontSize: 15, textColor: AnixColors.textBody))
                            .lineSpacing(3)
                            .lineLimit(8)
                            .padding(.horizontal, 16)
                    }
                    if !article.previewImage.isEmpty {
                        Color.clear
                            .aspectRatio(4.0 / 3.0, contentMode: .fit)
                            .overlay(AsyncPosterImage(urlString: article.previewImage, contentMode: .fill, showsPlaceholderIcon: false))
                            .clipped()
                    }
                } else {
                    ForEach(inlineBlocks) { block in
                        FeedBlockRenderer(block: block, isPreview: true) { _ in
                            onOpenArticle()
                        }
                    }

                    if article.blocks.count > 4 {
                        Button(action: onOpenArticle) {
                            Text("Читать полностью")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(AnixColors.indicatorLabel)
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 16)
                    }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                Haptics.tap()
                onOpenArticle()
            }

            // Signed author line
            if article.isSigned, let author = article.author, !author.login.isEmpty {
                Button {
                    if author.id > 0 {
                        Haptics.tap()
                        onOpenProfile(author.id)
                    }
                } label: {
                    Text("Автор: \(author.login)")
                        .font(.system(size: 13))
                        .foregroundStyle(AnixColors.textSecondary)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 16)
            }

            // Footer actions
            HStack(spacing: 10) {
                Button {
                    Haptics.tap()
                    onOpenArticle()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "bubble.left")
                            .font(.system(size: 13))
                        Text(AnixFormat.compact(article.commentCount))
                            .font(.system(size: 13, weight: .medium).monospacedDigit())
                    }
                    .foregroundStyle(AnixColors.textSecondaryLight)
                    .padding(.horizontal, 12)
                    .frame(height: 32)
                    .background(AnixColors.surface, in: Capsule())
                }
                .buttonStyle(.plain)

                if let shareURL {
                    ShareLink(item: shareURL) {
                        HStack(spacing: 5) {
                            Image(systemName: "arrowshape.turn.up.right")
                                .font(.system(size: 13))
                            Text(AnixFormat.compact(article.repostCount))
                                .font(.system(size: 13, weight: .medium).monospacedDigit())
                        }
                        .foregroundStyle(AnixColors.textSecondaryLight)
                        .padding(.horizontal, 12)
                        .frame(height: 32)
                        .background(AnixColors.surface, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                HStack(spacing: 2) {
                    Button {
                        Haptics.tap()
                        onVote(.dislike)
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(article.voteType == .dislike ? AnixColors.voteNegative : AnixColors.textTertiary)
                            .frame(width: 34, height: 34)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Text("\(article.voteCount)")
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .foregroundStyle(CommentVoting.scoreColor(article.voteCount))
                        .frame(minWidth: 24)

                    Button {
                        Haptics.tap()
                        onVote(.like)
                    } label: {
                        Image(systemName: "chevron.up")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(article.voteType == .like ? AnixColors.votePositive : AnixColors.textTertiary)
                            .frame(width: 34, height: 34)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)

            // Popular comment preview
            if let pop = article.popularComment, !pop.message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button {
                    Haptics.tap()
                    onOpenArticle()
                } label: {
                    HStack(spacing: 8) {
                        AvatarView(urlString: pop.profile?.avatar ?? "", size: 26)
                        Text(FeedHTML.stripTags(pop.message))
                            .font(.system(size: 13.5))
                            .foregroundStyle(AnixColors.textBody)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 14)
        .background(AnixColors.card)
    }
}

// MARK: - Channel Row (`item_channel.xml`)

private struct ChannelRowView: View {
    let channel: FeedChannel
    let onTap: () -> Void
    let onToggleSubscribe: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onTap) {
                HStack(spacing: 12) {
                    AvatarView(urlString: channel.avatar, size: 48, animationURL: channel.avatarAnimation)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            Text(channel.title.isEmpty ? "Канал" : channel.title)
                                .font(.system(size: 15.5, weight: .semibold))
                                .foregroundStyle(AnixColors.textPrimary)
                                .lineLimit(1)
                            if channel.isVerified {
                                Image(systemName: "checkmark.seal.fill")
                                    .font(.system(size: 13))
                                    .foregroundStyle(AnixColors.verifiedBlue)
                            }
                        }
                        Text("\(AnixFormat.compact(channel.subscriberCount)) подписч.")
                            .font(.system(size: 13))
                            .foregroundStyle(AnixColors.textSecondary)
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                Haptics.tap()
                onToggleSubscribe()
            } label: {
                Image(systemName: channel.isSubscribed ? "checkmark.square" : "plus.app")
                    .font(.system(size: 22))
                    .foregroundStyle(channel.isSubscribed ? AnixColors.votePositive : AnixColors.indicatorLabel)
                    .frame(width: 40, height: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, AnixLayout.horizontalPadding)
        .padding(.vertical, 8)
    }
}

// MARK: - All Channels Sheet

private struct AllChannelsSheet: View {
    @ObservedObject var viewModel: FeedViewModel
    let onSelectChannel: (FeedChannel) -> Void

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            AnixColors.background.ignoresSafeArea()

            VStack(spacing: 0) {
                HStack {
                    Text("Каналы")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(AnixColors.textPrimary)
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        AnixSquareIcon(systemName: "xmark", size: 36)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, AnixLayout.horizontalPadding)
                .padding(.top, 18)
                .padding(.bottom, 12)

                Rectangle()
                    .fill(AnixColors.border)
                    .frame(height: 1)

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if !viewModel.subscribedChannels.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                AnixSectionHeader("Подписки", count: viewModel.subscribedChannels.count)
                                ForEach(viewModel.subscribedChannels) { channel in
                                    ChannelRowView(
                                        channel: channel,
                                        onTap: { onSelectChannel(channel) },
                                        onToggleSubscribe: {
                                            Task { await viewModel.toggleSubscription(for: channel, client: appState.client) }
                                        }
                                    )
                                }
                            }
                        }

                        if !viewModel.recommendedChannels.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                AnixSectionHeader("Рекомендуемые", count: viewModel.recommendedChannels.count)
                                ForEach(viewModel.recommendedChannels) { channel in
                                    ChannelRowView(
                                        channel: channel,
                                        onTap: { onSelectChannel(channel) },
                                        onToggleSubscribe: {
                                            guard appState.isAuthenticated else {
                                                appState.showAuthSheet = true
                                                return
                                            }
                                            Task { await viewModel.toggleSubscription(for: channel, client: appState.client) }
                                        }
                                    )
                                }
                            }
                        }
                    }
                    .padding(.vertical, 14)
                }
            }
        }
    }
}

// MARK: - Channel Detail Sheet

private struct ChannelDetailSheet: View {
    @AppStorage(AppPreferenceKeys.economyMode) private var economyMode = false
    @State private var channel: FeedChannel
    @State private var suggestionCount: Int = 0
    @State private var showEditSheet = false
    @State private var composerMode: ArticleComposerSheet.Mode?
    @State private var showSuggestionsSheet = false
    @State private var pendingDeleteArticle: FeedArticle?
    @State private var toast: String?

    let onToggleSubscribe: (FeedChannel) -> Void
    let onToggleNotifications: (FeedChannel) async -> FeedChannel
    let onToggleMute: (FeedChannel) async -> FeedChannel
    let onChannelUpdated: (FeedChannel) -> Void
    let onChannelDeleted: (Int) -> Void
    let onOpenArticle: (FeedArticle) -> Void
    let onOpenProfile: (Int) -> Void

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @StateObject private var paginator: Paginator<FeedArticle>

    private var shareURL: URL? {
        URL(string: "https://anixart.tv/channel/\(channel.id)")
    }

    init(
        channel: FeedChannel,
        onToggleSubscribe: @escaping (FeedChannel) -> Void,
        onToggleNotifications: @escaping (FeedChannel) async -> FeedChannel,
        onToggleMute: @escaping (FeedChannel) async -> FeedChannel,
        onChannelUpdated: @escaping (FeedChannel) -> Void,
        onChannelDeleted: @escaping (Int) -> Void,
        onOpenArticle: @escaping (FeedArticle) -> Void,
        onOpenProfile: @escaping (Int) -> Void
    ) {
        _channel = State(initialValue: channel)
        self.onToggleSubscribe = onToggleSubscribe
        self.onToggleNotifications = onToggleNotifications
        self.onToggleMute = onToggleMute
        self.onChannelUpdated = onChannelUpdated
        self.onChannelDeleted = onChannelDeleted
        self.onOpenArticle = onOpenArticle
        self.onOpenProfile = onOpenProfile
        let id = channel.id
        _paginator = StateObject(wrappedValue: Paginator<FeedArticle> { client, page in
            try await client.channelArticles(channelId: id, page: page)
        })
    }

    var body: some View {
        ZStack(alignment: .top) {
            AnixColors.background.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 0) {
                    heroHeader
                    identityAndActions
                    articlesSection
                }
                .padding(.bottom, 32)
            }
            .ignoresSafeArea(edges: .top)
            .scrollIndicators(.hidden)
            .refreshable {
                await loadChannelDetails()
                await paginator.refresh(client: appState.client)
            }

            // Floating close button
            HStack {
                Spacer()
                Button {
                    Haptics.tap()
                    dismiss()
                } label: {
                    FloatingSquircleIcon(systemName: "xmark")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Закрыть")
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)
        }
        .preferredColorScheme(.dark)
        .task {
            await loadChannelDetails()
        }
        .fullScreenCover(isPresented: $showEditSheet) {
            ChannelEditorSheet(
                mode: .edit(channel),
                onSaved: { updated in
                    channel = updated
                    onChannelUpdated(updated)
                },
                onDeleted: { deletedId in
                    onChannelDeleted(deletedId)
                    dismiss()
                }
            )
            .environmentObject(appState)
        }
        .fullScreenCover(isPresented: Binding(
            get: { composerMode != nil },
            set: { if !$0 { composerMode = nil } }
        )) {
            if let mode = composerMode {
                ArticleComposerSheet(mode: mode) { _ in
                    composerMode = nil
                    if mode.isSuggestion {
                        toast = "Запись отправлена на рассмотрение"
                    } else {
                        toast = mode.isEditMode ? "Запись обновлена" : "Запись опубликована!"
                        Task {
                            await loadChannelDetails()
                            await paginator.refresh(client: appState.client)
                        }
                    }
                }
                .environmentObject(appState)
            }
        }
        .sheet(isPresented: $showSuggestionsSheet) {
            ChannelSuggestionsSheet(channel: channel) {
                Task {
                    await loadChannelDetails()
                    await paginator.refresh(client: appState.client)
                }
            }
            .environmentObject(appState)
            .presentationDetents([.large])
            .presentationDragIndicator(.hidden)
        }
        .alert("Удалить запись?", isPresented: Binding(
            get: { pendingDeleteArticle != nil },
            set: { if !$0 { pendingDeleteArticle = nil } }
        )) {
            Button("Отмена", role: .cancel) { pendingDeleteArticle = nil }
            Button("Удалить", role: .destructive) {
                if let target = pendingDeleteArticle {
                    pendingDeleteArticle = nil
                    Task { await deleteArticle(target) }
                }
            }
        } message: {
            Text("Запись будет удалена из канала без возможности восстановления.")
        }
        .anixToast($toast)
    }

    private var heroHeader: some View {
        ZStack(alignment: .bottomLeading) {
            VStack(spacing: 0) {
                ZStack {
                    if !economyMode, !channel.coverAnimation.isEmpty {
                        LoopVideoView(urlString: channel.coverAnimation)
                    } else if !channel.cover.isEmpty {
                        AsyncPosterImage(
                            urlString: channel.cover,
                            contentMode: .fill,
                            showsPlaceholderIcon: false
                        )
                    } else {
                        LinearGradient(
                            colors: [Color(hex: "#292630"), Color(hex: "#18181A")],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 160)
                .clipped()
                .overlay(
                    LinearGradient(
                        colors: [Color.black.opacity(0.35), .clear, Color.black.opacity(0.3)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

                CornerRadiiRectangle(topLeading: 22, topTrailing: 22)
                    .fill(AnixColors.background)
                    .frame(height: 44)
                    .offset(y: -22)
                    .padding(.bottom, -22)
            }

            AvatarView(urlString: channel.avatar, size: 82, animationURL: channel.avatarAnimation)
                .overlay(Circle().strokeBorder(AnixColors.background, lineWidth: 4))
                .padding(.leading, AnixLayout.horizontalPadding)
                .padding(.bottom, 4)
        }
    }

    private var identityAndActions: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Text(channel.title.isEmpty ? "Канал" : channel.title)
                        .font(.system(size: 21, weight: .bold))
                        .foregroundStyle(AnixColors.textPrimary)
                        .lineLimit(2)
                    if channel.isVerified {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(AnixColors.verifiedBlue)
                    }
                }

                Text("\(AnixFormat.compact(channel.subscriberCount)) подписчиков · \(AnixFormat.compact(channel.articleCount)) записей")
                    .font(.system(size: 13.5))
                    .foregroundStyle(AnixColors.textSecondary)

                if !channel.description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(FeedHTML.stripTags(channel.description))
                        .font(.system(size: 14))
                        .foregroundStyle(AnixColors.textBody)
                        .padding(.top, 4)
                }
            }

            // Action row
            HStack(spacing: 8) {
                if channel.canManageChannel {
                    Button {
                        Haptics.tap()
                        composerMode = .create(channel)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "square.and.pencil")
                                .font(.system(size: 14, weight: .semibold))
                            Text("Написать запись")
                                .font(.system(size: 14.5, weight: .semibold))
                        }
                        .foregroundStyle(AnixColors.watchButtonFg)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(AnixColors.watchButtonBg, in: Capsule())
                    }
                    .buttonStyle(.plain)

                    Button {
                        Haptics.tap()
                        showEditSheet = true
                    } label: {
                        Image(systemName: "gearshape")
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(AnixColors.textPrimary)
                            .frame(width: 44, height: 44)
                            .background(AnixColors.surface, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Настройки канала")
                } else {
                    Button {
                        guard appState.isAuthenticated else {
                            appState.showAuthSheet = true
                            return
                        }
                        let next = !channel.isSubscribed
                        channel = channel.updatingSubscription(next)
                        onToggleSubscribe(channel)
                    } label: {
                        Text(channel.isSubscribed ? "Вы подписаны" : "Подписаться")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(channel.isSubscribed ? AnixColors.textPrimary : AnixColors.watchButtonFg)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(
                                channel.isSubscribed ? AnixColors.surface : AnixColors.watchButtonBg,
                                in: Capsule()
                            )
                    }
                    .buttonStyle(.plain)

                    if channel.isSubscribed {
                        Button {
                            Haptics.tap()
                            Task {
                                channel = await onToggleNotifications(channel)
                            }
                        } label: {
                            Image(systemName: channel.isNotificationsEnabled ? "bell.fill" : "bell")
                                .font(.system(size: 17, weight: .medium))
                                .foregroundStyle(channel.isNotificationsEnabled ? AnixColors.indicatorLabel : AnixColors.textPrimary)
                                .frame(width: 44, height: 44)
                                .background(
                                    channel.isNotificationsEnabled ? AnixColors.indicator : AnixColors.surface,
                                    in: Circle()
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Уведомления канала")
                    }
                }

                Menu {
                    if channel.canManageChannel {
                        Button {
                            showEditSheet = true
                        } label: {
                            Label("Управление каналом", systemImage: "gearshape")
                        }
                        Button {
                            showSuggestionsSheet = true
                        } label: {
                            Label(
                                suggestionCount > 0 ? "Предложенные (\(suggestionCount))" : "Предложенные записи",
                                systemImage: "tray"
                            )
                        }
                    } else if channel.isArticleSuggestionEnabled {
                        Button {
                            guard appState.isAuthenticated else {
                                appState.showAuthSheet = true
                                return
                            }
                            composerMode = .suggest(channel)
                        } label: {
                            Label("Предложить запись", systemImage: "square.and.pencil")
                        }
                    }

                    if let shareURL {
                        ShareLink(item: shareURL) {
                            Label("Поделиться", systemImage: "square.and.arrow.up")
                        }
                    }

                    Button {
                        UIPasteboard.general.string = "https://anixart.tv/channel/\(channel.id)"
                        toast = "Ссылка на канал скопирована"
                        Haptics.success()
                    } label: {
                        Label("Скопировать ссылку", systemImage: "doc.on.doc")
                    }

                    if !channel.canManageChannel && appState.isAuthenticated {
                        Divider()
                        Button {
                            Task {
                                channel = await onToggleMute(channel)
                            }
                        } label: {
                            Label(
                                channel.isMuted ? "Показать канал" : "Скрыть канал",
                                systemImage: channel.isMuted ? "eye" : "eye.slash"
                            )
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(AnixColors.textPrimary)
                        .frame(width: 44, height: 44)
                        .background(AnixColors.surface, in: Circle())
                }
            }
            .padding(.top, 4)

            if channel.canManageChannel && (suggestionCount > 0 || channel.isArticleSuggestionEnabled) {
                Button {
                    Haptics.tap()
                    showSuggestionsSheet = true
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "tray.full")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(AnixColors.indicatorLabel)
                        Text("Предложенные записи")
                            .font(.system(size: 14.5, weight: .medium))
                            .foregroundStyle(AnixColors.textPrimary)
                        Spacer()
                        if suggestionCount > 0 {
                            Text("\(suggestionCount)")
                                .font(.system(size: 12, weight: .bold).monospacedDigit())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8)
                                .frame(height: 22)
                                .background(AnixColors.badgeRed, in: Capsule())
                        }
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(AnixColors.textTertiary)
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 46)
                    .background(AnixColors.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(AnixColors.border, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, AnixLayout.horizontalPadding)
        .padding(.top, 8)
        .padding(.bottom, 14)
    }

    private var articlesSection: some View {
        FeedArticlesList(
            paginator: paginator,
            emptyIcon: "newspaper",
            emptyTitle: "Нет записей",
            emptyMessage: channel.canManageChannel
                ? "Нажмите «Написать запись», чтобы опубликовать первый пост."
                : "В этом канале пока нет публикаций.",
            onOpenArticle: onOpenArticle,
            onOpenChannel: { _ in },
            onOpenProfile: onOpenProfile,
            onVote: { article, tapped in
                guard tapped != .none else { return }
                guard appState.isAuthenticated else {
                    appState.showAuthSheet = true
                    return
                }
                let next = CommentVoting.next(current: article.voteType, tapped: tapped)
                paginator.replace(article.applyingVote(next))
                Task {
                    do {
                        try await appState.client.voteArticle(articleId: article.id, vote: tapped)
                    } catch {
                        paginator.replace(article)
                    }
                }
            },
            onToggleSubscribe: { _ in },
            onPinToggle: channel.canManageChannel ? { article in
                Task { await togglePin(article) }
            } : nil,
            onEditArticle: channel.canManageChannel ? { article in
                composerMode = .edit(channel, article)
            } : nil,
            onDeleteArticle: channel.canManageChannel ? { article in
                pendingDeleteArticle = article
            } : nil
        )
    }

    private func loadChannelDetails() async {
        guard let res = try? await appState.client.channel(id: channel.id) else { return }
        if let fresh = res.channel {
            channel = fresh
            onChannelUpdated(fresh)
        }
        suggestionCount = res.suggestionCount
    }

    private func togglePin(_ article: FeedArticle) async {
        let next = !article.isPinned
        paginator.replace(article.updatingPinned(next))
        do {
            try await appState.client.setArticlePinned(articleId: article.id, isPinned: next)
            toast = next ? "Запись закреплена" : "Запись откреплена"
            Haptics.success()
        } catch {
            paginator.replace(article)
            toast = error.localizedDescription
            Haptics.error()
        }
    }

    private func deleteArticle(_ article: FeedArticle) async {
        do {
            try await appState.client.deleteArticle(articleId: article.id)
            paginator.remove(id: article.id)
            toast = "Запись удалена"
            Haptics.success()
            await loadChannelDetails()
        } catch {
            toast = error.localizedDescription
            Haptics.error()
        }
    }
}
