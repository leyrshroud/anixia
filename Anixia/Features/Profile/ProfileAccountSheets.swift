import SwiftUI
import AnixCore

// MARK: - Date Helper

private enum ProfileDateText {
    static func format(_ timestamp: Int, format: String = "d MMM yyyy") -> String {
        guard timestamp > 0 else { return "—" }
        let date = Date(timeIntervalSince1970: TimeInterval(timestamp))
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "ru_RU")
        fmt.dateFormat = format
        return fmt.string(from: date)
    }

    static func formatWithTime(_ timestamp: Int) -> String {
        format(timestamp, format: "d MMM yyyy, HH:mm")
    }
}

// MARK: - 1. Login Edit Sheet («Никнейм»)

struct ProfileLoginEditSheet: View {
    let currentLogin: String
    let onLoginChanged: (String) -> Void
    let onOpenHistory: () -> Void

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var loginInfo: ProfileLoginInfoResponse?
    @State private var newLogin: String
    @State private var isLoadingInfo = true
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var suggestedLogins: [String] = []
    @State private var showClearHistoryConfirm = false
    @State private var toast: String?

    init(
        currentLogin: String,
        onLoginChanged: @escaping (String) -> Void,
        onOpenHistory: @escaping () -> Void
    ) {
        self.currentLogin = currentLogin
        self.onLoginChanged = onLoginChanged
        self.onOpenHistory = onOpenHistory
        _newLogin = State(initialValue: currentLogin)
    }

