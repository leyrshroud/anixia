import SwiftUI
import AnixCore

/// Loads and edits `/profile/preference/notification/*`. Switches flip optimistically
/// and roll back if the server refuses.
@MainActor
final class NotificationSettingsStore: ObservableObject {
    @Published private(set) var preferences: NotificationPreferences?
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var busyToggles: Set<NotificationToggle> = []

    func load(client: AnixClient, force: Bool = false) async {
        guard force || preferences == nil, !isLoading else { return }
        isLoading = true
        errorMessage = nil
        do {
            preferences = try await client.notificationPreferences()
        } catch {
            if preferences == nil { errorMessage = error.localizedDescription }
        }
        isLoading = false
    }

    func binding(_ toggle: NotificationToggle, client: AnixClient, onError: @escaping (String) -> Void) -> Binding<Bool> {
        Binding(
            get: { self.preferences?.isOn(toggle) ?? false },
            set: { newValue in
                Task { await self.set(toggle, to: newValue, client: client, onError: onError) }
            }
        )
    }

    private func set(_ toggle: NotificationToggle, to value: Bool, client: AnixClient, onError: (String) -> Void) async {
        guard var prefs = preferences, prefs.isOn(toggle) != value, !busyToggles.contains(toggle) else { return }
        busyToggles.insert(toggle)
        prefs.set(toggle, value)
        preferences = prefs
        do {
            try await client.toggleNotificationPreference(toggle)
            Haptics.selection()
        } catch {
            preferences?.set(toggle, !value)
            Haptics.error()
            onError(error.localizedDescription)
        }
        busyToggles.remove(toggle)
    }

    func setListStatus(_ status: NotificationListStatus, enabled: Bool, client: AnixClient) async throws {
        guard var prefs = preferences else { return }
        let previous = prefs.listStatuses
        var next = Set(previous)
        if enabled { next.insert(status) } else { next.remove(status) }
        prefs.listStatuses = NotificationListStatus.allCases.filter { next.contains($0) }
        preferences = prefs
        do {
            try await client.updateNotificationListStatuses(prefs.listStatuses)
        } catch {
            preferences?.listStatuses = previous
            throw error
        }
    }

    func removeVoiceovers(at offsets: IndexSet, client: AnixClient) async throws {
        guard var prefs = preferences else { return }
        let previous = prefs.voiceovers
        prefs.voiceovers.remove(atOffsets: offsets)
        preferences = prefs
        do {
            try await client.updateNotificationVoiceovers(ids: prefs.voiceovers.map(\.id))
        } catch {
            preferences?.voiceovers = previous
            throw error
        }
    }
}

// MARK: - Main page

struct NotificationSettingsView: View {
    @EnvironmentObject private var appState: AppState
    @StateObject private var store = NotificationSettingsStore()
    @State private var toast: String?

