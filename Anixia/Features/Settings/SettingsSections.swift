import SwiftUI
import WebKit
import AnixCore

extension AppState {
    /// Two-way binding to one field of `AppSettings`, persisted on every change.
    func settingBinding<Value>(_ keyPath: WritableKeyPath<AppSettings, Value>) -> Binding<Value> {
        Binding(
            get: { self.settings[keyPath: keyPath] },
            set: { newValue in self.updateSettings { $0[keyPath: keyPath] = newValue } }
        )
    }
}

// MARK: - Воспроизведение

struct PlaybackSettingsView: View {
    @EnvironmentObject private var appState: AppState
    @State private var showResetSelections = false
    @State private var toast: String?

    private var player: PlayerSettings { appState.settings.player }

    var body: some View {
        SettingsScreen(title: "Воспроизведение") {
            SettingsGroup(
                header: "Качество"
            ) {
                SettingsChoiceLink(
                    icon: "sparkles.tv.fill",
                    title: "Приоритет качества",
                    choices: PreferredQuality.allCases.map {
                        SettingsChoice(value: $0, title: $0.title, subtitle: $0.subtitle)
                    },
                    selection: player.preferredQuality,
                    footer: "Если такого качества нет, включится ближайшее меньшее.",
                    onSelect: { quality in appState.updateSettings { $0.player.preferredQuality = quality } }
                )
                SettingsDivider()
                SettingsToggleRow(
                    icon: "wand.and.stars",
                    title: "Улучшение",
                    subtitle: VideoEnhancer.isSupported
                        ? "Делает картинку чётче, но быстрее расходует заряд"
                        : "Устройство не поддерживает улучшение видео",
                    isOn: appState.settingBinding(\.player.videoEnhancement)
                )
                .disabled(!VideoEnhancer.isSupported)
                .opacity(VideoEnhancer.isSupported ? 1 : 0.5)
            }

            SettingsGroup(header: "Плеер") {
                SettingsToggleRow(
                    icon: "forward.end.fill",
                    title: "Автовоспроизведение",
                    isOn: appState.settingBinding(\.player.autoPlayNext)
                )
                SettingsDivider()
                SettingsToggleRow(
                    icon: "forward.fill",
                    title: "Пропускать опенинг",
                    isOn: appState.settingBinding(\.player.autoSkipOpening)
                )
                SettingsDivider()
                SettingsToggleRow(
                    icon: "forward.frame.fill",
                    title: "Пропускать эндинг",
                    isOn: appState.settingBinding(\.player.autoSkipEnding)
                )
                SettingsDivider()
                SettingsToggleRow(
                    icon: "rectangle.landscape.rotate",
                    title: "Сразу горизонтально",
                    isOn: appState.settingBinding(\.player.startInLandscape)
                )
            }

            SettingsGroup(
                header: "Перемотка"
            ) {
                SettingsMenuRow(
                    icon: "goforward.plus",
                    title: "Опенинг и эндинг",
                    options: PlayerSettings.rewindPresets.map {
                        SettingsOption(value: $0, title: Self.rewindTitle($0))
                    },
                    selection: appState.settingBinding(\.player.rewindSeconds)
                )
                SettingsDivider()
                SettingsMenuRow(
                    icon: "goforward.10",
                    title: "Шаг перемотки",
                    options: [5, 10, 15, 30].map { SettingsOption(value: $0, title: "\($0) с") },
                    selection: appState.settingBinding(\.player.skipForwardSeconds)
                )
            }

            SettingsGroup(header: "Источники") {
                SettingsToggleRow(
                    icon: "bookmark.fill",
                    title: "Продолжать с прошлого",
                    subtitle: "Озвучка и источник для каждого релиза",
                    isOn: appState.settingBinding(\.player.rememberSelection)
                )
                SettingsDivider()
                SettingsButtonRow(
                    icon: "arrow.counterclockwise",
                    title: "Забыть выбранные озвучки",
                    value: appState.savedSelectionsCount > 0 ? "\(appState.savedSelectionsCount)" : nil
                ) {
                    showResetSelections = true
                }
                .disabled(appState.savedSelectionsCount == 0)
                .opacity(appState.savedSelectionsCount == 0 ? 0.5 : 1)
            }
        }
        .confirmationDialog(
            "Забыть озвучки и источники для всех релизов?",
            isPresented: $showResetSelections,
            titleVisibility: .visible
        ) {
            Button("Забыть", role: .destructive) {
                appState.clearSavedSelections()
                Haptics.success()
                toast = "Выбор озвучек сброшен"
            }
            Button("Отмена", role: .cancel) {}
        }
        .anixToast($toast)
    }

