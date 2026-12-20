import SwiftUI
import PhotosUI
import UIKit
import AnixCore

/// Official Anixart v11 «Редактировать профиль» screen with full working actions.
struct ProfileEditView: View {
    let profile: Profile
    let onProfileUpdated: () async -> Void
    let onOpenLoginHistory: () -> Void
    let onOpenBadges: () -> Void

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var prefs: ProfilePreferences?
    @State private var healthStatus: ProfileHealthStatusResponse?
    @State private var blogChannel: FeedChannel?
    @State private var currentLogin: String
    @State private var currentAvatarURL: String
    @State private var statusText: String
    @State private var isSavingStatus = false
    @State private var isLoading = false

    @State private var avatarPickerItem: PhotosPickerItem?
    @State private var coverPickerItem: PhotosPickerItem?
    @State private var pickedAvatarImage: UIImage?
    @State private var pickedCoverImage: UIImage?
    @State private var isUploadingAvatar = false
    @State private var isUploadingCover = false
    @State private var showAvatarPicker = false
    @State private var showCoverPicker = false
    @State private var showAvatarActions = false
    /// Real status-bar inset: the cover runs under it, its buttons sit below it.
    @State private var topSafeInset: CGFloat = 0

    @State private var privacyStats = 0
    @State private var privacyCounts = 0
    @State private var privacySocial = 0
    @State private var privacyFriends = 0

    @State private var showSocialSheet = false
    @State private var showLoginEditSheet = false
    @State private var showBlocklistSheet = false
    @State private var showMutedChannelsSheet = false
    @State private var showEmailSheet = false
    @State private var showPasswordSheet = false
    @State private var showHealthSheet = false
    @State private var showDeleteAvatarConfirm = false
    @State private var showDeleteCoverConfirm = false
    @State private var showSignOutConfirm = false
    @State private var toast: String?

    init(
        profile: Profile,
        blogChannel: FeedChannel? = nil,
        onProfileUpdated: @escaping () async -> Void,
        onOpenLoginHistory: @escaping () -> Void,
        onOpenBadges: @escaping () -> Void
    ) {
        self.profile = profile
        self.onProfileUpdated = onProfileUpdated
        self.onOpenLoginHistory = onOpenLoginHistory
        self.onOpenBadges = onOpenBadges
        _blogChannel = State(initialValue: blogChannel)
        _currentLogin = State(initialValue: profile.login)
        _currentAvatarURL = State(initialValue: profile.avatar)
        _statusText = State(initialValue: profile.status)
    }

    private var healthDotColor: Color {
        let now = Int(Date().timeIntervalSince1970)
        if profile.isBanned || (healthStatus?.isBanned(now: now) ?? false) {
            return AnixColors.badgeRed
        }
        if healthStatus?.isBlogSuspended(now: now) == true || healthStatus?.isBlogMuted(now: now) == true {
            return AnixColors.favoriteGold
        }
        return AnixColors.votePositive
    }

    private var healthSubtitle: String {
        let now = Int(Date().timeIntervalSince1970)
        if profile.isBanned || (healthStatus?.isBanned(now: now) ?? false) {
            return "Есть активные ограничения"
        }
        if healthStatus?.isBlogSuspended(now: now) == true || healthStatus?.isBlogMuted(now: now) == true {
            return "Ограничения для вашего блога"
        }
        return "История нарушений и ограничений"
    }

    private var effectiveCoverURL: String {
        let blogCover = blogChannel?.cover.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return blogCover.isEmpty ? profile.resolvedCoverURL : blogCover
    }

    private var effectiveCoverAnimationURL: String {
        let blogAnim = blogChannel?.coverAnimation.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return blogAnim.isEmpty ? profile.resolvedCoverAnimationURL : blogAnim
    }