    var body: some View {
        SettingsScreen(title: "Уведомления") {
            if !appState.isAuthenticated {
                placeholder(
                    icon: "bell.slash.fill",
                    title: "Нужен аккаунт",
                    message: "Войдите, чтобы настроить уведомления."
                )
            } else if let prefs = store.preferences {
                content(prefs)
            } else if let error = store.errorMessage {
                placeholder(icon: "exclamationmark.triangle.fill", title: "Не удалось загрузить", message: error)
                Button {
                    Task { await store.load(client: appState.client, force: true) }
                } label: {
                    Text("Повторить")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(AnixColors.background)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(SettingsStyle.accent, in: RoundedRectangle(cornerRadius: SettingsStyle.cardRadius, style: .continuous))
                }
                .buttonStyle(.plain)
            } else {
                ProgressView()
                    .tint(SettingsStyle.accent)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 60)
            }
        }
        .refreshable {
            await store.load(client: appState.client, force: true)
        }
        .task(id: appState.isAuthenticated) {
            guard appState.isAuthenticated else { return }
            await store.load(client: appState.client)
        }
        .anixToast($toast)
    }

    private func toggle(_ kind: NotificationToggle) -> Binding<Bool> {
        store.binding(kind, client: appState.client) { message in toast = message }
    }

    private func placeholder(icon: String, title: String, message: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 30, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(AnixColors.indicatorLabel)
                .frame(width: 64, height: 64)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(SettingsStyle.iconGradient))
            Text(title)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(AnixColors.textPrimary)
            Text(message)
                .font(.system(size: 15))
                .foregroundStyle(AnixColors.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(24)
        .background(SettingsStyle.card, in: RoundedRectangle(cornerRadius: SettingsStyle.cardRadius, style: .continuous))
    }

    @ViewBuilder
    private func content(_ prefs: NotificationPreferences) -> some View {
        SettingsGroup(
            header: "Серии"
        ) {
            SettingsToggleRow(icon: "play.square.stack.fill", title: "Новые серии", isOn: toggle(.episode))
            if prefs.isEpisodeEnabled {
                SettingsDivider()
                SettingsNavigationRow(
                    icon: "list.bullet",
                    title: "Из списков",
                    value: Self.listsSummary(prefs.listStatuses)
                ) {
                    NotificationListsPage(store: store)
                }
                SettingsDivider()
                SettingsNavigationRow(
                    icon: "waveform",
                    title: "От озвучек",
                    value: prefs.voiceovers.isEmpty ? "Все" : "\(prefs.voiceovers.count)"
                ) {
                    NotificationVoiceoversPage(store: store)
                }
                SettingsDivider()
                SettingsToggleRow(
                    icon: "1.circle.fill",
                    title: "Одно уведомление на серию",
                    subtitle: "Без повторов от других озвучек",
                    isOn: toggle(.firstEpisode)
                )
                SettingsDivider()
                SettingsToggleRow(
                    icon: "slider.horizontal.3",
                    title: "Настройки по релизам",
                    isOn: toggle(.selectedReleases)
                )
                if prefs.isSelectedReleasesEnabled {
                    SettingsDivider()
                    SettingsNavigationRow(icon: "rectangle.stack.fill", title: "Релизы с настройками") {
                        NotificationReleasesPage()
                    }
                }
            }
        }

        SettingsGroup(header: "Новое") {
            SettingsToggleRow(
                icon: "sparkles",
                title: "Продолжения и связанные",
                isOn: toggle(.relatedRelease)
            )
            SettingsDivider()
            SettingsToggleRow(
                icon: "newspaper.fill",
                title: "Записи в каналах",
                isOn: toggle(.article)
            )
        }

        SettingsGroup(header: "Комментарии") {
            SettingsToggleRow(icon: "arrowshape.turn.up.left.fill", title: "Ответы мне", isOn: toggle(.comment))
            SettingsDivider()
            SettingsToggleRow(icon: "square.grid.2x2.fill", title: "К моим коллекциям", isOn: toggle(.myCollectionComment))
            SettingsDivider()
            SettingsToggleRow(icon: "text.bubble.fill", title: "К моим записям", isOn: toggle(.myArticleComment))
        }

        SettingsGroup(
            header: "Жалобы"
        ) {
            SettingsToggleRow(
                icon: "flag.fill",
                title: "Решения по жалобам",
                isOn: toggle(.reportProcess)
            )
        }
    }

    static func listsSummary(_ statuses: [NotificationListStatus]) -> String {
        switch statuses.count {
        case 0: return "Нет"
        case NotificationListStatus.allCases.count: return "Все"
        case 1: return statuses[0].title
        default: return "\(statuses.count)"
        }
    }
}

// MARK: - Lists

private struct NotificationListsPage: View {
    @ObservedObject var store: NotificationSettingsStore
    @EnvironmentObject private var appState: AppState
    @State private var toast: String?

    private func icon(for status: NotificationListStatus) -> String {
        switch status {
        case .favorite: return "star.fill"
        case .watching: return "eye.fill"
        case .plans: return "calendar"
        case .completed: return "checkmark.circle.fill"
        case .holdOn: return "pause.circle.fill"
        case .dropped: return "xmark.circle.fill"
        }
    }

