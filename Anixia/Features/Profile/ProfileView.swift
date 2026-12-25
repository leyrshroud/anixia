import SwiftUI
import UIKit
import AnixCore

// MARK: - Showcase tabs

private enum ProfileShowcaseTab: String, CaseIterable, Identifiable, Hashable {
    case statistics
    case votes
    case collections
    case comments
    case videos
    case badges
    case history

    var id: String { rawValue }

    var title: String {
        switch self {
        case .statistics: return "Статистика"
        case .votes: return "Оценки"
        case .collections: return "Коллекции"
        case .comments: return "Комментарии"
        case .videos: return "Видео"
        case .badges: return "Значки"
        case .history: return "История"
        }
    }

    var systemImage: String {
        switch self {
        case .statistics: return "chart.bar.fill"
        case .votes: return "star"
        case .collections: return "list.bullet.rectangle"
        case .comments: return "bubble.left"
        case .videos: return "play.circle"
        case .badges: return "rosette"
        case .history: return "clock"
        }
    }

    var sectionId: Int {
        switch self {
        case .statistics: return 1
        case .votes: return 2
        case .collections: return 3
        case .comments: return 4
        case .videos: return 5
        case .badges: return 6
        case .history: return 7
        }
    }
}

// MARK: - Profile screen

struct ProfileView: View {
    let profileId: Int?