    private var trimmedLogin: String {
        newLogin.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canChange: Bool {
        let infoAllows = loginInfo?.isChangeAvailable ?? true
        return infoAllows
            && trimmedLogin.count >= 3
            && trimmedLogin.count <= 20
            && trimmedLogin != (loginInfo?.login ?? currentLogin)
            && !isSaving
    }

    var body: some View {
        VStack(spacing: 0) {
            AnixSheetGrip()
            HStack {
                Text("Никнейм")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(AnixColors.textPrimary)
                Spacer()
                AnixIconButton("xmark", accessibilityLabel: "Закрыть", color: AnixColors.textSecondary) {
                    dismiss()
                }
            }
            .padding(.leading, 20)
            .padding(.trailing, 8)
            .padding(.bottom, 8)

            Rectangle().fill(AnixColors.border).frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if isLoadingInfo {
                        HStack(spacing: 10) {
                            ProgressView().tint(AnixColors.indicatorLabel)
                            Text("Проверяем доступность смены никнейма...")
                                .font(.system(size: 13.5))
                                .foregroundStyle(AnixColors.textSecondary)
                        }
                        .padding(.vertical, 6)
                    } else if let info = loginInfo, !info.isChangeAvailable {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "clock")
                                .font(.system(size: 16))
                                .foregroundStyle(AnixColors.favoriteGold)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Смена никнейма временно недоступна")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(AnixColors.textPrimary)
                                if info.nextChangeAvailableAt > 0 {
                                    Text("Следующая смена возможна \(ProfileDateText.format(info.nextChangeAvailableAt))")
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(AnixColors.textSecondary)
                                }
                            }
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(AnixColors.favoriteGold.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }

                    Text("От 3 до 20 символов. Менять никнейм можно раз в месяц, спонсорам — раз в 2 недели.")
                        .font(.system(size: 13))
                        .foregroundStyle(AnixColors.textSecondary)

                    VStack(alignment: .leading, spacing: 6) {
                        AnixTextField(
                            placeholder: "Новый никнейм",
                            text: $newLogin,
                            contentType: .username
                        )
                        HStack {
                            Spacer()
                            Text("\(trimmedLogin.count)/20")
                                .font(.system(size: 11.5).monospacedDigit())
                                .foregroundStyle(trimmedLogin.count > 20 ? AnixColors.badgeRed : AnixColors.textTertiary)
                        }
                        .padding(.horizontal, 4)
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.system(size: 13.5))
                            .foregroundStyle(AnixColors.badgeRed)
                    }

                    if !suggestedLogins.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Доступные варианты")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(AnixColors.textSecondaryLight)
                            FlowStack(horizontalSpacing: 8, verticalSpacing: 8) {
                                ForEach(suggestedLogins, id: \.self) { option in
                                    AnixChip(title: option, isSelected: false) {
                                        newLogin = option
                                        errorMessage = nil
                                    }
                                }
                            }
                        }
                    }

                    AnixFilledButton("Сохранить никнейм", isLoading: isSaving, isEnabled: canChange) {
                        Task { await submitChange() }
                    }
                    .padding(.top, 4)

                    VStack(spacing: 0) {
                        Button {
                            Haptics.tap()
                            onOpenHistory()
                        } label: {
                            HStack {
                                Label("История никнеймов", systemImage: "clock.arrow.circlepath")
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(AnixColors.textPrimary)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(AnixColors.textTertiary)
                            }
                            .padding(.horizontal, 16)
                            .frame(height: 50)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Rectangle().fill(AnixColors.border).frame(height: 1)

                        Button {
                            Haptics.tap()
                            showClearHistoryConfirm = true
                        } label: {
                            HStack {
                                Label("Очистить историю никнеймов", systemImage: "trash")
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(AnixColors.badgeRed)
                                Spacer()
                            }
                            .padding(.horizontal, 16)
                            .frame(height: 50)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .background(AnixColors.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(AnixColors.border, lineWidth: 1))
                    .padding(.top, 10)
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(AnixColors.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .task {
            await loadInfo()
        }
        .alert("Очистить историю никнеймов?", isPresented: $showClearHistoryConfirm) {
            Button("Отмена", role: .cancel) {}
            Button("Очистить", role: .destructive) {
                Task { await clearHistory() }
            }
        } message: {
            Text("Все предыдущие никнеймы будут удалены из истории профиля.")
        }
        .anixToast($toast)
    }

    private func loadInfo() async {
        isLoadingInfo = true
        defer { isLoadingInfo = false }
        if let info = try? await appState.client.profileLoginInfo() {
            loginInfo = info
            if !info.login.isEmpty {
                newLogin = info.login
            }
        }
    }

    private func submitChange() async {
        isSaving = true
        errorMessage = nil
        suggestedLogins = []
        defer { isSaving = false }
        do {
            let res = try await appState.client.changeLogin(trimmedLogin)
            if res.code == 3 {
                errorMessage = "Этот никнейм уже занят"
                suggestedLogins = res.suggestedLogins
                Haptics.error()
                return
            }
            Haptics.success()
            onLoginChanged(trimmedLogin)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
            Haptics.error()
        }
    }

    private func clearHistory() async {
        do {
            try await appState.client.deleteLoginHistory()
            toast = "История никнеймов очищена"
            Haptics.success()
        } catch {
            toast = error.localizedDescription
            Haptics.error()
        }
    }
}

// MARK: - 2. Blocklist Sheet («Блоклист»)

struct ProfileBlocklistSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @StateObject private var paginator = Paginator<CommentAuthor> { client, page in
        try await client.profileBlocklist(page: page)
    }

    @State private var showUserSearch = false
    @State private var pendingBlockId: Int?
    @State private var busyIds: Set<Int> = []
    @State private var toast: String?

    var body: some View {
        VStack(spacing: 0) {
            AnixSheetGrip()
            HStack {
                Text("Блоклист")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(AnixColors.textPrimary)
                Spacer()
                Button {
                    Haptics.tap()
                    showUserSearch = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                            .font(.system(size: 12, weight: .bold))
                        Text("Добавить")
                            .font(.system(size: 13.5, weight: .semibold))
                    }
                    .foregroundStyle(AnixColors.indicatorLabel)
                    .padding(.horizontal, 12)
                    .frame(height: 32)
                    .background(AnixColors.indicator.opacity(0.6), in: Capsule())
                }
                .buttonStyle(.plain)

                AnixIconButton("xmark", accessibilityLabel: "Закрыть", color: AnixColors.textSecondary) {
                    dismiss()
                }
            }
            .padding(.leading, 20)
            .padding(.trailing, 8)
            .padding(.bottom, 8)

            Rectangle().fill(AnixColors.border).frame(height: 1)

            ScrollView {
                if paginator.items.isEmpty && (paginator.isLoading || !paginator.hasLoaded) {
                    ProgressView().tint(AnixColors.indicatorLabel).frame(maxWidth: .infinity).padding(.top, 48)
                } else if paginator.items.isEmpty, let error = paginator.errorMessage {
                    EmptyStateView.error(error) {
                        Task { await paginator.refresh(client: appState.client) }
                    }
                    .padding(.top, 32)
                } else if paginator.items.isEmpty {
                    EmptyStateView(
                        systemImage: "person.slash",
                        title: "Блоклист пуст",
                        message: "Заблокированные пользователи не смогут просматривать вашу страницу и отвечать на ваши комментарии."
                    )
                    .padding(.top, 48)
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(paginator.items) { person in
                            blockRow(person)
                                .onAppear {
                                    Task { await paginator.loadMoreIfNeeded(current: person, client: appState.client) }
                                }
                        }
                        PaginationFooter(isLoading: paginator.isLoadingMore, failed: paginator.loadMoreFailed) {
                            Task { await paginator.loadMore(client: appState.client) }
                        }
                    }
                }
            }
            .refreshable {
                await paginator.refresh(client: appState.client)
            }
            .task(id: PaginatorLoadKey(paginator)) {
                await paginator.loadIfNeeded(client: appState.client)
            }
        }
        .background(AnixColors.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showUserSearch) {
            ProfileSearchSheet { profileId in
                showUserSearch = false
                pendingBlockId = profileId
            }
            .environmentObject(appState)
            .presentationDetents([.large])
            .presentationDragIndicator(.hidden)
        }
        .alert("Заблокировать пользователя?", isPresented: Binding(
            get: { pendingBlockId != nil },
            set: { if !$0 { pendingBlockId = nil } }
        )) {
            Button("Отмена", role: .cancel) { pendingBlockId = nil }
            Button("Заблокировать", role: .destructive) {
                if let id = pendingBlockId {
                    pendingBlockId = nil
                    Task { await blockUser(id: id) }
                }
            }
        } message: {
            Text("Пользователю станет недоступна ваша страница, он не сможет отвечать на ваши комментарии, а дружба будет разорвана.")
        }
        .anixToast($toast)
    }

    private func blockRow(_ person: CommentAuthor) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                AvatarView(urlString: person.avatar, size: 46)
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
                Spacer()
                Button {
                    Haptics.tap()
                    Task { await unblock(person) }
                } label: {
                    Text(busyIds.contains(person.id) ? "..." : "Разблокировать")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(AnixColors.indicatorLabel)
                        .padding(.horizontal, 12)
                        .frame(height: 32)
                        .background(AnixColors.surface, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(busyIds.contains(person.id))
            }
            .padding(.horizontal, AnixLayout.horizontalPadding)
            .padding(.vertical, 10)

            Rectangle().fill(AnixColors.border).frame(height: 1).padding(.leading, 74)
        }
    }

    private func blockUser(id: Int) async {
        do {
            try await appState.client.addToBlocklist(profileId: id)
            toast = "Пользователь добавлен в блоклист"
            Haptics.success()
            await paginator.refresh(client: appState.client)
        } catch {
            toast = error.localizedDescription
            Haptics.error()
        }
    }

    private func unblock(_ person: CommentAuthor) async {
        busyIds.insert(person.id)
        defer { busyIds.remove(person.id) }
        do {
            try await appState.client.removeFromBlocklist(profileId: person.id)
            paginator.remove(id: person.id)
            toast = "Пользователь разблокирован"
            Haptics.success()
        } catch {
            toast = error.localizedDescription
            Haptics.error()
        }
    }
}