    var body: some View {
        SettingsScreen(title: "Из списков") {
            SettingsGroup {
                ForEach(Array(NotificationListStatus.allCases.enumerated()), id: \.element.id) { index, status in
                    let isOn = store.preferences?.listStatuses.contains(status) ?? false
                    if index > 0 { SettingsDivider() }
                    SettingsButtonRow(
                        icon: icon(for: status),
                        title: status.title,
                        accessory: isOn ? .checkmark : .none
                    ) {
                        Task {
                            do {
                                try await store.setListStatus(status, enabled: !isOn, client: appState.client)
                                Haptics.selection()
                            } catch {
                                Haptics.error()
                                toast = error.localizedDescription
                            }
                        }
                    }
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
        }
        .anixToast($toast)
    }
}

// MARK: - Voiceovers

private struct NotificationVoiceoversPage: View {
    @ObservedObject var store: NotificationSettingsStore
    @EnvironmentObject private var appState: AppState
    @State private var toast: String?

    private var voiceovers: [Voiceover] { store.preferences?.voiceovers ?? [] }

    var body: some View {
        SettingsScreen(title: "От озвучек") {
            if voiceovers.isEmpty {
                SettingsGroup {
                    SettingsRowContent(
                        icon: "waveform",
                        title: "Все озвучки",
                        subtitle: "Уведомления от любой озвучки"
                    )
                }
            } else {
                SettingsGroup(footer: "Если убрать все, уведомления будут от любой озвучки.") {
                    ForEach(Array(voiceovers.enumerated()), id: \.element.id) { index, voiceover in
                        if index > 0 { SettingsDivider() }
                        HStack(spacing: 12) {
                            if !voiceover.icon.isEmpty {
                                AsyncPosterImage(urlString: voiceover.icon, showsPlaceholderIcon: false)
                                    .frame(width: 32, height: 32)
                                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                            } else {
                                SettingsIcon(systemName: voiceover.isSub ? "captions.bubble.fill" : "waveform")
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(voiceover.name)
                                    .font(.system(size: 17))
                                    .foregroundStyle(AnixColors.textPrimary)
                                if !voiceover.workers.isEmpty {
                                    Text(voiceover.workers)
                                        .font(.system(size: 13.5))
                                        .foregroundStyle(AnixColors.textSecondary)
                                        .lineLimit(1)
                                }
                            }
                            Spacer(minLength: 8)
                            Button {
                                remove(voiceover)
                            } label: {
                                Image(systemName: "minus.circle.fill")
                                    .font(.system(size: 22))
                                    .symbolRenderingMode(.palette)
                                    .foregroundStyle(.white, SettingsStyle.destructive)
                                    .frame(width: 40, height: 40)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Убрать \(voiceover.name)")
                        }
                        .padding(.leading, 16)
                        .padding(.trailing, 8)
                        .frame(minHeight: SettingsStyle.rowMinHeight)
                    }
                }
            }
        }
        .anixToast($toast)
    }

    private func remove(_ voiceover: Voiceover) {
        guard let index = voiceovers.firstIndex(where: { $0.id == voiceover.id }) else { return }
        Haptics.tap()
        Task {
            do {
                try await store.removeVoiceovers(at: IndexSet(integer: index), client: appState.client)
                Haptics.success()
            } catch {
                Haptics.error()
                toast = error.localizedDescription
            }
        }
    }
}

// MARK: - Per-release setups

private struct NotificationReleasesPage: View {
    @EnvironmentObject private var appState: AppState
    @StateObject private var paginator = Paginator<Release> { client, page in
        try await client.notificationPreferenceReleases(page: page)
    }

    var body: some View {
        VStack(spacing: 0) {
            AnixNavHeader(title: "Релизы с настройками")
            ScrollView {
                PaginatedReleaseGrid(
                    paginator: paginator,
                    emptyIcon: "bell.badge",
                    emptyTitle: "Пока нет релизов",
                    emptyMessage: "Здесь появятся релизы, для которых вы выбрали отдельные озвучки."
                )
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .refreshable { await paginator.refresh(client: appState.client) }
        }
        .task { await paginator.loadIfNeeded(client: appState.client) }
    }
}