    private var effectiveAvatarAnimationURL: String {
        let profileAnim = profile.resolvedAvatarAnimationURL
        if !profileAnim.isEmpty { return profileAnim }
        return blogChannel?.avatarAnimation.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private var statusDirty: Bool {
        statusText.trimmingCharacters(in: .whitespacesAndNewlines) != profile.status.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        ZStack(alignment: .top) {
            AnixColors.background.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 0) {
                    editHero

                    VStack(alignment: .leading, spacing: 18) {
                        statusEditor

                        // Значок / Никнейм / Социальные сети
                        connectedGroup {
                            Button {
                                Haptics.tap()
                                onOpenBadges()
                            } label: {
                                HStack(spacing: 14) {
                                    // The profile's badge is the one we keep up to date locally.
                                    let currentBadge = profile.badge
                                    Group {
                                        if let currentBadge {
                                            BadgeArtwork(badge: currentBadge, iconSize: 18)
                                        } else {
                                            BadgeSlotPlaceholder(size: 30)
                                        }
                                    }
                                    .frame(width: 30, height: 30)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Значок")
                                            .font(.system(size: 15.5, weight: .medium))
                                            .foregroundStyle(AnixColors.textPrimary)
                                        Text(currentBadge?.name ?? "Не выбран")
                                            .font(.system(size: 13))
                                            .foregroundStyle(AnixColors.textSecondary)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    chevron
                                }
                                .padding(.horizontal, 16)
                                .frame(minHeight: 58)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            groupDivider

                            Button {
                                Haptics.tap()
                                if prefs?.isChangeLoginBanned == true {
                                    toast = "Смена никнейма временно ограничена"
                                } else {
                                    showLoginEditSheet = true
                                }
                            } label: {
                                editRow(
                                    title: "Никнейм",
                                    subtitle: currentLogin,
                                    showsChevron: true
                                )
                            }
                            .buttonStyle(.plain)

                            groupDivider

                            Button {
                                Haptics.tap()
                                showSocialSheet = true
                            } label: {
                                editRow(
                                    title: "Социальные сети",
                                    subtitle: "Укажите ссылки на свои страницы в соц. сетях",
                                    showsChevron: true
                                )
                            }
                            .buttonStyle(.plain)
                        }

                        // Приватность
                        sectionLabel("Приватность")
                        connectedGroup {
                            privacyPickerRow(
                                title: "Статистика, оценки и история просмотра",
                                value: privacyStats
                            ) { next in
                                privacyStats = next
                                Task { await updatePrivacy { try await appState.client.updatePrivacyStats(next) } }
                            }
                            groupDivider
                            privacyPickerRow(
                                title: "Комментарии, коллекции, видео и друзья",
                                value: privacyCounts
                            ) { next in
                                privacyCounts = next
                                Task { await updatePrivacy { try await appState.client.updatePrivacyCounts(next) } }
                            }
                            groupDivider
                            privacyPickerRow(
                                title: "Социальные сети",
                                value: privacySocial
                            ) { next in
                                privacySocial = next
                                Task { await updatePrivacy { try await appState.client.updatePrivacySocial(next) } }
                            }
                            groupDivider
                            privacyPickerRow(
                                title: "Заявки в друзья",
                                value: privacyFriends
                            ) { next in
                                privacyFriends = next
                                Task { await updatePrivacy { try await appState.client.updatePrivacyFriendRequests(next) } }
                            }
                        }

                        // Блоклист / Скрытые каналы
                        connectedGroup {
                            Button {
                                Haptics.tap()
                                showBlocklistSheet = true
                            } label: {
                                editRow(
                                    title: "Блоклист",
                                    subtitle: "Список пользователей, которым запрещён доступ к Вашей странице",
                                    showsChevron: true
                                )
                            }
                            .buttonStyle(.plain)

                            groupDivider

                            Button {
                                Haptics.tap()
                                showMutedChannelsSheet = true
                            } label: {
                                editRow(title: "Скрытые каналы", showsChevron: true)
                            }
                            .buttonStyle(.plain)
                        }

                        // Аккаунт
                        sectionLabel("Аккаунт")
                        connectedGroup {
                            Button {
                                Haptics.tap()
                                showEmailSheet = true
                            } label: {
                                editRow(
                                    title: "Email",
                                    subtitle: prefs?.emailHint ?? "Привязанная почта",
                                    showsChevron: true
                                )
                            }
                            .buttonStyle(.plain)

                            groupDivider

                            Button {
                                Haptics.tap()
                                showPasswordSheet = true
                            } label: {
                                editRow(
                                    title: "Пароль",
                                    subtitle: "Изменить пароль учётной записи",
                                    showsChevron: true
                                )
                            }
                            .buttonStyle(.plain)

                            groupDivider

                            Button {
                                Haptics.tap()
                                showHealthSheet = true
                            } label: {
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Text("Здоровье аккаунта")
                                                .font(.system(size: 15.5, weight: .medium))
                                                .foregroundStyle(AnixColors.textPrimary)
                                            Circle()
                                                .fill(healthDotColor)
                                                .frame(width: 7, height: 7)
                                        }
                                        Text(healthSubtitle)
                                            .font(.system(size: 13))
                                            .foregroundStyle(AnixColors.textSecondary)
                                    }
                                    Spacer()
                                    chevron
                                }
                                .padding(.horizontal, 16)
                                .frame(minHeight: 58)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }

                        // Выйти / Удаление аккаунта
                        connectedGroup {
                            Button {
                                showSignOutConfirm = true
                            } label: {
                                editRow(title: "Выйти из учётной записи")
                            }
                            .buttonStyle(.plain)
                            groupDivider
                            Button {
                                toast = "Удаление аккаунта доступно в веб-версии Anixart"
                            } label: {
                                editRow(
                                    title: "Удаление аккаунта",
                                    subtitle: "Запросить удаление аккаунта или отменить ранее созданный запрос",
                                    titleColor: Color(hex: "#F2A7A5"),
                                    showsChevron: true
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, AnixLayout.horizontalPadding)
                    .padding(.top, 10)
                    .padding(.bottom, 36)
                }
            }
            .ignoresSafeArea(edges: .top)
            .scrollIndicators(.hidden)

            // Floating top bar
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
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
        }
        .background(
            // Measured on the root, which respects the safe area (inside `.ignoresSafeArea()` it reads 0).
            GeometryReader { proxy in
                Color.clear
                    .onAppear { topSafeInset = proxy.safeAreaInsets.top }
                    .onChange(of: proxy.safeAreaInsets.top) { topSafeInset = $0 }
            }
        )
        .preferredColorScheme(.dark)
        .onAppear {
            CrashReporter.breadcrumb("Редактор профиля: экран появился")
        }
        .task {
            await loadPreferences()
        }
        // Pickers are presented as modifiers (not embedded `PhotosPicker` views with a
        // context menu on top), which is what kept taking the whole app down on open.
        .photosPicker(isPresented: $showAvatarPicker, selection: $avatarPickerItem, matching: .images)
        .photosPicker(isPresented: $showCoverPicker, selection: $coverPickerItem, matching: .images)
        .confirmationDialog("Аватар", isPresented: $showAvatarActions, titleVisibility: .hidden) {
            Button("Выбрать новое фото") {
                showAvatarPicker = true
            }
            Button("Удалить аватар", role: .destructive) {
                showDeleteAvatarConfirm = true
            }
            Button("Отмена", role: .cancel) {}
        }
        .onChange(of: avatarPickerItem) { item in
            guard let item else { return }
            Task { await handlePickedAvatar(item) }
        }
        .onChange(of: coverPickerItem) { item in
            guard let item else { return }
            Task { await handlePickedCover(item) }
        }
        .sheet(isPresented: $showLoginEditSheet) {
            ProfileLoginEditSheet(
                currentLogin: currentLogin,
                onLoginChanged: { updatedLogin in
                    currentLogin = updatedLogin
                    toast = "Никнейм успешно изменён"
                    Task {
                        await onProfileUpdated()
                        await loadPreferences()
                    }
                },
                onOpenHistory: {
                    showLoginEditSheet = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        onOpenLoginHistory()
                    }
                }
            )
            .environmentObject(appState)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.hidden)
        }
        .sheet(isPresented: $showBlocklistSheet) {
            ProfileBlocklistSheet()
                .environmentObject(appState)
                .presentationDetents([.large])
                .presentationDragIndicator(.hidden)
        }
        .sheet(isPresented: $showMutedChannelsSheet) {
            ProfileMutedChannelsSheet()
                .environmentObject(appState)
                .presentationDetents([.large])
                .presentationDragIndicator(.hidden)
        }
        .sheet(isPresented: $showEmailSheet) {
            ProfileEmailChangeSheet(emailHint: prefs?.emailHint) {
                toast = "Email успешно изменён"
                Task { await loadPreferences() }
            }
            .environmentObject(appState)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.hidden)
        }
        .sheet(isPresented: $showPasswordSheet) {
            ProfilePasswordChangeSheet {
                toast = "Пароль успешно изменён"
            }
            .environmentObject(appState)
            .presentationDetents([.medium])
            .presentationDragIndicator(.hidden)
        }
        .sheet(isPresented: $showHealthSheet) {
            ProfileHealthSheet(isProfileBanned: profile.isBanned)
                .environmentObject(appState)
                .presentationDetents([.large])
                .presentationDragIndicator(.hidden)
        }
        .alert("Удалить аватар?", isPresented: $showDeleteAvatarConfirm) {
            Button("Отмена", role: .cancel) {}
            Button("Удалить", role: .destructive) {
                Task { await removeAvatar() }
            }
        }
        .alert("Удалить обложку?", isPresented: $showDeleteCoverConfirm) {
            Button("Отмена", role: .cancel) {}
            Button("Удалить", role: .destructive) {
                Task { await removeCover() }
            }
        }
        .sheet(isPresented: $showSocialSheet) {
            // Until the sheet's own request answers: whatever we already know. An empty string in
            // the preferences must not hide a link the profile does have.
            ProfileSocialEditSheet(
                vk: Self.firstFilled(prefs?.vkPage, profile.vkPage),
                tg: Self.firstFilled(prefs?.tgPage, profile.tgPage),
                inst: Self.firstFilled(prefs?.instPage, profile.instPage),
                tt: Self.firstFilled(prefs?.ttPage, profile.ttPage),
                discord: Self.firstFilled(prefs?.discordPage, profile.discordPage)
            ) { vk, tg, inst, tt, discord in
                Task {
                    do {
                        try await appState.client.updateSocialPages(vk: vk, tg: tg, inst: inst, tt: tt, discord: discord)
                        await loadPreferences()
                        toast = "Социальные сети сохранены"
                        Haptics.success()
                    } catch {
                        toast = error.localizedDescription
                        Haptics.error()
                    }
                }
            }
            .environmentObject(appState)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.hidden)
        }
        .alert("Выйти из учётной записи?", isPresented: $showSignOutConfirm) {
            Button("Отмена", role: .cancel) {}
            Button("Выйти", role: .destructive) {
                Task {
                    await appState.signOut()
                    dismiss()
                }
            }
        }
        .anixToast($toast)
    }

    // MARK: - Cover controls

    /// «Удалить обложку» / «Изменить обложку» sit on the cover itself and scroll away with it;
    /// only the back button stays pinned.
    private var coverControls: some View {
        HStack(spacing: 8) {
            if !effectiveCoverURL.isEmpty || pickedCoverImage != nil {
                Button {
                    Haptics.tap()
                    showDeleteCoverConfirm = true
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(Color.black.opacity(0.62), in: Circle())
                        .overlay(Circle().strokeBorder(AnixColors.border, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(isUploadingCover)
                .accessibilityLabel("Удалить обложку")
            }

            Button {
                Haptics.tap()
                showCoverPicker = true
            } label: {
                HStack(spacing: 6) {
                    if isUploadingCover {
                        ProgressView().tint(.white).scaleEffect(0.75)
                    } else {
                        Image(systemName: "camera")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    Text(isUploadingCover ? "Загрузка..." : "Изменить обложку")
                        .font(.system(size: 13, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .frame(height: 36)
                .background(Color.black.opacity(0.62), in: Capsule())
                .overlay(Capsule().strokeBorder(AnixColors.border, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .disabled(isUploadingCover)
        }
    }

    // MARK: - Hero Cover + Avatar with Camera Badge

    private var editHero: some View {
        ZStack(alignment: .bottom) {
            ZStack {
                if let pickedCoverImage {
                    Image(uiImage: pickedCoverImage)
                        .resizable()
                        .scaledToFill()
                } else {
                    let coverURL = effectiveCoverURL
                    if !coverURL.isEmpty {
                        AsyncPosterImage(urlString: coverURL, showsPlaceholderIcon: false)
                    } else if !currentAvatarURL.isEmpty {
                        AsyncPosterImage(urlString: currentAvatarURL, showsPlaceholderIcon: false)
                            .blur(radius: 28)
                            .overlay(AnixColors.background.opacity(0.45))
                    } else {
                        LinearGradient(colors: [Color(hex: "#2B3530"), Color(hex: "#191C1B")], startPoint: .top, endPoint: .bottom)
                    }
                    let coverAnim = effectiveCoverAnimationURL
                    if !coverAnim.isEmpty {
                        if AnixMediaURL.isVideo(coverAnim) {
                            LoopVideoView(urlString: coverAnim)
                        } else {
                            AsyncPosterImage(urlString: coverAnim, showsPlaceholderIcon: false, showsBackground: false)
                        }
                    }
                }
            }
            .frame(height: 170 + topSafeInset)
            .frame(maxWidth: .infinity)
            .clipped()
            .overlay(alignment: .topTrailing) {
                coverControls
                    .padding(.top, topSafeInset + 8)
                    .padding(.trailing, 12)
            }

            CornerRadiiRectangle(topLeading: 28, topTrailing: 28, bottomLeading: 0, bottomTrailing: 0)
                .fill(AnixColors.background)
                .frame(height: 28)

            ZStack(alignment: .bottomTrailing) {
                ZStack {
                    Circle().fill(AnixColors.background).frame(width: 108, height: 108)
                    if let pickedAvatarImage {
                        Image(uiImage: pickedAvatarImage)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 96, height: 96)
                            .clipShape(Circle())
                    } else {
                        AvatarView(urlString: currentAvatarURL, size: 96, animationURL: effectiveAvatarAnimationURL)
                    }
                    if isUploadingAvatar {
                        Circle().fill(Color.black.opacity(0.55)).frame(width: 96, height: 96)
                        ProgressView().tint(.white)
                    }
                }
                if prefs?.isChangeAvatarBanned == true {
                    Button {
                        toast = "Смена аватара временно ограничена"
                    } label: {
                        avatarBadgeIcon
                    }
                    .buttonStyle(.plain)
                    .offset(x: -4, y: -4)
                } else {
                    Button {
                        Haptics.tap()
                        if currentAvatarURL.isEmpty && pickedAvatarImage == nil {
                            showAvatarPicker = true
                        } else {
                            showAvatarActions = true
                        }
                    } label: {
                        avatarBadgeIcon
                    }
                    .buttonStyle(.plain)
                    .disabled(isUploadingAvatar)
                    .accessibilityLabel("Изменить аватар")
                    .offset(x: -4, y: -4)
                }
            }
            .offset(y: 40)
        }
        .padding(.bottom, 48)
    }

    private var avatarBadgeIcon: some View {
        Image(systemName: "camera.fill")
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 30, height: 30)
            .background(Color(hex: "#E6687A"), in: Circle())
            .overlay(Circle().strokeBorder(AnixColors.background, lineWidth: 2.5))
    }

    // MARK: - Статус

    private var statusEditor: some View {
        VStack(alignment: .trailing, spacing: 4) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Статус")
                        .font(.system(size: 12))
                        .foregroundStyle(AnixColors.textSecondary)
                    TextField(
                        "",
                        text: $statusText,
                        prompt: Text("Напишите о себе...").foregroundColor(AnixColors.textTertiary),
                        axis: .vertical
                    )
                    .font(.system(size: 15))
                    .foregroundStyle(AnixColors.textPrimary)
                    .lineLimit(1...4)
                    .onChange(of: statusText) { newValue in
                        if newValue.count > 80 {
                            statusText = String(newValue.prefix(80))
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if !statusText.isEmpty {
                    Button {
                        statusText = ""
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(AnixColors.textSecondary)
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(14)
            .background(AnixColors.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(AnixColors.border, lineWidth: 1)
            )

            HStack {
                if statusDirty {
                    Button {
                        Task { await saveStatus() }
                    } label: {
                        HStack(spacing: 6) {
                            if isSavingStatus {
                                ProgressView().tint(AnixColors.watchButtonFg).scaleEffect(0.75)
                            }
                            Text("Сохранить статус")
                                .font(.system(size: 12.5, weight: .semibold))
                        }
                        .foregroundStyle(AnixColors.watchButtonFg)
                        .padding(.horizontal, 12)
                        .frame(height: 28)
                        .background(AnixColors.watchButtonBg, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(isSavingStatus)
                }
                Spacer()
                Text("\(statusText.count)/80")
                    .font(.system(size: 11.5).monospacedDigit())
                    .foregroundStyle(AnixColors.textTertiary)
            }
            .padding(.horizontal, 6)
        }
    }

    // MARK: - Helpers

    private func sectionLabel(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 13.5, weight: .semibold))
            .foregroundStyle(AnixColors.textSecondaryLight)
            .padding(.horizontal, 8)
            .padding(.bottom, -10)
    }

    private func connectedGroup<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) {
            content()
        }
        .background(AnixColors.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(AnixColors.border, lineWidth: 1)
        )
    }

    private var groupDivider: some View {
        Rectangle()
            .fill(AnixColors.border)
            .frame(height: 1)
    }

    private var chevron: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(AnixColors.textTertiary)
    }

    private func editRow(
        title: String,
        subtitle: String? = nil,
        titleColor: Color = AnixColors.textPrimary,
        showsChevron: Bool = false
    ) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 15.5, weight: .medium))
                    .foregroundStyle(titleColor)
                    .lineLimit(2)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 13))
                        .foregroundStyle(AnixColors.textSecondary)
                        .lineLimit(2)
                }
            }
            Spacer()
            if showsChevron {
                chevron
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(minHeight: 54)
        .contentShape(Rectangle())
    }

    private func privacyPickerRow(title: String, value: Int, onChange: @escaping (Int) -> Void) -> some View {
        Menu {
            Button("Все пользователи") { onChange(0) }
            Button("Только друзья") { onChange(1) }
            Button("Никто") { onChange(2) }
        } label: {
            editRow(title: title, subtitle: privacyLabel(value))
        }
        .buttonStyle(.plain)
    }

    private func privacyLabel(_ value: Int) -> String {
        switch value {
        case 1: return "Только друзья"
        case 2: return "Никто"
        default: return "Все пользователи"
        }
    }

    // MARK: - API Calls

    private func loadPreferences() async {
        CrashReporter.breadcrumb("Редактор профиля: загрузка настроек, здоровья и блога")
        isLoading = true
        // No `async let` in SwiftUI view structs: the Swift runtime aborts with «freed pointer
        // was not the last allocation» (crash report, 19.12). Plain tasks don't use that allocator.
        let client = appState.client
        let blogProfileId: Int? = blogChannel == nil ? profile.id : nil
        let prefsTask = Task { await Self.fetchPreferences(client) }
        let healthTask = Task { await Self.fetchHealth(client) }
        let blogTask = Task { await Self.fetchBlog(client, profileId: blogProfileId) }

        let loadedBlog = await blogTask.value
        let loadedPrefs = await prefsTask.value
        let loadedHealth = await healthTask.value
        CrashReporter.breadcrumb("Редактор профиля: ответы — настройки \(loadedPrefs == nil ? "нет" : "да"), здоровье \(loadedHealth == nil ? "нет" : "да"), блог \(loadedBlog == nil ? "нет" : "да")")

        if let loadedBlog, blogChannel == nil {
            blogChannel = loadedBlog
        }
        if let loaded = loadedPrefs {
            prefs = loaded
            privacyStats = loaded.privacyStats
            privacyCounts = loaded.privacyCounts
            privacySocial = loaded.privacySocial
            privacyFriends = loaded.privacyFriendRequests
            if !loaded.avatar.isEmpty {
                currentAvatarURL = loaded.avatar
            }
            if !statusDirty && !loaded.status.isEmpty {
                statusText = loaded.status
            }
        }
        if let hs = loadedHealth {
            healthStatus = hs
        }
        isLoading = false
    }

    private static func firstFilled(_ values: String?...) -> String {
        values.lazy
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty } ?? ""
    }

    private static func fetchPreferences(_ client: AnixClient) async -> ProfilePreferences? {
        try? await client.myProfilePreferences()
    }

    private static func fetchHealth(_ client: AnixClient) async -> ProfileHealthStatusResponse? {
        try? await client.profileHealthStatus()
    }

    private static func fetchBlog(_ client: AnixClient, profileId: Int?) async -> FeedChannel? {
        guard let profileId else { return nil }
        return (try? await client.channelBlog(profileId: profileId))?.channel
    }

    private func handlePickedAvatar(_ item: PhotosPickerItem) async {
        guard let raw = try? await item.loadTransferable(type: Data.self),
              let (img, jpeg) = ChannelImageHelper.compressToJPEG(raw, maxDimension: 1024, quality: 0.85) else {
            toast = "Не удалось прочитать изображение"
            return
        }
        isUploadingAvatar = true
        pickedAvatarImage = img
        defer {
            isUploadingAvatar = false
            avatarPickerItem = nil
        }
        do {
            try await appState.client.uploadProfileAvatar(imageData: jpeg)
            await loadPreferences()
            await onProfileUpdated()
            toast = "Аватар обновлён"
            Haptics.success()
        } catch {
            pickedAvatarImage = nil
            toast = error.localizedDescription
            Haptics.error()
        }
    }

    private func removeAvatar() async {
        isUploadingAvatar = true
        defer { isUploadingAvatar = false }
        do {
            try await appState.client.deleteProfileAvatar()
            pickedAvatarImage = nil
            currentAvatarURL = ""
            await onProfileUpdated()
            toast = "Аватар удалён"
            Haptics.success()
        } catch {
            toast = error.localizedDescription
            Haptics.error()
        }
    }

    private func handlePickedCover(_ item: PhotosPickerItem) async {
        guard let raw = try? await item.loadTransferable(type: Data.self),
              let (img, jpeg) = ChannelImageHelper.compressToJPEG(raw, maxDimension: 1920, quality: 0.85) else {
            toast = "Не удалось прочитать изображение"
            return
        }
        isUploadingCover = true
        pickedCoverImage = img
        defer {
            isUploadingCover = false
            coverPickerItem = nil
        }
        do {
            let targetBlog: FeedChannel
            if let existing = blogChannel, existing.id > 0 {
                targetBlog = existing
            } else {
                let created = try await appState.client.createPersonalBlog()
                guard let ch = created.channel, ch.id > 0 else {
                    pickedCoverImage = nil
                    toast = "Не удалось создать блог для обложки"
                    return
                }
                targetBlog = ch
                blogChannel = ch
            }
            _ = try await appState.client.uploadChannelCover(channelId: targetBlog.id, imageData: jpeg)
            if let refreshed = (try? await appState.client.channel(id: targetBlog.id))?.channel {
                blogChannel = refreshed
            }
            await onProfileUpdated()
            toast = "Обложка обновлена"
            Haptics.success()
        } catch {
            pickedCoverImage = nil
            toast = error.localizedDescription
            Haptics.error()
        }
    }

    private func removeCover() async {
        guard let blog = blogChannel, blog.id > 0 else {
            pickedCoverImage = nil
            return
        }
        isUploadingCover = true
        defer { isUploadingCover = false }
        do {
            _ = try await appState.client.deleteChannelCover(channelId: blog.id)
            pickedCoverImage = nil
            if let refreshed = (try? await appState.client.channel(id: blog.id))?.channel {
                blogChannel = refreshed
            }
            await onProfileUpdated()
            toast = "Обложка удалена"
            Haptics.success()
        } catch {
            toast = error.localizedDescription
            Haptics.error()
        }
    }

    private func saveStatus() async {
        isSavingStatus = true
        defer { isSavingStatus = false }
        let trimmed = statusText.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try await appState.client.updateProfileStatus(trimmed)
            await onProfileUpdated()
            toast = "Статус обновлён"
            Haptics.success()
        } catch {
            toast = error.localizedDescription
            Haptics.error()
        }
    }

    private func updatePrivacy(_ operation: () async throws -> Void) async {
        do {
            try await operation()
            Haptics.selection()
        } catch {
            toast = error.localizedDescription
            Haptics.error()
        }
    }
}