    @EnvironmentObject private var appState: AppState
    @AppStorage(AppPreferenceKeys.economyMode) private var economyMode = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.anixNavigator) private var navigator
    @Environment(\.openURL) private var openURL

    @State private var loadedProfile: Profile?
    @State private var blogChannel: FeedChannel?
    /// The blog request has finished, whatever it returned: the cover comes from it.
    @State private var isBlogSettled = false
    /// "id url" of the own cover, so that the header opens at its final height.
    @AppStorage("profile.ownCover") private var savedOwnCover = ""
    @State private var isLoading = false
    @State private var errorMessage: String?

    @State private var selectedTab: ProfileShowcaseTab = .statistics
    @State private var votes: [Release] = []
    @State private var comments: [ReleaseComment] = []
    @State private var collections: [AnimeCollection] = []
    @State private var videos: [ReleaseVideoItem] = []
    @State private var hasLoadedVideos = false
    @State private var selectedVideoForActions: ReleaseVideoItem?
    @State private var removedVideoIds: Set<Int> = []
    @State private var addedVideoIds: Set<Int> = []
    @State private var updatingVideoIds: Set<Int> = []
    @State private var isLoadingTab = false
    @State private var isUpdatingFriend = false
    @State private var isHidingIncomingRequest = false
    @State private var isUpdatingNotifications = false
    @State private var showRegDate = false
    @State private var showReputationSheet = false

    @State private var showEditSheet = false
    @State private var showShowcaseSettingsSheet = false
    @State private var showContactsSheet = false
    @State private var showMoreSheet = false
    @State private var showLoginHistorySheet = false
    @State private var showBadgesSheet = false
    /// Tile tapped in the «Значки» tab: the badges sheet opens with its card on top.
    @State private var badgesSheetInitialBadge: ProfileBadge?
    @State private var showFriendsSheet = false
    @State private var showProfileSearchSheet = false
    @State private var showSignOutConfirm = false
    @State private var infoAlertTitle = ""
    @State private var infoAlertMessage = ""
    @State private var showInfoAlert = false
    @State private var toast: String?

    private var isOwnProfile: Bool {
        if let profileId {
            return profileId == appState.currentProfile?.id
        }
        return true
    }

    private var displayProfile: Profile? {
        if let loadedProfile { return loadedProfile }
        if isOwnProfile { return appState.currentProfile }
        return nil
    }

    private var targetId: Int? {
        profileId ?? appState.currentProfile?.id
    }

    private func availableTabs(for profile: Profile) -> [ProfileShowcaseTab] {
        var tabs: [ProfileShowcaseTab] = [.statistics, .votes, .collections, .comments, .videos]
        if !profile.badgesPreview.isEmpty || profile.badgeCount > 0 {
            tabs.append(.badges)
        }
        tabs.append(.history)
        return tabs
    }

    var body: some View {
        ZStack(alignment: .top) {
            AnixColors.background.ignoresSafeArea()

            if isOwnProfile && !appState.isAuthenticated {
                VStack(spacing: 0) {
                    Spacer()
                    EmptyStateView.invite(
                        title: "Профиль Anixart",
                        message: "Войдите в аккаунт, чтобы видеть статистику просмотра, оценки, коллекции, комментарии и друзей."
                    ) {
                        appState.showAuthSheet = true
                    }
                    Spacer()
                }
            } else if let profile = displayProfile {
                GeometryReader { proxy in
                    ScrollView {
                        VStack(spacing: 0) {
                            heroHeader(profile, topInset: proxy.safeAreaInsets.top)
                            VStack(spacing: 0) {
                                identityBlock(profile)
                                actionsRow(profile)
                                    .padding(.top, 16)
                                    .padding(.horizontal, AnixLayout.horizontalPadding)
                                noticesSection(profile)
                                showcaseBand(profile)
                                    .padding(.top, 16)
                            }
                            .anixReadableWidth()
                        }
                        .padding(.bottom, 32)
                    }
                    .ignoresSafeArea(edges: .top)
                    .scrollIndicators(.hidden)
                    .refreshable {
                        await loadProfile()
                        await loadActiveTab(profile: displayProfile ?? profile)
                    }
                }
            } else if let errorMessage {
                VStack(spacing: 0) {
                    Color.clear.frame(height: 80)
                    EmptyStateView.error(errorMessage) {
                        Task { await loadProfile() }
                    }
                    Spacer()
                }
            } else {
                VStack {
                    Spacer()
                    ProgressView().tint(AnixColors.indicatorLabel)
                    Spacer()
                }
            }

            floatingTopBar
        }
        .task(id: targetId) {
            await loadProfile()
            if let profile = displayProfile {
                await loadActiveTab(profile: profile)
            }
        }
        .onChange(of: selectedTab) { _ in
            if let profile = displayProfile {
                Task { await loadActiveTab(profile: profile) }
            }
        }
        .fullScreenCover(isPresented: $showEditSheet) {
            if let profile = displayProfile {
                let _ = CrashReporter.breadcrumb("Профиль: строится экран редактирования (id \(profile.id))")
                ProfileEditView(
                    profile: profile,
                    blogChannel: blogChannel,
                    onProfileUpdated: { await loadProfile() },
                    onOpenLoginHistory: {
                        showEditSheet = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                            showLoginHistorySheet = true
                        }
                    },
                    onOpenBadges: {
                        showEditSheet = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                            badgesSheetInitialBadge = nil
                            showBadgesSheet = true
                        }
                    }
                )
                .environmentObject(appState)
            }
        }
        .sheet(isPresented: $showMoreSheet) {
            if let profile = displayProfile {
                ProfileMoreSheet(
                    profileId: profile.id,
                    onLoginHistory: {
                        showMoreSheet = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                            showLoginHistorySheet = true
                        }
                    },
                    onCopied: {
                        showMoreSheet = false
                        toast = "Ссылка на профиль скопирована"
                    }
                )
                .presentationDetents([.height(220)])
                .presentationDragIndicator(.hidden)
            }
        }
        .sheet(isPresented: $showLoginHistorySheet) {
            if let profile = displayProfile {
                ProfileLoginHistorySheet(profileId: profile.id)
                    .environmentObject(appState)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.hidden)
            }
        }
        .sheet(isPresented: $showBadgesSheet) {
            if let profile = displayProfile {
                ProfileBadgesSheet(
                    profile: profile,
                    isOwnProfile: isOwnProfile,
                    initialBadge: badgesSheetInitialBadge,
                    onBadgeChanged: {
                        Task { await loadProfile() }
                    },
                    onBadgeSelected: { badge in
                        applyLocalBadge(badge)
                    },
                    onOpenRelease: { releaseId in
                        showBadgesSheet = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                            navigator.push(.release(releaseId))
                        }
                    }
                )
                .environmentObject(appState)
                .presentationDetents([.large])
                .presentationDragIndicator(.hidden)
            }
        }
        .sheet(isPresented: $showFriendsSheet) {
            if let profile = displayProfile {
                ProfileFriendsSheet(
                    profileId: profile.id,
                    isOwnProfile: isOwnProfile,
                    friendCount: profile.friendCount,
                    onSelectFriend: { friendId in
                        showFriendsSheet = false
                        navigator.push(.profile(friendId))
                    },
                    onFriendsChanged: {
                        Task { await loadProfile() }
                    }
                )
                .environmentObject(appState)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.hidden)
            }
        }
        .sheet(isPresented: $showContactsSheet) {
            if let profile = displayProfile {
                ProfileContactsSheet(
                    profileId: profile.id,
                    login: profile.login,
                    initialSocial: profile.hasSocialContacts ? ProfileSocialResponse(
                        code: 0,
                        vkPage: profile.vkPage,
                        tgPage: profile.tgPage,
                        instPage: profile.instPage,
                        ttPage: profile.ttPage,
                        discordPage: profile.discordPage
                    ) : nil
                )
                .environmentObject(appState)
                .presentationDetents([.medium])
                .presentationDragIndicator(.hidden)
            }
        }
        .sheet(isPresented: $showShowcaseSettingsSheet) {
            ProfileShowcaseSettingsSheet(
                onThemeChanged: { themeId, reply in
                    await applyTheme(id: themeId, reply: reply)
                },
                onOpenFullSettings: {
                    showShowcaseSettingsSheet = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        CrashReporter.breadcrumb("Профиль: «Редактировать профиль» из настроек витрины")
                        showEditSheet = true
                    }
                }
            )
            .environmentObject(appState)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.hidden)
        }
        .sheet(item: $selectedVideoForActions) { video in
            let isSaved = isOwnProfile
                ? !removedVideoIds.contains(video.id)
                : (video.isFavorite || addedVideoIds.contains(video.id))
            VideoActionSheet(
                video: video,
                isSaved: isSaved,
                isUpdatingFavorite: updatingVideoIds.contains(video.id),
                onGoToRelease: video.releaseId > 0 ? { relId in
                    selectedVideoForActions = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        navigator.push(.release(relId))
                    }
                } : nil,
                onToggleFavorite: {
                    toggleProfileVideoFavorite(video, currentlySaved: isSaved)
                },
                onCopyLink: {
                    toast = "Ссылка скопирована"
                }
            )
            .presentationDetents([.height(380), .medium])
            .presentationDragIndicator(.hidden)
        }
        .sheet(isPresented: $showProfileSearchSheet) {
            ProfileSearchSheet { selectedProfileId in
                showProfileSearchSheet = false
                navigator.push(.profile(selectedProfileId))
            }
            .environmentObject(appState)
            .presentationDetents([.large])
            .presentationDragIndicator(.hidden)
        }
        .alert(infoAlertTitle, isPresented: $showInfoAlert) {
            Button("Понятно", role: .cancel) {}
        } message: {
            Text(infoAlertMessage)
        }
        .alert("Выйти из аккаунта?", isPresented: $showSignOutConfirm) {
            Button("Отмена", role: .cancel) {}
            Button("Выйти", role: .destructive) {
                Task {
                    await appState.signOut()
                    loadedProfile = nil
                }
            }
        }
        .anixToast($toast)
    }

    // MARK: - Top floating controls

    private var floatingTopBar: some View {
        HStack {
            Button {
                Haptics.tap()
                dismiss()
            } label: {
                FloatingSquircleIcon(systemName: "arrow.left")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Назад")

            Spacer()

            Button {
                Haptics.tap()
                showProfileSearchSheet = true
            } label: {
                FloatingSquircleIcon(systemName: "magnifyingglass")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Поиск пользователей")
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
    }

    // MARK: - Cover, curved sheet and animated avatar

    private func resolvedCoverURL(for profile: Profile) -> String {
        let blogCover = blogChannel?.cover.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if blogCover.isEmpty, !isBlogSettled, savedOwnCover.hasPrefix("\(profile.id) ") {
            return String(savedOwnCover.dropFirst("\(profile.id) ".count))
        }
        let cover = blogCover.isEmpty ? profile.resolvedCoverURL : blogCover
        // The server's grey stub for blogs without a cover.
        return cover.hasSuffix("/no_cover.jpg") ? "" : cover
    }

    private func resolvedCoverAnimationURL(for profile: Profile) -> String {
        let blogAnim = blogChannel?.coverAnimation.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return blogAnim.isEmpty ? profile.resolvedCoverAnimationURL : blogAnim
    }

    private func resolvedAvatarAnimationURL(for profile: Profile) -> String {
        let profileAnim = profile.resolvedAvatarAnimationURL
        if !profileAnim.isEmpty { return profileAnim }
        return blogChannel?.avatarAnimation.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    /// Without a cover the header shrinks to the avatar on a soft glow of its own colours,
    /// so no empty band is left above it.
    private func heroHeader(_ profile: Profile, topInset: CGFloat) -> some View {
        let showsCover = hasCover(profile)
        let height = showsCover ? 186 : 84 + topInset

        return ZStack(alignment: .bottom) {
            if showsCover {
                coverView(profile)
                    .frame(height: height)
                    .frame(maxWidth: .infinity)
                    .clipped()

                CornerRadiiRectangle(topLeading: 28, topTrailing: 28, bottomLeading: 0, bottomTrailing: 0)
                    .fill(AnixColors.background)
                    .frame(height: 28)
                    .frame(maxWidth: .infinity)
            } else {
                Color.clear
                    .frame(height: height)
                    .frame(maxWidth: .infinity)
                    .background(alignment: .top) {
                        avatarGlow(profile)
                            .frame(height: 200 + topInset)
                    }
            }

            ZStack(alignment: .bottomTrailing) {
                ZStack {
                    if showsCover {
                        Circle()
                            .fill(AnixColors.background)
                            .frame(width: 108, height: 108)
                    }
                    AvatarView(
                        urlString: profile.avatar,
                        size: 96,
                        animationURL: resolvedAvatarAnimationURL(for: profile)
                    )
                }
                .frame(width: 108, height: 108)

                if profile.isOnline {
                    Circle()
                        .fill(AnixColors.votePositive)
                        .frame(width: 15, height: 15)
                        .overlay(
                            Circle()
                                .strokeBorder(AnixColors.background, lineWidth: 3)
                        )
                        .offset(x: -10, y: -10)
                }
            }
            .offset(y: 44)
        }
        // The avatar is taller than the compact header and must not push its glow down.
        .frame(height: height, alignment: .bottom)
        .padding(.bottom, 50)
        .animation(.easeInOut(duration: 0.25), value: showsCover)
    }

    private func hasCover(_ profile: Profile) -> Bool {
        if !resolvedCoverURL(for: profile).isEmpty { return true }
        return !economyMode && !resolvedCoverAnimationURL(for: profile).isEmpty
    }

    @ViewBuilder
    private func avatarGlow(_ profile: Profile) -> some View {
        if !profile.avatar.isEmpty {
            AsyncPosterImage(urlString: profile.avatar, showsPlaceholderIcon: false, showsBackground: false)
                .blur(radius: 40)
                .scaleEffect(1.5)
                .saturation(1.3)
                .opacity(0.45)
                .clipped()
                .mask(
                    LinearGradient(
                        colors: [.black, .black.opacity(0.55), .clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private func coverView(_ profile: Profile) -> some View {
        ZStack {
            let coverURL = resolvedCoverURL(for: profile)
            if !coverURL.isEmpty {
                AsyncPosterImage(urlString: coverURL, showsPlaceholderIcon: false)
                    .overlay(Color.black.opacity(0.16))
            }

            let coverAnim = economyMode ? "" : resolvedCoverAnimationURL(for: profile)
            if !coverAnim.isEmpty {
                if AnixMediaURL.isVideo(coverAnim) {
                    LoopVideoView(urlString: coverAnim)
                } else {
                    AsyncPosterImage(urlString: coverAnim, showsPlaceholderIcon: false, showsBackground: false)
                }
            }
        }
    }

    // MARK: - Identity block

    private func identityBlock(_ profile: Profile) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Text(profile.login.isEmpty ? "Пользователь" : profile.login)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(AnixColors.textPrimary)
                    .lineLimit(1)
                if profile.isVerified {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(AnixColors.verifiedBlue)
                }
                if let badge = profile.badge,
                   !badge.imageUrl.isEmpty || !(badge.lottieUrl ?? "").isEmpty {
                    // Static, animated or Lottie: the same artwork as in the badge list.
                    BadgeArtwork(badge: badge, iconSize: 14)
                        .frame(width: 24, height: 24)
                        .id(badge.id)
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
            }
            .padding(.horizontal, 16)

            profileMetaLine(profile)

            if showRegDate && !isOwnProfile && profile.registerDate > 0 && (profile.isOnline || profile.lastActivityTime > 0) {
                Text("на проекте с \(ProfileFormatters.registerDate(profile.registerDate))")
                    .font(.system(size: 13))
                    .foregroundStyle(AnixColors.textSecondary)
                    .padding(.horizontal, 16)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            let trimmedStatus = profile.status.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedStatus.isEmpty {
                Text(trimmedStatus)
                    .font(.system(size: 15))
                    .foregroundStyle(AnixColors.textPrimary)
                    .multilineTextAlignment(.center)
                    .lineLimit(4)
                    .padding(.horizontal, 20)
                    .padding(.top, 4)
            }

            if !profile.roles.isEmpty {
                // Centred while the roles fit, scrollable when they do not.
                ViewThatFits(in: .horizontal) {
                    rolesRow(profile.roles)
                    ScrollView(.horizontal, showsIndicators: false) {
                        rolesRow(profile.roles)
                    }
                }
                .padding(.top, 6)
            }

            if isOwnProfile || profile.friendCount > 0 || !profile.friendsPreview.isEmpty {
                Button {
                    Haptics.tap()
                    showFriendsSheet = true
                } label: {
                    HStack(spacing: 8) {
                        if !profile.friendsPreview.isEmpty {
                            HStack(spacing: -8) {
                                ForEach(Array(profile.friendsPreview.prefix(3))) { friend in
                                    AvatarView(urlString: friend.avatar, size: 24)
                                        .padding(2)
                                        .background(AnixColors.background, in: Circle())
                                }
                            }
                        }
                        if profile.friendCount > 0 {
                            HStack(spacing: 4) {
                                Text("\(profile.friendCount)")
                                    .font(.system(size: 14, weight: .bold).monospacedDigit())
                                    .foregroundStyle(AnixColors.textPrimary)
                                Text(AnixFormat.plural(profile.friendCount, "друг", "друга", "друзей"))
                                    .font(.system(size: 14))
                                    .foregroundStyle(AnixColors.textSecondary)
                            }
                        } else {
                            HStack(spacing: 5) {
                                Image(systemName: "person.2")
                                    .font(.system(size: 13, weight: .medium))
                                Text("Друзья")
                                    .font(.system(size: 14, weight: .medium))
                            }
                            .foregroundStyle(AnixColors.textSecondary)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .padding(.top, 6)
            }
        }
    }

    private func rolesRow(_ roles: [ProfileRole]) -> some View {
        HStack(spacing: 8) {
            ForEach(roles) { role in
                HStack(spacing: 6) {
                    Circle()
                        .fill(role.color.isEmpty ? AnixColors.textSecondary : Color(hex: role.color))
                        .frame(width: 8, height: 8)
                    Text(role.name)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(AnixColors.textPrimary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 11)
                .frame(height: 28)
                .background(AnixColors.surface, in: Capsule())
            }
        }
        .padding(.horizontal, 16)
    }

    @ViewBuilder
    private func profileMetaLine(_ profile: Profile) -> some View {
        let hasActivityStatus = !isOwnProfile && (profile.isOnline || profile.lastActivityTime > 0)
        let canExpandRegDate = hasActivityStatus && profile.registerDate > 0

        let activity = HStack(spacing: 6) {
            if hasActivityStatus {
                Text("·")
                    .font(.system(size: 14))
                    .foregroundStyle(AnixColors.textTertiary)
                if profile.isOnline {
                    Text("в сети")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(AnixColors.votePositive)
                        .lineLimit(1)
                } else {
                    Text("был(а) в сети \(AnixFormat.relativeDate(profile.lastActivityTime))")
                        .font(.system(size: 14))
                        .foregroundStyle(AnixColors.textSecondary)
                        .lineLimit(1)
                }
                if canExpandRegDate {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(AnixColors.textSecondary)
                        .rotationEffect(.degrees(showRegDate ? 90 : 0))
                }
            } else if profile.registerDate > 0 {
                Text("· на проекте с \(ProfileFormatters.registerDate(profile.registerDate))")
                    .font(.system(size: 14))
                    .foregroundStyle(AnixColors.textSecondary)
                    .lineLimit(1)
            }
        }

        HStack(spacing: 6) {
            reputationButton(profile.ratingScore)

            if canExpandRegDate {
                Button {
                    Haptics.selection()
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showRegDate.toggle()
                    }
                } label: {
                    activity.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                activity
            }
        }
        .padding(.horizontal, 16)
    }

    private func reputationButton(_ level: Int) -> some View {
        Button {
            Haptics.tap()
            showReputationSheet = true
        } label: {
            ReputationBadge(level: level)
                .padding(8)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(-8)
        .sheet(isPresented: $showReputationSheet) {
            ReputationSheet(level: level)
        }
    }

    // MARK: - Actions row

    private func actionsRow(_ profile: Profile) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                if isOwnProfile {
                    Button {
                        Haptics.tap()
                        CrashReporter.breadcrumb("Профиль: нажата «Редактировать профиль»")
                        showEditSheet = true
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "pencil")
                                .font(.system(size: 15, weight: .semibold))
                            Text("Редактировать профиль")
                                .font(.system(size: 14.5, weight: .medium))
                                .lineLimit(1)
                        }
                        .foregroundStyle(AnixColors.textPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(AnixColors.surface, in: Capsule())
                    }
                    .buttonStyle(.plain)
                } else {
                    let status = profile.friendStatus
                    let isDisallowed = status == nil && profile.isFriendRequestsDisallowed
                    let title: String = {
                        switch status {
                        case 0: return "Отменить заявку"
                        case 1: return "Принять заявку"
                        case 2: return "Удалить из друзей"
                        default: return "Добавить в друзья"
                        }
                    }()
                    let isPrimary = (status == nil && !isDisallowed) || status == 1
                    Button {
                        guard appState.isAuthenticated else {
                            appState.showAuthSheet = true
                            return
                        }
                        if isDisallowed {
                            toast = "Пользователь ограничил входящие заявки."
                            Haptics.error()
                            return
                        }
                        Task { await toggleFriend(profile) }
                    } label: {
                        HStack(spacing: 8) {
                            if isUpdatingFriend {
                                ProgressView().tint(isPrimary ? AnixColors.watchButtonFg : AnixColors.textPrimary)
                            } else {
                                Text(title)
                                    .font(.system(size: 14.5, weight: .semibold))
                                    .lineLimit(1)
                            }
                        }
                        .foregroundStyle(
                            isDisallowed ? AnixColors.textTertiary : (isPrimary ? AnixColors.watchButtonFg : AnixColors.textPrimary)
                        )
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(
                            isDisallowed ? AnixColors.surface.opacity(0.6) : (isPrimary ? AnixColors.watchButtonBg : AnixColors.surface),
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(isUpdatingFriend)

                    if let channel = blogChannel {
                        Button {
                            guard appState.isAuthenticated else {
                                appState.showAuthSheet = true
                                return
                            }
                            Task { await toggleChannelNotifications(channel) }
                        } label: {
                            Group {
                                if isUpdatingNotifications {
                                    ProgressView()
                                        .tint(AnixColors.textPrimary)
                                        .scaleEffect(0.8)
                                } else {
                                    Image(systemName: channel.isNotificationsEnabled ? "bell.and.waves.left.and.right.fill" : "bell")
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(channel.isNotificationsEnabled ? AnixColors.indicatorLabel : AnixColors.textPrimary)
                                }
                            }
                            .frame(width: 48, height: 48)
                            .background(AnixColors.surface, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .disabled(isUpdatingNotifications)
                        .accessibilityLabel(channel.isNotificationsEnabled ? "Отключить уведомления о записях" : "Уведомлять о новых записях")
                    }

                    if !profile.isSocialHidden && profile.hasSocialContacts {
                        Button {
                            Haptics.tap()
                            showContactsSheet = true
                        } label: {
                            Image(systemName: "bubble.left")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(AnixColors.textPrimary)
                                .frame(width: 48, height: 48)
                                .background(AnixColors.surface, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Контакты пользователя")
                    }
                }

                Button {
                    Haptics.tap()
                    showMoreSheet = true
                } label: {
                    Image(systemName: "ellipsis")
                        .rotationEffect(.degrees(90))
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(AnixColors.textPrimary)
                        .frame(width: 48, height: 48)
                        .background(AnixColors.surface, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Ещё")
            }

            if !isOwnProfile && profile.friendStatus == 1 {
                HStack(spacing: 10) {
                    Text("Отправил(а) Вам заявку в друзья")
                        .font(.system(size: 13))
                        .foregroundStyle(AnixColors.textSecondary)
                    Button {
                        guard !isHidingIncomingRequest else { return }
                        Task { await hideIncomingFriendRequest(profile) }
                    } label: {
                        Text(isHidingIncomingRequest ? "Скрытие..." : "Скрыть")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(AnixColors.textPrimary)
                            .padding(.horizontal, 12)
                            .frame(height: 26)
                            .background(AnixColors.surface, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(isHidingIncomingRequest)
                }
            }
        }
    }

    // MARK: - Ban, privacy and incognito notices

    @ViewBuilder
    private func noticesSection(_ profile: Profile) -> some View {
        let showPrivacyNotice = !isOwnProfile && (profile.isPrivate || profile.isStatsHidden || profile.isCountsHidden || profile.isSocialHidden)
        let showBlockedNotice = !isOwnProfile && profile.isMeBlocked
        let showIncognitoNotice = isOwnProfile && profile.isIncognito
        let hasAnyNotice = profile.isBanned || showPrivacyNotice || showBlockedNotice || showIncognitoNotice

        VStack(spacing: 8) {
            if profile.isBanned {
                HStack(spacing: 12) {
                    Image(systemName: "exclamationmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .background(AnixColors.voteNegative, in: Circle())
                    Text(profile.banReason?.isEmpty == false ? "Профиль заблокирован: \(profile.banReason!)" : "Профиль заблокирован")
                        .font(.system(size: 13.5))
                        .foregroundStyle(Color(hex: "#F2A7A5"))
                    Spacer()
                }
                .padding(14)
                .background(AnixColors.voteNegative.opacity(0.16), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }

            if showBlockedNotice {
                HStack(spacing: 12) {
                    Image(systemName: "nosign")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(AnixColors.textSecondary)
                    Text("Пользователь внес Вас в свой блоклист. Вы не можете просматривать информацию этого профиля.")
                        .font(.system(size: 13.5))
                        .foregroundStyle(AnixColors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(16)
                .background(AnixColors.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }

            if showPrivacyNotice {
                Text("У пользователя установлены настройки приватности. Некоторая информация для Вас может быть недоступна.")
                    .font(.system(size: 13.5))
                    .foregroundStyle(AnixColors.textSecondary)
                    .lineSpacing(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(AnixColors.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }

            if showIncognitoNotice {
                Text("У вас включен режим инкогнито. Ваш онлайн-статус и время последнего визита скрыты от других пользователей.")
                    .font(.system(size: 13.5))
                    .foregroundStyle(AnixColors.textSecondary)
                    .lineSpacing(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(AnixColors.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
        .padding(.horizontal, AnixLayout.horizontalPadding)
        .padding(.top, hasAnyNotice ? 12 : 0)
    }

    // MARK: - Showcase band

    private func showcaseBand(_ profile: Profile) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(availableTabs(for: profile)) { tab in
                            showcaseChip(tab, isPinned: tab.sectionId == profile.pinnedSectionId || (profile.pinnedSectionId == 0 && tab == .statistics))
                        }
                    }
                    .padding(.leading, AnixLayout.horizontalPadding)
                    .padding(.trailing, 4)
                }

                if isOwnProfile {
                    Button {
                        Haptics.tap()
                        showShowcaseSettingsSheet = true
                    } label: {
                        Image(systemName: "pencil")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(AnixColors.textBody)
                            .frame(width: 36, height: 36)
                            .background(Color.white.opacity(0.08), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .padding(.trailing, AnixLayout.horizontalPadding)
                } else {
                    Color.clear.frame(width: 8)
                }
            }
            .padding(.top, 14)

            Group {
                switch selectedTab {
                case .statistics:
                    statisticsTab(profile)
                case .votes:
                    votesTab(profile)
                case .collections:
                    collectionsTab(profile)
                case .comments:
                    commentsTab(profile)
                case .videos:
                    videosTab(profile)
                case .badges:
                    badgesTab(profile)
                case .history:
                    historyTab(profile)
                }
            }
            .padding(.horizontal, AnixLayout.horizontalPadding)
            .padding(.bottom, 16)
        }
        .background(
            ProfileThemeBackground(profile: profile)
                .id(profile.theme)
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        )
    }

    private func showcaseChip(_ tab: ProfileShowcaseTab, isPinned: Bool) -> some View {
        let isSelected = tab == selectedTab
        return Button {
            Haptics.selection()
            withAnimation(.easeInOut(duration: 0.18)) {
                selectedTab = tab
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: tab.systemImage)
                    .font(.system(size: 13, weight: .medium))
                Text(tab.title)
                    .font(.system(size: 13.5, weight: .medium))
                    .lineLimit(1)
                if isPinned {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 10))
                }
            }
            .foregroundStyle(isSelected ? AnixColors.textPrimary : AnixColors.textSecondaryLight)
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background(
                isSelected ? AnixColors.background : Color.white.opacity(0.06),
                in: Capsule()
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Статистика tab

    private func statisticsTab(_ profile: Profile) -> some View {
        let hasPreferences = !profile.preferredGenres.isEmpty || !profile.preferredAudiences.isEmpty || !profile.preferredThemes.isEmpty
        let cardBg = profile.hasVisualShowcaseTheme ? AnixColors.background.opacity(0.76) : AnixColors.background

        return VStack(spacing: 2) {
            VStack(spacing: 0) {
                HStack {
                    Text("В списках")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(AnixColors.textPrimary)
                    Spacer()
                    Button {
                        infoAlertTitle = "В списках"
                        infoAlertMessage = "Общее количество релизов, распределённых по вашим спискам закладок."
                        showInfoAlert = true
                    } label: {
                        Image(systemName: "info.circle")
                            .font(.system(size: 17))
                            .foregroundStyle(AnixColors.textSecondary)
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(.plain)
                }

                ZStack(alignment: .bottom) {
                    ProfileListsArcGauge(
                        watching: profile.watchingCount,
                        inPlans: profile.planCount,
                        completed: profile.completedCount,
                        holdOn: profile.holdOnCount,
                        dropped: profile.droppedCount
                    )
                    .frame(height: 146)
                    .padding(.horizontal, 16)

                    VStack(spacing: 0) {
                        Text(ProfileFormatters.spacedInt(profile.totalListCount))
                            .font(.system(size: 28, weight: .bold).monospacedDigit())
                            .foregroundStyle(AnixColors.textPrimary)
                        Text(AnixFormat.plural(profile.totalListCount, "релиз", "релиза", "релизов"))
                            .font(.system(size: 14))
                            .foregroundStyle(AnixColors.textSecondary)
                    }
                    .padding(.bottom, 18)
                }
                .padding(.top, 6)

                legendGrid(profile)
                    .padding(.top, 8)
            }
            .padding(16)
            .background(
                cardBg,
                in: CornerRadiiRectangle(topLeading: 16, topTrailing: 16, bottomLeading: 4, bottomTrailing: 4)
            )

            HStack(spacing: 2) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(ProfileFormatters.spacedInt(profile.watchedEpisodeCount))
                        .font(.system(size: 22, weight: .bold).monospacedDigit())
                        .foregroundStyle(AnixColors.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text("серий просмотрено")
                        .font(.system(size: 13.5))
                        .foregroundStyle(AnixColors.textSecondary)
                }
                .padding(16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(cardBg, in: RoundedRectangle(cornerRadius: 4, style: .continuous))

                VStack(alignment: .leading, spacing: 4) {
                    Text(ProfileFormatters.watchTimeMultiline(
                        minutes: profile.watchedTime,
                        format: appState.settings.appearance.watchTimeFormat
                    ))
                        .font(.system(size: 22, weight: .bold).monospacedDigit())
                        .foregroundStyle(AnixColors.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("время просмотра")
                        .font(.system(size: 13.5))
                        .foregroundStyle(AnixColors.textSecondary)
                }
                .padding(16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(cardBg, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            }

            if hasPreferences {
                VStack(alignment: .leading, spacing: 12) {
                    if !profile.preferredGenres.isEmpty {
                        preferenceBlock("Жанры", items: profile.preferredGenres)
                    }
                    if !profile.preferredAudiences.isEmpty {
                        preferenceBlock("Аудитория", items: profile.preferredAudiences)
                    }
                    if !profile.preferredThemes.isEmpty {
                        preferenceBlock("Тематика", items: profile.preferredThemes)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(cardBg, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            }

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Динамика просмотра")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(AnixColors.textPrimary)
                    Spacer()
                    Button {
                        infoAlertTitle = "Динамика просмотра"
                        infoAlertMessage = "Количество серий, отмеченных как просмотренные за последние 10 дней."
                        showInfoAlert = true
                    } label: {
                        Image(systemName: "info.circle")
                            .font(.system(size: 17))
                            .foregroundStyle(AnixColors.textSecondary)
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(.plain)
                }

                watchDynamicsChart(profile.watchDynamics)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                cardBg,
                in: CornerRadiiRectangle(
                    topLeading: 4,
                    topTrailing: 4,
                    bottomLeading: profile.history.isEmpty ? 16 : 4,
                    bottomTrailing: profile.history.isEmpty ? 16 : 4
                )
            )

            if !profile.history.isEmpty {
                let canOpenLists = isOwnProfile || !profile.isStatsHidden
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("История просмотра")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(AnixColors.textPrimary)
                        Spacer(minLength: 8)
                        // «Все списки» — hidden when the owner's privacy hides statistics.
                        if canOpenLists {
                            Button {
                                openAllLists(profile)
                            } label: {
                                HStack(spacing: 3) {
                                    Text("Все")
                                        .font(.system(size: 15, weight: .medium))
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 12, weight: .semibold))
                                }
                                .foregroundStyle(AnixColors.indicatorLabel)
                                .padding(.vertical, 4)
                                .padding(.leading, 12)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Все списки")
                        }
                    }
                    .padding(.horizontal, 16)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 10) {
                            ForEach(Array(profile.history.prefix(5))) { release in
                                Button {
                                    Haptics.tap()
                                    navigator.push(.release(release.id))
                                } label: {
                                    recentHistoryCard(release)
                                }
                                .buttonStyle(.plain)
                            }

                            // Revealed at the end of the rail: a light round «more» button, no tile.
                            if canOpenLists {
                                Button {
                                    openAllLists(profile)
                                } label: {
                                    allListsButton
                                }
                                .buttonStyle(AllListsButtonStyle())
                                .accessibilityLabel("Все списки")
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    cardBg,
                    in: CornerRadiiRectangle(topLeading: 4, topTrailing: 4, bottomLeading: 16, bottomTrailing: 16)
                )
            }
        }
    }

    private func legendGrid(_ profile: Profile) -> some View {
        HStack(alignment: .top, spacing: 28) {
            VStack(alignment: .leading, spacing: 7) {
                legendItem(.watching, count: profile.watchingCount)
                legendItem(.completed, count: profile.completedCount)
                legendItem(.dropped, count: profile.droppedCount)
            }
            VStack(alignment: .leading, spacing: 7) {
                legendItem(.inPlans, count: profile.planCount)
                legendItem(.holdOn, count: profile.holdOnCount)
            }
        }
    }

    private func legendItem(_ type: BookmarkType, count: Int) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(type.chartColor)
                .frame(width: 8, height: 8)
            Text(type.title)
                .font(.system(size: 14))
                .foregroundStyle(AnixColors.textSecondary)
            Text(ProfileFormatters.spacedInt(count))
                .font(.system(size: 14, weight: .bold).monospacedDigit())
                .foregroundStyle(AnixColors.textPrimary)
        }
    }

    private func preferenceBlock(_ title: String, items: [ProfilePreferredType]) -> some View {
        let joined = items.map { "\($0.name.lowercased()) \($0.percentage)%" }.joined(separator: ", ")
        return VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 13))
                .foregroundStyle(AnixColors.textSecondary)
            Text(joined)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(AnixColors.textPrimary)
        }
    }

    private func watchDynamicsChart(_ raw: [ProfileWatchDynamics]) -> some View {
        let items: [(label: String, count: Int)] = {
            if !raw.isEmpty {
                return raw.suffix(10).map { entry in
                    (ProfileFormatters.shortDayMonth(timestamp: entry.timestamp, fallbackDay: entry.day), entry.count)
                }
            }
            let cal = Calendar.current
            return (0..<10).reversed().map { offset in
                let date = cal.date(byAdding: .day, value: -offset, to: Date()) ?? Date()
                return (ProfileFormatters.shortDayMonth(date: date), 0)
            }
        }()

        let maxCount = max(items.map(\.count).max() ?? 0, 1)

        return HStack(alignment: .bottom, spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, day in
                let barHeight: CGFloat = day.count == 0
                    ? 10
                    : max(14, CGFloat(day.count) / CGFloat(maxCount) * 64)
                VStack(spacing: 5) {
                    Text("\(day.count)")
                        .font(.system(size: 13, weight: .medium).monospacedDigit())
                        .foregroundStyle(day.count > 0 ? AnixColors.textPrimary : AnixColors.textSecondary)
                        .lineLimit(1)

                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(day.count > 0 ? AnixColors.textBody : AnixColors.textBody.opacity(0.65))
                        .frame(width: 20, height: barHeight)

                    Text(day.label)
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(AnixColors.textSecondary)
                        .lineLimit(1)
                        .fixedSize()
                        .rotationEffect(.degrees(-42))
                        .frame(height: 28)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.top, 4)
    }

    private func openAllLists(_ profile: Profile) {
        Haptics.tap()
        navigator.push(.profileLists(ProfileListsRoute(profile: profile, isOwnProfile: isOwnProfile)))
    }

    /// End of the history rail: a round arrow centred on the poster row, caption underneath.
    private var allListsButton: some View {
        VStack(spacing: 6) {
            Image(systemName: "arrow.right")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(AnixColors.indicatorLabel)
                .frame(width: 52, height: 52)
                .background(AnixColors.indicator, in: Circle())
                .frame(height: 108)
            Text("Все списки")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(AnixColors.textSecondary)
                .lineLimit(1)
                .fixedSize()
        }
        .frame(width: 80)
        .padding(.leading, 6)
        .contentShape(Rectangle())
    }

    private func recentHistoryCard(_ release: Release) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
            Color.clear
                .frame(width: 72, height: 108)
                .overlay(AsyncPosterImage(urlString: release.image))
                .clipShape(shape)
                .overlay(shape.strokeBorder(AnixColors.border, lineWidth: 1))

            Text(release.displayTitle)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(AnixColors.textPrimary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)

            if let lastEp = release.lastViewEpisode {
                Text("\(lastEp.position) сер.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(AnixColors.textSecondary)
                    .lineLimit(1)
            }
        }
        .frame(width: 72)
    }

    // MARK: - Оценки tab

    private func votesTab(_ profile: Profile) -> some View {
        let list = votes.isEmpty ? profile.votes : votes
        return Group {
            if isLoadingTab && list.isEmpty {
                ProgressView().tint(AnixColors.indicatorLabel).frame(maxWidth: .infinity).padding(.vertical, 32)
            } else if list.isEmpty {
                EmptyStateView(systemImage: "star", title: "Нет оценок")
            } else {
                LazyVGrid(columns: AnixLayout.posterColumns, spacing: AnixLayout.gridVerticalSpacing) {
                    ForEach(list) { release in
                        NavigationLink(value: AppRoute.release(release.id)) {
                            voteCard(release)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(14)
                .background(AnixColors.background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
    }

    private func voteCard(_ release: Release) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
            Color.clear
                .aspectRatio(AnixLayout.posterAspectRatio, contentMode: .fit)
                .overlay(AsyncPosterImage(urlString: release.image))
                .clipShape(shape)
                .overlay(shape.strokeBorder(AnixColors.border, lineWidth: 1))
                .overlay(alignment: .bottomLeading) {
                    if release.effectiveVote > 0 {
                        HStack(spacing: 3) {
                            Image(systemName: "star.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(AnixColors.favoriteGold)
                            Text("\(release.effectiveVote)")
                                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 8)
                        .frame(height: 24)
                        .background(Color.black.opacity(0.68), in: Capsule())
                        .padding(8)
                    }
                }
            Text(release.displayTitle)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(AnixColors.textPrimary)
                .lineLimit(2, reservesSpace: true)
        }
    }

    // MARK: - Коллекции tab

    private func collectionsTab(_ profile: Profile) -> some View {
        let list = collections.isEmpty ? profile.collectionsPreview : collections
        let cols = AnixLayout.collectionColumns
        return Group {
            if isLoadingTab && list.isEmpty {
                ProgressView().tint(AnixColors.indicatorLabel).frame(maxWidth: .infinity).padding(.vertical, 32)
            } else if list.isEmpty {
                EmptyStateView(systemImage: "rectangle.stack", title: "Коллекций нет")
            } else {
                LazyVGrid(columns: cols, spacing: 16) {
                    ForEach(list) { col in
                        NavigationLink(value: AppRoute.collection(col.id)) {
                            CollectionCardView(collection: col)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(14)
                .background(AnixColors.background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
    }

    // MARK: - Комментарии tab

    private func commentsTab(_ profile: Profile) -> some View {
        let list = comments.isEmpty ? profile.commentsPreview : comments
        return Group {
            if isLoadingTab && list.isEmpty {
                VStack(spacing: 0) {
                    ForEach(0..<3, id: \.self) { _ in SkeletonCommentRow() }
                }
                .background(AnixColors.background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            } else if list.isEmpty {
                EmptyStateView(systemImage: "bubble.left", title: "Комментариев нет")
            } else {
                VStack(spacing: 8) {
                    ForEach(list) { comment in
                        VStack(alignment: .leading, spacing: 0) {
                            if let release = comment.release {
                                Button {
                                    navigator.push(.release(release.id))
                                } label: {
                                    HStack(spacing: 6) {
                                        Text(release.displayTitle)
                                            .font(.system(size: 12.5, weight: .semibold))
                                            .foregroundStyle(AnixColors.indicatorLabel)
                                            .lineLimit(1)
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundStyle(AnixColors.indicatorLabel)
                                    }
                                    .padding(.horizontal, AnixLayout.horizontalPadding)
                                    .padding(.top, 10)
                                }
                                .buttonStyle(.plain)
                            }
                            CommentRowView(comment: comment, showsRepliesLink: false)
                        }
                        .background(AnixColors.background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }
            }
        }
    }

    // MARK: - Видео tab

    private func videosTab(_ profile: Profile) -> some View {
        let baseList = hasLoadedVideos ? videos : (videos.isEmpty ? profile.releaseVideosPreview : videos)
        let list = baseList.filter { !removedVideoIds.contains($0.id) }
        let cols = [
            GridItem(.flexible(), spacing: 10, alignment: .top),
            GridItem(.flexible(), spacing: 10, alignment: .top),
        ]
        return Group {
            if isLoadingTab && list.isEmpty {
                ProgressView().tint(AnixColors.indicatorLabel).frame(maxWidth: .infinity).padding(.vertical, 32)
            } else if list.isEmpty {
                EmptyStateView(systemImage: "play.rectangle", title: "Видео пока нет")
            } else {
                LazyVGrid(columns: cols, spacing: 14) {
                    ForEach(list) { video in
                        let subtitle: String = {
                            if !video.categoryName.isEmpty && !video.releaseTitle.isEmpty {
                                return "\(video.categoryName) · \(video.releaseTitle)"
                            }
                            if !video.categoryName.isEmpty { return video.categoryName }
                            if !video.releaseTitle.isEmpty { return video.releaseTitle }
                            return video.hostingName
                        }()

                        VStack(alignment: .leading, spacing: 6) {
                            ZStack(alignment: .topTrailing) {
                                Button {
                                    if let url = URL(string: video.url), url.scheme?.hasPrefix("http") == true {
                                        openURL(url)
                                    }
                                } label: {
                                    ZStack(alignment: .center) {
                                        Color.clear
                                            .aspectRatio(16.0 / 9.0, contentMode: .fit)
                                            .overlay(AsyncPosterImage(urlString: video.image))
                                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                        Image(systemName: "play.fill")
                                            .font(.system(size: 16, weight: .bold))
                                            .foregroundStyle(.white)
                                            .frame(width: 34, height: 34)
                                            .background(Color.black.opacity(0.55), in: Circle())
                                    }
                                }
                                .buttonStyle(.plain)

                                Button {
                                    Haptics.tap()
                                    selectedVideoForActions = video
                                } label: {
                                    Image(systemName: "ellipsis")
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundStyle(.white)
                                        .rotationEffect(.degrees(90))
                                        .frame(width: 28, height: 28)
                                        .background(Color.black.opacity(0.6), in: Circle())
                                }
                                .buttonStyle(.plain)
                                .padding(6)
                                .accessibilityLabel("Действия с видео")
                            }

                            Text(video.title)
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(AnixColors.textPrimary)
                                .lineLimit(2)

                            if !subtitle.isEmpty {
                                Text(subtitle)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(AnixColors.textSecondary)
                                    .lineLimit(1)
                            }
                        }
                        .contextMenu {
                            Button {
                                selectedVideoForActions = video
                            } label: {
                                Label("Действия", systemImage: "ellipsis.circle")
                            }
                            if isOwnProfile {
                                Button(role: .destructive) {
                                    toggleProfileVideoFavorite(video, currentlySaved: true)
                                } label: {
                                    Label("Удалить из своих видео", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
                .padding(14)
                .background(AnixColors.background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
    }

    private func toggleProfileVideoFavorite(_ video: ReleaseVideoItem, currentlySaved: Bool) {
        guard appState.isAuthenticated else {
            appState.showAuthSheet = true
            return
        }
        guard !updatingVideoIds.contains(video.id) else { return }
        updatingVideoIds.insert(video.id)

        Task {
            defer { updatingVideoIds.remove(video.id) }
            do {
                if currentlySaved {
                    try await appState.client.removeFavoriteReleaseVideo(videoId: video.id)
                    removedVideoIds.insert(video.id)
                    addedVideoIds.remove(video.id)
                    videos.removeAll { $0.id == video.id }
                    toast = "Видео удалено из профиля"
                } else {
                    try await appState.client.addFavoriteReleaseVideo(videoId: video.id)
                    addedVideoIds.insert(video.id)
                    removedVideoIds.remove(video.id)
                    toast = "Видео добавлено в профиль"
                }
                Haptics.success()
            } catch {
                toast = error.localizedDescription
                Haptics.error()
            }
        }
    }

    // MARK: - Значки tab

    private func badgesTab(_ profile: Profile) -> some View {
        let preview = Array(profile.badgesPreview.prefix(8))
        let total = max(profile.badgeCount, profile.badgesPreview.count)
        let cols = Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: 4)

        return VStack(spacing: 14) {
            if preview.isEmpty {
                EmptyStateView(systemImage: "rosette", title: "Значков пока нет")
            } else {
                LazyVGrid(columns: cols, spacing: 12) {
                    ForEach(preview) { badge in
                        Button {
                            Haptics.tap()
                            badgesSheetInitialBadge = badge
                            showBadgesSheet = true
                        } label: {
                            BadgeTile(
                                badge: badge,
                                isSelected: badge.id == profile.badge?.id,
                                isPinned: badge.isShowcased
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Button {
                Haptics.tap()
                badgesSheetInitialBadge = nil
                showBadgesSheet = true
            } label: {
                Text("Все значки · \(total)")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(AnixColors.textPrimary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(Color(hex: "#18181A"), in: Capsule())
                    .overlay(Capsule().strokeBorder(AnixColors.border, lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .background(AnixColors.background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - История tab

    private func historyTab(_ profile: Profile) -> some View {
        Group {
            if profile.history.isEmpty {
                EmptyStateView(systemImage: "clock", title: "История пуста")
            } else {
                LazyVGrid(columns: AnixLayout.posterColumns, spacing: AnixLayout.gridVerticalSpacing) {
                    ForEach(profile.history) { release in
                        ReleaseCardLink(release: release)
                    }
                }
                .padding(14)
                .background(AnixColors.background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
    }

    // MARK: - Networking

    /// Shows the new theme right away when its look is known, then checks with the server.
    private func applyTheme(id: Int, reply: ProfileTheme?) async {
        guard let profile = displayProfile else { return }
        loadedProfile = appState.rememberThemeChange(themeId: id, reply: reply, shown: profile)
        await loadProfile()
        guard appState.isWaitingForTheme else { return }
        Task {
            for delay in [1, 2, 4, 8] {
                try? await Task.sleep(nanoseconds: UInt64(delay) * 1_000_000_000)
                guard appState.isWaitingForTheme else { return }
                await loadProfile()
            }
        }
    }

    /// Puts the new badge on the already loaded profile instead of re-fetching it.
    private func applyLocalBadge(_ badge: ProfileBadge?) {
        guard let profileId = displayProfile?.id else { return }
        appState.rememberBadgeChange(badge, profileId: profileId)
        if let loadedProfile {
            self.loadedProfile = loadedProfile.updatingBadge(badge)
        }
    }

    private func loadBlog(profileId: Int) async {
        defer { isBlogSettled = true }
        guard let response = try? await appState.client.channelBlog(profileId: profileId) else { return }
        blogChannel = response.channel
        guard profileId == appState.currentProfile?.id else { return }
        let cover = response.channel?.cover.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        savedOwnCover = cover.isEmpty || cover.hasSuffix("/no_cover.jpg") ? "" : "\(profileId) \(cover)"
    }

    /// Gives the cover up to a second, so that the header does not change its height on screen.
    private func waitForBlog() async {
        for _ in 0..<20 where !isBlogSettled && !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
    }

    private func loadProfile() async {
        if let explicitId = profileId {
            isLoading = true
            errorMessage = nil
            let blogTask = Task { await loadBlog(profileId: explicitId) }
            do {
                let res = try await appState.client.profile(id: explicitId)
                let fresh = appState.reconcileRecentChanges(res.profile)
                if loadedProfile == nil {
                    await waitForBlog()
                }
                loadedProfile = fresh
                if res.isMyProfile {
                    appState.currentProfile = fresh
                    appState.store.saveCachedProfile(fresh)
                }
            } catch {
                if displayProfile == nil {
                    errorMessage = error.localizedDescription
                }
            }
            await blogTask.value
            isLoading = false
            return
        }

        // Own profile view: verify `is_my_profile` and self-heal if poisoned/missing.
        guard appState.isAuthenticated else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        if let currentId = appState.currentProfile?.id {
            do {
                let res = try await appState.client.profile(id: currentId)
                if res.isMyProfile {
                    let fresh = appState.reconcileRecentChanges(res.profile)
                    loadedProfile = fresh
                    appState.currentProfile = fresh
                    appState.store.saveCachedProfile(fresh)
                    await loadBlog(profileId: res.profile.id)
                } else {
                    loadedProfile = nil
                    await appState.refreshProfile()
                    if let healed = appState.currentProfile {
                        loadedProfile = healed
                        await loadBlog(profileId: healed.id)
                    } else {
                        errorMessage = "Не удалось загрузить ваш профиль. Попробуйте войти заново."
                    }
                }
            } catch {
                if displayProfile == nil {
                    errorMessage = error.localizedDescription
                }
            }
        } else {
            await appState.refreshProfile()
            if let healed = appState.currentProfile {
                loadedProfile = healed
                await loadBlog(profileId: healed.id)
            } else if displayProfile == nil {
                errorMessage = "Не удалось загрузить ваш профиль. Попробуйте войти заново."
            }
        }
    }

    private func loadActiveTab(profile: Profile) async {
        isLoadingTab = true
        defer { isLoadingTab = false }
        switch selectedTab {
        case .votes:
            if let res = try? await appState.client.profileVotedReleases(profileId: profile.id, page: 0) {
                votes = res.content
            }
        case .collections:
            if let res = try? await appState.client.profileCollections(profileId: profile.id, page: 0) {
                collections = res.content
            }
        case .comments:
            if let res = try? await appState.client.profileReleaseComments(profileId: profile.id, page: 0, sort: .newest) {
                comments = res.content
            }
        case .videos:
            let client = appState.client
            let profileId = profile.id
            let favTask = Task { try? await client.profileFavoriteVideos(profileId: profileId, page: 0) }
            let ownTask = Task { try? await client.profileVideos(profileId: profileId, page: 0) }
            let favRes = await favTask.value
            let ownRes = await ownTask.value
            var merged: [ReleaseVideoItem] = []
            var seen = Set<Int>()
            for item in (favRes?.content ?? []) + (ownRes?.content ?? []) {
                if seen.insert(item.id).inserted {
                    merged.append(item)
                }
            }
            videos = merged
            hasLoadedVideos = true
        case .statistics, .badges, .history:
            break
        }
    }

    private func toggleFriend(_ profile: Profile) async {
        isUpdatingFriend = true
        defer { isUpdatingFriend = false }
        do {
            let status = profile.friendStatus
            if status == 2 || status == 0 {
                let res = try await appState.client.removeFriend(profileId: profile.id)
                loadedProfile = profile.updatingFriendStatus(res.friendStatus)
                if res.code == 2 {
                    toast = "Заявка отменена"
                } else if res.code == 3 {
                    toast = "Удалён из друзей"
                } else {
                    toast = status == 2 ? "Удалён из друзей" : "Заявка отменена"
                }
            } else {
                let res = try await appState.client.sendFriendRequest(profileId: profile.id)
                let fallbackStatus = (res.code == 2) ? 2 : 0
                loadedProfile = profile.updatingFriendStatus(res.friendStatus ?? fallbackStatus)
                if res.code == 2 || res.friendStatus == 2 {
                    toast = "Заявка в друзья принята"
                } else {
                    toast = "Заявка в друзья отправлена"
                }
            }
            Haptics.success()
            Task { await loadProfile() }
        } catch {
            toast = error.localizedDescription
            Haptics.error()
        }
    }

    private func hideIncomingFriendRequest(_ profile: Profile) async {
        isHidingIncomingRequest = true
        defer { isHidingIncomingRequest = false }
        do {
            try await appState.client.hideFriendRequest(profileId: profile.id)
            loadedProfile = profile.updatingFriendStatus(nil)
            toast = "Заявка скрыта"
            Haptics.success()
            Task { await loadProfile() }
        } catch {
            toast = error.localizedDescription
            Haptics.error()
        }
    }

    private func toggleChannelNotifications(_ channel: FeedChannel) async {
        isUpdatingNotifications = true
        defer { isUpdatingNotifications = false }
        let currentlyEnabled = channel.isNotificationsEnabled
        do {
            if currentlyEnabled {
                try await appState.client.disableChannelNotifications(channelId: channel.id)
            } else {
                try await appState.client.enableChannelNotifications(channelId: channel.id)
            }
            blogChannel = channel.updatingNotifications(!currentlyEnabled)
            toast = currentlyEnabled
                ? "Уведомления о новых записях выключены"
                : "Уведомления о новых записях включены"
            Haptics.success()
        } catch {
            toast = error.localizedDescription
            Haptics.error()
        }
    }
}

// MARK: - Semicircular arc gauge

/// Soft press feedback for the round «Все списки» button.
private struct AllListsButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

private struct ProfileListsArcGauge: View {
    let watching: Int
    let inPlans: Int
    let completed: Int
    let holdOn: Int
    let dropped: Int

    private var segments: [(color: Color, value: Int)] {
        [
            (BookmarkType.watching.chartColor, max(watching, 0)),
            (BookmarkType.inPlans.chartColor, max(inPlans, 0)),
            (BookmarkType.completed.chartColor, max(completed, 0)),
            (BookmarkType.holdOn.chartColor, max(holdOn, 0)),
            (BookmarkType.dropped.chartColor, max(dropped, 0)),
        ].filter { $0.value > 0 }
    }

    var body: some View {
        Canvas { context, size in
            let lineWidth: CGFloat = 15
            let startAngleDeg: Double = 170
            let sweepDeg: Double = 200
            let overhangRatio: CGFloat = CGFloat(sin(10.0 * .pi / 180.0)) // ~0.1736

            let maxRadiusByWidth = (size.width - lineWidth - 4) / 2
            let maxRadiusByHeight = (size.height - lineWidth - 8) / (1 + overhangRatio)
            let radius = min(maxRadiusByWidth, maxRadiusByHeight)
            guard radius > 12 else { return }

            let overhang = radius * overhangRatio
            let center = CGPoint(x: size.width / 2, y: size.height - lineWidth / 2 - overhang - 4)
            let total = segments.reduce(0) { $0 + $1.value }

            let trackPath = Path { path in
                path.addArc(
                    center: center,
                    radius: radius,
                    startAngle: .degrees(startAngleDeg),
                    endAngle: .degrees(startAngleDeg + sweepDeg),
                    clockwise: false
                )
            }
            context.stroke(
                trackPath,
                with: .color(Color.white.opacity(0.08)),
                style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
            )

            guard total > 0 else { return }

            let active = segments
            let gapDeg: Double = active.count > 1 ? 11.0 : 0
            let usableDeg = max(sweepDeg - gapDeg * Double(active.count - 1), 10)
            var currentDeg = startAngleDeg

            for seg in active {
                let rawSpan = usableDeg * Double(seg.value) / Double(total)
                let span = max(rawSpan, 1.5)
                var arc = Path()
                arc.addArc(
                    center: center,
                    radius: radius,
                    startAngle: .degrees(currentDeg),
                    endAngle: .degrees(currentDeg + span),
                    clockwise: false
                )
                context.stroke(
                    arc,
                    with: .color(seg.color),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                currentDeg += span + gapDeg
            }
        }
    }
}

// MARK: - Formatting helpers

private enum ProfileFormatters {
    private static let monthsShort = [
        "янв.", "фев.", "мар.", "апр.", "мая", "июн.",
        "июл.", "авг.", "сен.", "окт.", "ноя.", "дек.",
    ]

    static func registerDate(_ timestamp: Int) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(timestamp))
        let parts = Calendar.current.dateComponents([.day, .month, .year], from: date)
        let day = parts.day ?? 1
        let month = monthsShort[max(0, min(11, (parts.month ?? 1) - 1))]
        let year = parts.year ?? 2021
        return "\(day) \(month) \(year)"
    }

    static func spacedInt(_ value: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.groupingSeparator = " "
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    static func watchTimeMultiline(minutes: Int, format: WatchTimeFormat = .daysAndHours) -> String {
        guard minutes > 0 else { return "0 минут" }
        if format == .hours, minutes >= 60 {
            let totalHours = minutes / 60
            let mins = minutes % 60
            let hWord = AnixFormat.plural(totalHours, "час", "часа", "часов")
            let mWord = AnixFormat.plural(mins, "минута", "минуты", "минут")
            let head = "~ \(spacedInt(totalHours)) \(hWord)"
            return mins > 0 ? head + "\n\(mins) \(mWord)" : head
        }
        let days = minutes / 1440
        let hours = (minutes % 1440) / 60
        let mins = minutes % 60
        if days > 0 {
            let dWord = AnixFormat.plural(days, "день", "дня", "дней")
            let hWord = AnixFormat.plural(hours, "час", "часа", "часов")
            return hours > 0 ? "~ \(days) \(dWord)\n\(hours) \(hWord)" : "~ \(days) \(dWord)"
        }
        if hours > 0 {
            let hWord = AnixFormat.plural(hours, "час", "часа", "часов")
            let mWord = AnixFormat.plural(mins, "минута", "минуты", "минут")
            return mins > 0 ? "~ \(hours) \(hWord)\n\(mins) \(mWord)" : "~ \(hours) \(hWord)"
        }
        return "\(mins) \(AnixFormat.plural(mins, "минута", "минуты", "минут"))"
    }

    static func shortDayMonth(timestamp: Int, fallbackDay: Int) -> String {
        if timestamp > 0 {
            return shortDayMonth(date: Date(timeIntervalSince1970: TimeInterval(timestamp)))
        }
        return fallbackDay > 0 ? String(format: "%02d", fallbackDay) : "—"
    }

    static func shortDayMonth(date: Date) -> String {
        let parts = Calendar.current.dateComponents([.day, .month], from: date)
        return String(format: "%02d.%02d", parts.day ?? 1, parts.month ?? 1)
    }
}

// MARK: - More actions sheet

private struct ProfileMoreSheet: View {
    let profileId: Int
    let onLoginHistory: () -> Void
    let onCopied: () -> Void

    private var profileURLString: String { "https://anixart.tv/profile/\(profileId)" }

    var body: some View {
        VStack(spacing: 4) {
            AnixSheetGrip()

            Button {
                Haptics.tap()
                onLoginHistory()
            } label: {
                sheetRow(icon: "text.magnifyingglass", title: "История никнейма")
            }
            .buttonStyle(.plain)

            if let url = URL(string: profileURLString) {
                ShareLink(item: url) {
                    sheetRow(icon: "square.and.arrow.up", title: "Поделиться")
                }
                .buttonStyle(.plain)
            }

            Button {
                Haptics.success()
                UIPasteboard.general.string = profileURLString
                onCopied()
            } label: {
                sheetRow(icon: "doc.on.doc", title: "Скопировать ссылку")
            }
            .buttonStyle(.plain)

            Spacer()
        }
        .padding(.horizontal, 12)
        .background(AnixColors.surface.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }

    private func sheetRow(icon: String, title: String) -> some View {
        HStack(spacing: 16) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(AnixColors.textBody)
                .frame(width: 28)
            Text(title)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(AnixColors.textPrimary)
            Spacer()
        }
        .padding(.horizontal, 12)
        .frame(height: 52)
        .contentShape(Rectangle())
    }
}

// MARK: - Login history sheet

private struct ProfileLoginHistorySheet: View {
    let profileId: Int

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @StateObject private var paginator: Paginator<ProfileLoginHistoryItem>

    init(profileId: Int) {
        self.profileId = profileId
        _paginator = StateObject(wrappedValue: Paginator<ProfileLoginHistoryItem> { client, page in
            try await client.profileLoginHistory(profileId: profileId, page: page)
        })
    }

    var body: some View {
        VStack(spacing: 0) {
            AnixSheetGrip()
            HStack {
                Text("История никнейма")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(AnixColors.textPrimary)
                Spacer()
                AnixIconButton("xmark", accessibilityLabel: "Закрыть", color: AnixColors.textSecondary) {
                    dismiss()
                }
            }
            .padding(.leading, 20)
            .padding(.trailing, 8)

            ScrollView {
                if paginator.items.isEmpty && (paginator.isLoading || !paginator.hasLoaded) {
                    ProgressView().tint(AnixColors.indicatorLabel).padding(.top, 36)
                } else if paginator.items.isEmpty, let error = paginator.errorMessage {
                    EmptyStateView.error(error) {
                        Task { await paginator.refresh(client: appState.client) }
                    }
                } else if paginator.items.isEmpty {
                    EmptyStateView(systemImage: "clock", title: "Никнейм ещё не менялся")
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(paginator.items) { item in
                            HStack {
                                Text(item.newLogin)
                                    .font(.system(size: 15.5, weight: .medium))
                                    .foregroundStyle(AnixColors.textPrimary)
                                Spacer()
                                Text(ProfileFormatters.registerDate(item.timestamp))
                                    .font(.system(size: 13))
                                    .foregroundStyle(AnixColors.textSecondary)
                            }
                            .padding(.horizontal, 20)
                            .frame(height: 52)
                            .onAppear {
                                Task { await paginator.loadMoreIfNeeded(current: item, client: appState.client) }
                            }
                            Rectangle().fill(AnixColors.border).frame(height: 0.5).padding(.leading, 20)
                        }
                    }
                }
            }
            .task(id: PaginatorLoadKey(paginator)) {
                await paginator.loadIfNeeded(client: appState.client)
            }
        }
        .background(AnixColors.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }
}