// MARK: - 3. Muted Channels Sheet («Скрытые каналы»)

struct ProfileMutedChannelsSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @StateObject private var paginator = Paginator<FeedChannel> { client, page in
        try await client.mutedChannels(page: page)
    }
    @State private var busyIds: Set<Int> = []
    @State private var toast: String?

    var body: some View {
        VStack(spacing: 0) {
            AnixSheetGrip()
            HStack {
                Text("Скрытые каналы")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(AnixColors.textPrimary)
                Spacer()
                AnixIconButton("xmark", accessibilityLabel: "Закрыть", color: AnixColors.textSecondary) {
                    dismiss()
                }
            }
            .padding(.leading, 20)
            .padding(.trailing, 8)
            .padding(.bottom, 8)

            Rectangle().fill(AnixColors.border).frame(height: 1)

            ScrollView {
                if paginator.items.isEmpty && (paginator.isLoading || !paginator.hasLoaded) {
                    ProgressView().tint(AnixColors.indicatorLabel).frame(maxWidth: .infinity).padding(.top, 48)
                } else if paginator.items.isEmpty, let error = paginator.errorMessage {
                    EmptyStateView.error(error) {
                        Task { await paginator.refresh(client: appState.client) }
                    }
                    .padding(.top, 32)
                } else if paginator.items.isEmpty {
                    EmptyStateView(
                        systemImage: "eye",
                        title: "Нет скрытых каналов",
                        message: "Скрытые вами каналы перестают отображаться в ленте и поиске."
                    )
                    .padding(.top, 48)
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(paginator.items) { channel in
                            channelRow(channel)
                                .onAppear {
                                    Task { await paginator.loadMoreIfNeeded(current: channel, client: appState.client) }
                                }
                        }
                        PaginationFooter(isLoading: paginator.isLoadingMore, failed: paginator.loadMoreFailed) {
                            Task { await paginator.loadMore(client: appState.client) }
                        }
                    }
                }
            }
            .refreshable {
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

    private func channelRow(_ channel: FeedChannel) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                AvatarView(urlString: channel.avatar, size: 46, animationURL: channel.avatarAnimation)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(channel.title.isEmpty ? "Канал" : channel.title)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(AnixColors.textPrimary)
                            .lineLimit(1)
                        if channel.isVerified {
                            Image(systemName: "checkmark.seal.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(AnixColors.verifiedBlue)
                        }
                    }
                    Text("\(AnixFormat.compact(channel.subscriberCount)) подписч.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(AnixColors.textSecondary)
                }
                Spacer()
                Button {
                    Haptics.tap()
                    Task { await unmute(channel) }
                } label: {
                    Text(busyIds.contains(channel.id) ? "..." : "Показать")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(AnixColors.indicatorLabel)
                        .padding(.horizontal, 12)
                        .frame(height: 32)
                        .background(AnixColors.surface, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(busyIds.contains(channel.id))
            }
            .padding(.horizontal, AnixLayout.horizontalPadding)
            .padding(.vertical, 10)

            Rectangle().fill(AnixColors.border).frame(height: 1).padding(.leading, 74)
        }
    }

    private func unmute(_ channel: FeedChannel) async {
        busyIds.insert(channel.id)
        defer { busyIds.remove(channel.id) }
        do {
            try await appState.client.unmuteChannel(channelId: channel.id)
            paginator.remove(id: channel.id)
            toast = "Канал снова отображается в ленте и поиске"
            Haptics.success()
        } catch {
            toast = error.localizedDescription
            Haptics.error()
        }
    }
}