    static func rewindTitle(_ seconds: Int) -> String {
        if seconds == PlayerSettings.automaticRewind { return "Авто" }
        guard seconds > 0 else { return "Выключена" }
        let minutes = seconds / 60
        let rest = seconds % 60
        if minutes == 0 { return "\(rest) с" }
        return rest == 0 ? "\(minutes):00" : String(format: "%d:%02d", minutes, rest)
    }
}

// MARK: - Внешний вид

struct AppearanceSettingsView: View {
    @EnvironmentObject private var appState: AppState

    /// «Скрывать виджеты каналов» lives in the account (`profile/preference/my`).
    @State private var widgetsHidden: Bool?
    @State private var isSavingWidgets = false
    @State private var toast: String?

    private var homeOptions: [SettingsOption<String>] {
        [SettingsOption(value: "", title: "Последняя")]
            + HomeTabPreset.allCases.map { tab in
                SettingsOption(value: tab.rawValue, title: tab == .myTab ? appState.resolvedMyTabTitle : tab.title)
            }
    }

    private var bookmarkOptions: [SettingsOption<String>] {
        [SettingsOption(value: "", title: "Последняя")]
            + BookmarkTab.allCases.map { SettingsOption(value: $0.rawValue, title: $0.title) }
    }

    private var homeTab: Binding<String> {
        Binding(
            get: { appState.settings.appearance.homeDefaultTab ?? "" },
            set: { value in appState.updateSettings { $0.appearance.homeDefaultTab = value.isEmpty ? nil : value } }
        )
    }

    private var bookmarksTab: Binding<String> {
        Binding(
            get: { appState.settings.appearance.bookmarksDefaultTab ?? "" },
            set: { value in appState.updateSettings { $0.appearance.bookmarksDefaultTab = value.isEmpty ? nil : value } }
        )
    }

    var body: some View {
        SettingsScreen(title: "Внешний вид") {
            SettingsGroup(header: "Иконка приложения") {
                AppIconPicker { message in toast = message }
            }

            SettingsGroup(
                header: "Вид отображения релизов"
            ) {
                ReleaseViewTypePicker(selection: appState.settingBinding(\.appearance.releaseViewType))
            }

            SettingsGroup(
                header: "Вкладка при запуске"
            ) {
                SettingsMenuRow(icon: "house.fill", title: "Главная", options: homeOptions, selection: homeTab)
                SettingsDivider()
                SettingsMenuRow(icon: "bookmark.fill", title: "Закладки", options: bookmarkOptions, selection: bookmarksTab)
            }

            SettingsGroup(
                header: "Интерфейс"
            ) {
                SettingsToggleRow(
                    icon: "magnifyingglass",
                    title: "Поиск в шапке",
                    subtitle: "Профиль переезжает в нижнее меню",
                    isOn: Binding(
                        get: { appState.settings.appearance.searchInHeader },
                        set: { value in
                            withAnimation(.easeOut(duration: 0.2)) {
                                appState.updateSettings { $0.appearance.searchInHeader = value }
                            }
                        }
                    )
                )
                SettingsDivider()
                SettingsToggleRow(
                    icon: "play.circle.fill",
                    title: "Продолжить просмотр",
                    isOn: appState.settingBinding(\.appearance.showContinueWatching)
                )
                SettingsDivider()
                SettingsToggleRow(
                    icon: "dock.rectangle",
                    title: "Компактное меню",
                    isOn: appState.settingBinding(\.appearance.compactDock)
                )
            }

            SettingsGroup(
                header: "Каналы",
                footer: appState.isAuthenticated ? nil : "Доступно после входа в аккаунт."
            ) {
                SettingsToggleRow(
                    icon: "rectangle.stack.badge.minus",
                    title: "Скрывать виджеты каналов",
                    subtitle: "На странице выбора серии",
                    isOn: widgetsBinding
                )
                .disabled(!appState.isAuthenticated || widgetsHidden == nil || isSavingWidgets)
                .opacity(appState.isAuthenticated && widgetsHidden != nil ? 1 : 0.5)
            }

            SettingsGroup(
                header: "Профиль"
            ) {
                SettingsMenuRow(
                    icon: "clock.fill",
                    title: "Время просмотра",
                    options: WatchTimeFormat.allCases.map { SettingsOption(value: $0, title: $0.title) },
                    selection: appState.settingBinding(\.appearance.watchTimeFormat)
                )
            }
        }
        .task(id: appState.isAuthenticated) { await loadWidgetsPreference() }
        .anixToast($toast)
    }