private struct ProfileSocialEditSheet: View {
    @State var vk: String
    @State var tg: String
    @State var inst: String
    @State var tt: String
    @State var discord: String
    let onSave: (String, String, String, String, String) -> Void

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var isLoadingLinks = false
    @State private var didLoadLinks = false

    /// Like Anixart v11 (`ProfileSocialPresenter`): the screen asks the server for the saved links.
    /// A field the user already started editing is left alone.
    private func loadLinks() async {
        guard !didLoadLinks else { return }
        didLoadLinks = true
        let initial = (vk, tg, inst, tt, discord)
        isLoadingLinks = true
        let res = try? await appState.client.mySocialPages()
        isLoadingLinks = false
        guard let res else { return }
        if vk == initial.0 { vk = res.vkPage }
        if tg == initial.1 { tg = res.tgPage }
        if inst == initial.2 { inst = res.instPage }
        if tt == initial.3 { tt = res.ttPage }
        if discord == initial.4 { discord = res.discordPage }
    }

    var body: some View {
        VStack(spacing: 0) {
            AnixSheetGrip()
            HStack {
                Text("Социальные сети")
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
                VStack(spacing: 12) {
                    if isLoadingLinks {
                        HStack(spacing: 8) {
                            ProgressView().tint(AnixColors.indicatorLabel).scaleEffect(0.8)
                            Text("Загружаем ваши ссылки…")
                                .font(.system(size: 13))
                                .foregroundStyle(AnixColors.textSecondary)
                            Spacer(minLength: 0)
                        }
                    }
                    AnixTextField(placeholder: "VK", text: $vk)
                    AnixTextField(placeholder: "Telegram", text: $tg)
                    AnixTextField(placeholder: "Instagram", text: $inst)
                    AnixTextField(placeholder: "TikTok", text: $tt)
                    AnixTextField(placeholder: "Discord", text: $discord, submitLabel: .done)

                    AnixFilledButton("Сохранить", kind: .primary, height: 48) {
                        dismiss()
                        onSave(vk, tg, inst, tt, discord)
                    }
                    .padding(.top, 8)
                }
                .padding(20)
            }
        }
        .background(AnixColors.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .task { await loadLinks() }
    }
}