// MARK: - 4. Email Change Sheet («Email»)

struct ProfileEmailChangeSheet: View {
    let emailHint: String?
    let onEmailChanged: () -> Void

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var currentEmail = ""
    @State private var newEmail = ""
    @State private var currentPassword = ""
    @State private var verificationCode = ""
    @State private var verificationHash: String?

    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var infoMessage: String?

    private var canRequestCode: Bool {
        currentEmail.contains("@") && newEmail.contains("@") && !currentPassword.isEmpty && !isLoading
    }

    private var canVerifyCode: Bool {
        verificationCode.trimmingCharacters(in: .whitespacesAndNewlines).count >= 4 && !isLoading
    }

    var body: some View {
        VStack(spacing: 0) {
            AnixSheetGrip()
            HStack {
                Text("Изменение Email")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(AnixColors.textPrimary)
                Spacer()
                AnixIconButton("xmark", accessibilityLabel: "Закрыть", color: AnixColors.textSecondary) {
                    dismiss()
                }
            }
            .padding(.leading, 20)
            .padding(.trailing, 8)
            .padding(.bottom, 8)

            Rectangle().fill(AnixColors.border).frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let emailHint, !emailHint.isEmpty {
                        Text("Текущая почта: \(emailHint)")
                            .font(.system(size: 13))
                            .foregroundStyle(AnixColors.textSecondary)
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.system(size: 13.5))
                            .foregroundStyle(AnixColors.badgeRed)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(AnixColors.badgeRed.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    } else if let infoMessage {
                        Text(infoMessage)
                            .font(.system(size: 13.5))
                            .foregroundStyle(AnixColors.votePositive)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(AnixColors.votePositive.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    if verificationHash == nil {
                        AnixTextField(placeholder: "Текущий email", text: $currentEmail, contentType: .emailAddress, keyboard: .emailAddress)
                        AnixTextField(placeholder: "Новый email", text: $newEmail, contentType: .emailAddress, keyboard: .emailAddress)
                        AnixTextField(placeholder: "Текущий пароль", text: $currentPassword, isSecure: true, contentType: .password)

                        AnixFilledButton("Отправить код", isLoading: isLoading, isEnabled: canRequestCode) {
                            Task { await requestCode() }
                        }
                        .padding(.top, 4)
                    } else {
                        AnixTextField(placeholder: "Код из письма", text: $verificationCode, contentType: .oneTimeCode, keyboard: .numberPad)

                        AnixFilledButton("Подтвердить", isLoading: isLoading, isEnabled: canVerifyCode) {
                            Task { await verifyCode() }
                        }
                        .padding(.top, 4)

                        HStack {
                            Button("Изменить данные") {
                                verificationHash = nil
                                verificationCode = ""
                                infoMessage = nil
                                errorMessage = nil
                            }
                            Spacer()
                            Button("Отправить повторно") {
                                Task { await resendCode() }
                            }
                        }
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(AnixColors.indicatorLabel)
                        .disabled(isLoading)
                    }
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(AnixColors.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(isLoading)
    }

    private func requestCode() async {
        isLoading = true
        errorMessage = nil
        infoMessage = nil
        defer { isLoading = false }
        let oldTrim = currentEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        let newTrim = newEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let res = try await appState.client.requestEmailChange(
                currentEmail: oldTrim,
                newEmail: newTrim,
                currentPassword: currentPassword
            )
            verificationHash = res.hash
            verificationCode = ""
            infoMessage = "Код подтверждения отправлен на \(newTrim)"
            Haptics.success()
        } catch {
            errorMessage = error.localizedDescription
            Haptics.error()
        }
    }

    private func resendCode() async {
        guard let hash = verificationHash else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            _ = try await appState.client.resendEmailChangeCode(
                currentEmail: currentEmail.trimmingCharacters(in: .whitespacesAndNewlines),
                newEmail: newEmail.trimmingCharacters(in: .whitespacesAndNewlines),
                currentPassword: currentPassword,
                hash: hash
            )
            infoMessage = "Новый код отправлен на \(newEmail.trimmingCharacters(in: .whitespacesAndNewlines))"
            Haptics.success()
        } catch {
            errorMessage = error.localizedDescription
            Haptics.error()
        }
    }

    private func verifyCode() async {
        guard let hash = verificationHash else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            try await appState.client.verifyEmailChange(
                newEmail: newEmail.trimmingCharacters(in: .whitespacesAndNewlines),
                code: verificationCode.trimmingCharacters(in: .whitespacesAndNewlines),
                hash: hash
            )
            Haptics.success()
            onEmailChanged()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
            Haptics.error()
        }
    }
}

// MARK: - 5. Password Change Sheet («Пароль»)

struct ProfilePasswordChangeSheet: View {
    let onPasswordChanged: () -> Void

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var currentPassword = ""
    @State private var newPassword = ""
    @State private var repeatPassword = ""
    @State private var isLoading = false
    @State private var errorMessage: String?