    private var widgetsBinding: Binding<Bool> {
        Binding(
            get: { widgetsHidden ?? false },
            set: { newValue in Task { await saveWidgetsHidden(newValue) } }
        )
    }

    private func loadWidgetsPreference() async {
        guard appState.isAuthenticated else {
            widgetsHidden = nil
            return
        }
        if let prefs = try? await appState.client.myProfilePreferences() {
            widgetsHidden = prefs.episodeChannelWidgetsHidden
        }
    }

    private func saveWidgetsHidden(_ hidden: Bool) async {
        let previous = widgetsHidden
        widgetsHidden = hidden
        isSavingWidgets = true
        defer { isSavingWidgets = false }
        do {
            try await appState.client.setEpisodeChannelWidgetsHidden(hidden)
            Haptics.success()
        } catch {
            widgetsHidden = previous
            Haptics.error()
            toast = error.localizedDescription
        }
    }
}

// MARK: - Данные и память

struct DataSettingsView: View {
    @EnvironmentObject private var appState: AppState

    @AppStorage(AppState.imageCacheLimitKey) private var imageCacheLimitMB = AppState.defaultImageCacheLimitMB
    @State private var diskUsage = URLCache.shared.currentDiskUsage
    @State private var showExport = false
    @State private var showClearProgress = false
    @State private var toast: String?

    private static let cacheLimits = [100, 250, 500, 1024]

    private var cacheLimit: Binding<Int> {
        Binding(
            get: { imageCacheLimitMB },
            set: { value in
                imageCacheLimitMB = value
                URLCache.shared.diskCapacity = value * 1024 * 1024
                refreshUsage()
            }
        )
    }

    var body: some View {
        SettingsScreen(title: "Данные и память") {
            SettingsGroup(header: "Закладки") {
                SettingsButtonRow(
                    icon: "square.and.arrow.up.fill",
                    title: "Экспорт закладок",
                    accessory: .chevron
                ) {
                    if appState.isAuthenticated {
                        showExport = true
                    } else {
                        appState.showAuthSheet = true
                    }
                }
            }

            SettingsGroup(
                header: "Кэш изображений"
            ) {
                storageMeter
                SettingsDivider(inset: 16)
                SettingsMenuRow(
                    icon: "photo.stack.fill",
                    title: "Размер кэша",
                    options: Self.cacheLimits.map {
                        SettingsOption(value: $0, title: $0 >= 1024 ? "\($0 / 1024) ГБ" : "\($0) МБ")
                    },
                    selection: cacheLimit
                )
                SettingsDivider()
                SettingsButtonRow(icon: "trash.fill", title: "Очистить кэш", isDestructive: true) {
                    URLCache.shared.removeAllCachedResponses()
                    ImageCache.shared.removeAll()
                    Haptics.success()
                    refreshUsage()
                    toast = "Кэш очищен"
                }
            }

            SettingsGroup(
                header: "На этом устройстве",
                footer: "История просмотра в аккаунте при этом не меняется."
            ) {
                SettingsButtonRow(
                    icon: "clock.arrow.circlepath",
                    title: "Очистить прогресс просмотра",
                    value: "\(appState.watchProgress.count)"
                ) {
                    showClearProgress = true
                }
                .disabled(appState.watchProgress.isEmpty)
                .opacity(appState.watchProgress.isEmpty ? 0.5 : 1)
                SettingsDivider()
                SettingsButtonRow(
                    icon: "magnifyingglass",
                    title: "Очистить историю поиска",
                    value: "\(appState.settings.searchHistory.count)"
                ) {
                    appState.clearSearchHistory()
                    Haptics.success()
                    toast = "История поиска очищена"
                }
                .disabled(appState.settings.searchHistory.isEmpty)
                .opacity(appState.settings.searchHistory.isEmpty ? 0.5 : 1)
            }
        }
        .onAppear(perform: refreshUsage)
        .sheet(isPresented: $showExport) {
            BookmarkExportSheet()
                .environmentObject(appState)
        }
        .confirmationDialog(
            "Очистить прогресс просмотра на этом устройстве?",
            isPresented: $showClearProgress,
            titleVisibility: .visible
        ) {
            Button("Очистить", role: .destructive) {
                appState.clearWatchProgress()
                Haptics.success()
                toast = "Прогресс просмотра очищен"
            }
            Button("Отмена", role: .cancel) {}
        }
        .anixToast($toast)
    }