    private var passwordsMismatch: Bool {
        !repeatPassword.isEmpty && newPassword != repeatPassword
    }

    private var canSubmit: Bool {
        !currentPassword.isEmpty && newPassword.count >= 6 && newPassword == repeatPassword && !isLoading
    }

    var body: some View {
        VStack(spacing: 0) {
            AnixSheetGrip()
            HStack {
                Text("Смена пароля")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(AnixColors.textPrimary)
                Spacer()
                AnixIconButton("xmark", accessibilityLabel: "Закрыть", color: AnixColors.textSecondary) {
                    dismiss()
                }
            }
            .padding(.leading, 20)
            .padding(.trailing, 8)
            .padding(.bottom, 8)

            Rectangle().fill(AnixColors.border).frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let errorMessage {
                        Text(errorMessage)
                            .font(.system(size: 13.5))
                            .foregroundStyle(AnixColors.badgeRed)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(AnixColors.badgeRed.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    AnixTextField(placeholder: "Текущий пароль", text: $currentPassword, isSecure: true, contentType: .password)
                    AnixTextField(placeholder: "Новый пароль (от 6 символов)", text: $newPassword, isSecure: true, contentType: .newPassword)
                    AnixTextField(placeholder: "Повторите новый пароль", text: $repeatPassword, isSecure: true, contentType: .newPassword, submitLabel: .done)

                    if passwordsMismatch {
                        Text("Пароли не совпадают")
                            .font(.system(size: 12.5))
                            .foregroundStyle(AnixColors.badgeRed)
                            .padding(.horizontal, 4)
                    }

                    AnixFilledButton("Сменить пароль", isLoading: isLoading, isEnabled: canSubmit) {
                        Task { await submit() }
                    }
                    .padding(.top, 4)
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(AnixColors.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(isLoading)
    }

    private func submit() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let res = try await appState.client.changePassword(
                currentPassword: currentPassword,
                newPassword: newPassword
            )
            if !res.token.isEmpty {
                await appState.updateSessionToken(res.token)
            }
            Haptics.success()
            onPasswordChanged()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
            Haptics.error()
        }
    }
}

// MARK: - 6. Account Health Sheet («Здоровье аккаунта»)

struct ProfileHealthSheet: View {
    let isProfileBanned: Bool

    enum HistoryTab: String, CaseIterable, Identifiable {
        case account = "Аккаунт"
        case content = "Контент"
        var id: String { rawValue }
    }

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var status: ProfileHealthStatusResponse?
    @State private var accountItems: [ProfileEnforcement] = []
    @State private var contentItems: [ProfileEnforcement] = []
    @State private var selectedTab: HistoryTab = .account
    @State private var isLoading = true
    @State private var errorMessage: String?

    @State private var appealTarget: ProfileEnforcement?
    @State private var appealText = ""
    @State private var isSendingAppeal = false
    @State private var toast: String?

    private var nowTimestamp: Int { Int(Date().timeIntervalSince1970) }

    private var isBannedNow: Bool {
        isProfileBanned || (status?.isBanned(now: nowTimestamp) ?? false)
    }

    private var isBlogRestrictedNow: Bool {
        guard let status else { return false }
        return status.isBlogSuspended(now: nowTimestamp) || status.isBlogMuted(now: nowTimestamp)
    }

    private var currentItems: [ProfileEnforcement] {
        selectedTab == .account ? accountItems : contentItems
    }

    var body: some View {
        VStack(spacing: 0) {
            AnixSheetGrip()
            HStack {
                Text("Здоровье аккаунта")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(AnixColors.textPrimary)
                Spacer()
                AnixIconButton("xmark", accessibilityLabel: "Закрыть", color: AnixColors.textSecondary) {
                    dismiss()
                }
            }
            .padding(.leading, 20)
            .padding(.trailing, 8)
            .padding(.bottom, 8)

            Rectangle().fill(AnixColors.border).frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if isLoading && status == nil {
                        ProgressView().tint(AnixColors.indicatorLabel).frame(maxWidth: .infinity).padding(.top, 48)
                    } else if let errorMessage, status == nil {
                        EmptyStateView.error(errorMessage) {
                            Task { await loadAll() }
                        }
                        .padding(.top, 32)
                    } else {
                        statusCard

                        VStack(alignment: .leading, spacing: 12) {
                            Text("История модерации")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(AnixColors.textPrimary)

                            Picker("История", selection: $selectedTab) {
                                ForEach(HistoryTab.allCases) { tab in
                                    Text(tab.rawValue).tag(tab)
                                }
                            }
                            .pickerStyle(.segmented)

                            if currentItems.isEmpty {
                                EmptyStateView(
                                    systemImage: "checkmark.shield",
                                    title: "Всё в порядке",
                                    message: selectedTab == .account
                                        ? "Здесь появится информация об ограничениях вашего аккаунта в случае нарушения правил."
                                        : "Здесь появится история изменений или удалений ваших записей, комментариев и коллекций, если они нарушат правила."
                                )
                                .padding(.vertical, 16)
                            } else {
                                LazyVStack(spacing: 10) {
                                    ForEach(currentItems) { item in
                                        enforcementCard(item)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(AnixLayout.horizontalPadding)
                .padding(.bottom, 28)
            }
            .refreshable {
                await loadAll()
            }
        }
        .background(AnixColors.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .task {
            await loadAll()
        }
        .sheet(item: $appealTarget) { item in
            VStack(spacing: 0) {
                AnixSheetGrip()
                HStack {
                    Text("Подать апелляцию")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(AnixColors.textPrimary)
                    Spacer()
                    AnixIconButton("xmark", accessibilityLabel: "Закрыть", color: AnixColors.textSecondary) {
                        appealTarget = nil
                    }
                }
                .padding(.leading, 20)
                .padding(.trailing, 8)
                .padding(.bottom, 8)

                VStack(alignment: .leading, spacing: 12) {
                    Text(item.typeTitle)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(AnixColors.textSecondaryLight)
                    TextField(
                        "",
                        text: $appealText,
                        prompt: Text("Опишите, почему вы не согласны с решением...").foregroundColor(AnixColors.textTertiary),
                        axis: .vertical
                    )
                    .font(.system(size: 15))
                    .foregroundStyle(AnixColors.textPrimary)
                    .lineLimit(4...8)
                    .padding(14)
                    .background(AnixColors.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(AnixColors.border, lineWidth: 1))

                    AnixFilledButton(
                        "Отправить апелляцию",
                        isLoading: isSendingAppeal,
                        isEnabled: !appealText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isSendingAppeal
                    ) {
                        Task { await sendAppeal(for: item) }
                    }
                    Spacer()
                }
                .padding(20)
            }
            .background(AnixColors.background.ignoresSafeArea())
            .preferredColorScheme(.dark)
            .presentationDetents([.medium])
            .presentationDragIndicator(.hidden)
        }
        .anixToast($toast)
    }

    private var statusCard: some View {
        let accentColor: Color = isBannedNow
            ? AnixColors.badgeRed
            : (isBlogRestrictedNow ? AnixColors.favoriteGold : AnixColors.votePositive)
        let iconName: String = isBannedNow
            ? "xmark.shield.fill"
            : (isBlogRestrictedNow ? "exclamationmark.shield.fill" : "checkmark.shield.fill")
        let titleText: String = isBannedNow
            ? "Аккаунт заблокирован"
            : (isBlogRestrictedNow ? "Есть ограничения" : "Всё в порядке")
        let subtitleText: String = {
            if isBannedNow {
                if let exp = status?.lastBanExpires, exp > nowTimestamp {
                    return "Блокировка действует до \(ProfileDateText.formatWithTime(exp))"
                }
                return "На аккаунте действуют ограничения"
            }
            if isBlogRestrictedNow {
                return "Для вашего блога сейчас действуют ограничения"
            }
            if (status?.banCount ?? 0) == 0 {
                return "Банов не было — так держать"
            }
            return "Сейчас ограничений нет"
        }()

        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: iconName)
                    .font(.system(size: 32))
                    .foregroundStyle(accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(titleText)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(AnixColors.textPrimary)
                    Text(subtitleText)
                        .font(.system(size: 13))
                        .foregroundStyle(AnixColors.textSecondary)
                }
                Spacer()
            }

            if let status {
                if status.isBlogSuspended(now: nowTimestamp) {
                    restrictionPill("Публикации в блоге запрещены · до \(ProfileDateText.format(status.blogSuspensionExpires))")
                }
                if status.isBlogMuted(now: nowTimestamp) {
                    restrictionPill("Блог скрыт из общей ленты · до \(ProfileDateText.format(status.blogMuteExpires))")
                }

                Rectangle().fill(AnixColors.border).frame(height: 1)

                HStack(spacing: 10) {
                    metricBox(title: "Всего банов", value: "\(status.banCount)")
                    metricBox(title: "За 3 месяца", value: "\(status.banFor3MonthCount)")
                    metricBox(
                        title: "Последний бан",
                        value: status.lastBanTimestamp > 0 ? ProfileDateText.format(status.lastBanTimestamp, format: "d MMM yy") : "—"
                    )
                }
            }
        }
        .padding(16)
        .background(AnixColors.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(accentColor.opacity(0.32), lineWidth: 1)
        )
    }

    private func restrictionPill(_ text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11.5))
            Text(text)
                .font(.system(size: 12.5, weight: .medium))
        }
        .foregroundStyle(AnixColors.favoriteGold)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(AnixColors.favoriteGold.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func metricBox(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value)
                .font(.system(size: 16, weight: .bold).monospacedDigit())
                .foregroundStyle(AnixColors.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(title)
                .font(.system(size: 11.5))
                .foregroundStyle(AnixColors.textSecondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func enforcementCard(_ item: ProfileEnforcement) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(item.typeTitle)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(AnixColors.textPrimary)
                Spacer()
                Text(item.isRevoked ? "Отменено" : "Действует")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(item.isRevoked ? AnixColors.votePositive : AnixColors.badgeRed)
                    .padding(.horizontal, 8)
                    .frame(height: 22)
                    .background(
                        (item.isRevoked ? AnixColors.votePositive : AnixColors.badgeRed).opacity(0.14),
                        in: Capsule()
                    )
            }

            Text(ProfileDateText.formatWithTime(item.creationTimestamp))
                .font(.system(size: 12))
                .foregroundStyle(AnixColors.textTertiary)

            if let reason = item.reason {
                Text("Причина: \(reason)")
                    .font(.system(size: 13.5))
                    .foregroundStyle(AnixColors.textBody)
            }

            if let statusLabel = item.appealStatusLabel {
                Text(statusLabel)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(AnixColors.indicatorLabel)
            }

            if let msg = item.appealProcessMessage {
                Text("Ответ модерации: \(msg)")
                    .font(.system(size: 13))
                    .foregroundStyle(AnixColors.textSecondary)
            }

            if item.canAppeal {
                Button {
                    Haptics.tap()
                    appealText = ""
                    appealTarget = item
                } label: {
                    Text("Подать апелляцию")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(AnixColors.indicatorLabel)
                        .padding(.horizontal, 14)
                        .frame(height: 34)
                        .background(AnixColors.indicator.opacity(0.55), in: Capsule())
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AnixColors.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(AnixColors.border, lineWidth: 1))
    }

    private func loadAll() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        // No `async let` in SwiftUI view structs: the Swift runtime aborts with «freed pointer
        // was not the last allocation» (crash report, 19.12). Plain tasks don't use that allocator.
        let client = appState.client
        let statusTask = Task { try await client.profileHealthStatus() }
        let accTask = Task { try? await client.profileAccountEnforcements(page: 0) }
        let contentTask = Task { try? await client.profileContentEnforcements(page: 0) }
        do {
            status = try await statusTask.value
            accountItems = (await accTask.value)?.items ?? []
            contentItems = (await contentTask.value)?.items ?? []
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func sendAppeal(for item: ProfileEnforcement) async {
        let trimmed = appealText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isSendingAppeal = true
        defer { isSendingAppeal = false }
        do {
            try await appState.client.appealEnforcement(id: item.id, message: trimmed)
            appealTarget = nil
            toast = "Апелляция отправлена"
            Haptics.success()
            await loadAll()
        } catch {
            toast = error.localizedDescription
            Haptics.error()
        }
    }
}