    /// iOS-like storage bar: how much of the cache limit is in use.
    private var storageMeter: some View {
        let limit = max(imageCacheLimitMB, 1) * 1024 * 1024
        let fraction = min(Double(diskUsage) / Double(limit), 1)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(Self.bytes(diskUsage))
                    .font(.system(size: 22, weight: .bold).monospacedDigit())
                    .foregroundStyle(AnixColors.textPrimary)
                Text("из \(Self.bytes(limit))")
                    .font(.system(size: 15))
                    .foregroundStyle(AnixColors.textSecondary)
                Spacer()
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.08))
                    Capsule()
                        .fill(LinearGradient(
                            colors: [Color(hex: "#B9A8F0"), AnixColors.indicatorLabel],
                            startPoint: .leading,
                            endPoint: .trailing
                        ))
                        .frame(width: max(proxy.size.width * fraction, fraction > 0 ? 8 : 0))
                }
            }
            .frame(height: 8)
        }
        .padding(16)
        .accessibilityElement(children: .combine)
    }

    private func refreshUsage() {
        diskUsage = URLCache.shared.currentDiskUsage
    }

    static func bytes(_ count: Int) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: Int64(count))
    }
}

// MARK: - Экспорт закладок

struct BookmarkExportSheet: View {
    @EnvironmentObject private var appState: AppState

    @State private var selected: Set<BookmarkType> = Set(BookmarkType.allCases)
    @State private var isExporting = false
    @State private var exportedFile: URL?
    @State private var exportedCount = 0
    @State private var errorMessage: String?

    var body: some View {
        SettingsScreen(title: "Экспорт закладок", leadingIcon: "xmark") {
            SettingsGroup(
                header: "Списки"
            ) {
                ForEach(Array(BookmarkType.allCases.enumerated()), id: \.element.id) { index, type in
                    if index > 0 { SettingsDivider() }
                    SettingsButtonRow(
                        icon: type.systemImage,
                        iconColor: type.tileIconColor,
                        title: type.title,
                        accessory: selected.contains(type) ? .checkmark : .none
                    ) {
                        if selected.contains(type) {
                            selected.remove(type)
                        } else {
                            selected.insert(type)
                        }
                        exportedFile = nil
                    }
                }
            }

            if let exportedFile {
                ShareLink(item: exportedFile) {
                    primaryLabel("Поделиться файлом · \(exportedCount)", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    Task { await export() }
                } label: {
                    primaryLabel(isExporting ? nil : "Экспортировать", systemImage: nil)
                }
                .buttonStyle(.plain)
                .disabled(selected.isEmpty || isExporting)
                .opacity(selected.isEmpty ? 0.5 : 1)
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.system(size: 13.5))
                    .foregroundStyle(SettingsStyle.destructive)
                    .padding(.horizontal, 16)
            }
        }
        .presentationDetents([.large])
        .preferredColorScheme(.dark)
    }

    private func primaryLabel(_ title: String?, systemImage: String?) -> some View {
        HStack(spacing: 8) {
            if let title {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 16, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: 17, weight: .semibold))
            } else {
                ProgressView().tint(AnixColors.background)
            }
        }
        .foregroundStyle(AnixColors.background)
        .frame(maxWidth: .infinity, minHeight: 54)
        .background(SettingsStyle.accent, in: RoundedRectangle(cornerRadius: SettingsStyle.cardRadius, style: .continuous))
        .contentShape(Rectangle())
    }

    private func export() async {
        isExporting = true
        errorMessage = nil
        defer { isExporting = false }
        let lists = BookmarkType.allCases.filter { selected.contains($0) }
        do {
            let releases = try await appState.client.exportBookmarks(lists: lists)
            let url = try Self.writeFile(releases: releases, lists: lists)
            exportedCount = releases.count
            exportedFile = url
            Haptics.success()
        } catch {
            errorMessage = error.localizedDescription
            Haptics.error()
        }
    }

    private static func writeFile(releases: [Release], lists: [BookmarkType]) throws -> URL {
        let iso = ISO8601DateFormatter()
        let listTitle: (Int) -> String = { BookmarkType(rawValue: $0)?.title ?? "" }
        let payload: [String: Any] = [
            "app": "Anixia",
            "exported_at": iso.string(from: Date()),
            "lists": lists.map(\.title),
            "releases": releases.map { release in
                [
                    "id": release.id,
                    "title_ru": release.titleRu,
                    "title_original": release.titleOriginal,
                    "year": release.year,
                    "episodes_released": release.episodesReleased,
                    "episodes_total": release.episodesTotal ?? 0,
                    "list": listTitle(release.profileListStatus),
                    "favorite": release.isFavorite,
                ] as [String: Any]
            },
        ]
        let data = try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys])
        let day = DateFormatter()
        day.dateFormat = "yyyy-MM-dd"
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("anixart-bookmarks-\(day.string(from: Date())).json")
        try data.write(to: url, options: .atomic)
        return url
    }
}

// MARK: - Дополнительно

struct AdvancedSettingsView: View {
    @EnvironmentObject private var appState: AppState

    @AppStorage(AppPreferenceKeys.economyMode) private var economyMode = false
    @ObservedObject private var connection = AlternativeConnection.shared
    @State private var customURL = ""
    @State private var showMirrorAlert = false
    @State private var isClearingWeb = false
    @State private var toast: String?

    private var isCustomMirror: Bool {
        !AppSettings.apiMirrorPresets.contains(appState.settings.apiBaseURL)
    }

    var body: some View {
        SettingsScreen(title: "Дополнительно") {
            SettingsGroup(footer: "Анимированные аватарки и обложки будут статичными.") {
                SettingsToggleRow(
                    icon: "leaf.fill",
                    title: "Экономия ресурсов",
                    isOn: $economyMode
                )
            }

            SettingsGroup(footer: "Если вы в России, выбирайте «Автоматически» или «Всегда отключено». Режим «Всегда включено» может нарушить работу приложения.") {
                SettingsChoiceLink(
                    icon: "point.3.connected.trianglepath.dotted",
                    title: "Альтернативное соединение",
                    choices: alternativeConnectionChoices,
                    selection: connection.mode
                ) { mode in
                    connection.setMode(mode)
                    ImageCache.shared.removeAll()
                }
            }

            SettingsGroup(
                header: "Сервер",
                footer: "Если Anixart не грузится, смените сервер."
            ) {
                ForEach(Array(AppSettings.apiMirrorPresets.enumerated()), id: \.element) { index, mirror in
                    if index > 0 { SettingsDivider() }
                    SettingsButtonRow(
                        icon: index == 0 ? "server.rack" : "arrow.triangle.branch",
                        title: mirror.replacingOccurrences(of: "https://", with: ""),
                        subtitle: index == 0 ? "Основной" : "Резервный",
                        accessory: appState.settings.apiBaseURL == mirror ? .checkmark : .none
                    ) {
                        appState.updateSettings { $0.apiBaseURL = mirror }
                        toast = "Сервер изменён"
                    }
                }
                SettingsDivider()
                SettingsButtonRow(
                    icon: "link",
                    title: "Свой адрес",
                    subtitle: isCustomMirror ? appState.settings.apiBaseURL.replacingOccurrences(of: "https://", with: "") : nil,
                    accessory: isCustomMirror ? .checkmark : .chevron
                ) {
                    customURL = appState.settings.apiBaseURL
                    showMirrorAlert = true
                }
            }

            SettingsGroup(footer: "Помогает, если видео или страница перестали открываться.") {
                SettingsButtonRow(
                    icon: "globe",
                    title: isClearingWeb ? "Очистка…" : "Очистить веб-кэш",
                    isDestructive: true
                ) {
                    Task { await clearWebCache() }
                }
                .disabled(isClearingWeb)
            }

            CrashReportSettingsView()
        }
        .alert("Свой адрес API", isPresented: $showMirrorAlert) {
            TextField("https://api-s.anixsekai.com", text: $customURL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
            Button("Отмена", role: .cancel) {}
            Button("Сохранить") {
                let trimmed = customURL.trimmingCharacters(in: .whitespacesAndNewlines)
                if let url = URL(string: trimmed), url.host != nil, trimmed.hasPrefix("http") {
                    appState.updateSettings { $0.apiBaseURL = trimmed }
                    toast = "Адрес API обновлён"
                } else {
                    toast = "Некорректный адрес"
                }
            }
        } message: {
            Text("Например, адрес зеркала из официального канала Anixart.")
        }
        .anixToast($toast)
    }

    /// «Автоматически» tells whether the mirrors are in use right now.
    private var alternativeConnectionChoices: [SettingsChoice<AlternativeConnectionMode>] {
        let autoState = connection.mode == .auto
            ? (connection.isActive ? "Сейчас включено" : "Сейчас отключено")
            : nil
        return [
            SettingsChoice(value: .auto, title: "Автоматически", subtitle: autoState),
            SettingsChoice(value: .on, title: "Всегда включено"),
            SettingsChoice(value: .off, title: "Всегда отключено"),
        ]
    }

    private func clearWebCache() async {
        isClearingWeb = true
        let store = WKWebsiteDataStore.default()
        await store.removeData(
            ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
            modifiedSince: .distantPast
        )
        isClearingWeb = false
        Haptics.success()
        toast = "Веб-кэш очищен"
    }
}
