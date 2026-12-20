import SwiftUI
import UIKit
import AnixCore

/// «Главная» — official Home screen: shared header, floating tabs bar with a leading
/// filter button, customizable «Моя вкладка» (`custom_tab_info.xml`), and a 3-column `ReleasePosterCard` grid.
struct CatalogView: View {
    let reselectSignal: Int

    @EnvironmentObject private var appState: AppState
    @Environment(\.anixNavigator) private var navigator
    @Environment(\.openURL) private var openURL
    @StateObject private var viewModel = CatalogViewModel()
    @ObservedObject private var remoteConfig = RemoteConfig.shared
    @AppStorage("anix.home.selectedTab") private var storedTab: String = HomeTabPreset.anime.rawValue
    @State private var showCustomTabSheet = false
    @State private var showBrowseFilterSheet = false
    @State private var reselectTrigger = 0
    @State private var toast: String?
    @State private var bulletinInfo: String?

    private let scrollTopID = "home-top"

    private var selectedTab: HomeTabPreset {
        HomeTabPreset(rawValue: storedTab) ?? .anime
    }

    private var tabBinding: Binding<HomeTabPreset> {
        Binding(
            get: { selectedTab },
            set: { storedTab = $0.rawValue }
        )
    }

    private var isMyTabUnconfigured: Bool {
        selectedTab == .myTab && !appState.isCustomMyTabConfigured
    }

    var body: some View {
        VStack(spacing: 0) {
            MainHeaderBar(onLogoTap: { reselectTrigger += 1 })

            FloatingTabsBar(
                items: HomeTabPreset.allCases,
                selection: tabBinding,
                snowCovered: remoteConfig.snowfall,
                title: { $0 == .myTab ? appState.resolvedMyTabTitle : $0.title }
            ) {
                Button {
                    Haptics.tap()
                    if selectedTab == .myTab {
                        showCustomTabSheet = true
                    } else {
                        showBrowseFilterSheet = true
                    }
                } label: {
                    FloatingTabsLeadingIcon(
                        systemName: "slider.horizontal.3",
                        isHighlighted: appState.isCustomMyTabConfigured
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(selectedTab == .myTab ? "Настроить «Мою вкладку»" : "Фильтр каталога")
            }
            .padding(.bottom, 10)

            if isMyTabUnconfigured {
                myTabOnboarding
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 0) {
                            Color.clear.frame(height: 4).id(scrollTopID)

                            if let bulletin = remoteConfig.activeBulletin {
                                BulletinCard(
                                    bulletin: bulletin,
                                    onAction: { perform($0, from: bulletin) },
                                    onDismiss: { dismiss(bulletin) }
                                )
                                .id(bulletin.id)
                                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                                .padding(.top, -4)
                                .padding(.bottom, 4)
                            }

                            if selectedTab == .myTab {
                                myTabConfiguredBar
                                    .padding(.bottom, 12)

                                let myPaginator = viewModel.paginator(for: .myTab)
                                if myPaginator.hasLoaded && !myPaginator.isLoading && myPaginator.items.isEmpty && myPaginator.errorMessage == nil {
                                    EmptyStateView(
                                        systemImage: "slider.horizontal.3",
                                        title: "Пусто",
                                        message: "По выбранным параметрам ничего не нашлось. Попробуйте смягчить фильтр.",
                                        actionTitle: "Настроить",
                                        action: { showCustomTabSheet = true }
                                    )
                                    .padding(.top, 24)
                                } else {
                                    PaginatedReleaseGrid(
                                        paginator: myPaginator,
                                        emptyIcon: "sparkles.tv",
                                        emptyTitle: "Ничего не найдено",
                                        emptyMessage: "Попробуйте изменить фильтр «\(appState.resolvedMyTabTitle)»"
                                    )
                                    .id(selectedTab)
                                }
                            } else {
                                PaginatedReleaseGrid(
                                    paginator: viewModel.paginator(for: selectedTab),
                                    emptyIcon: "sparkles.tv",
                                    emptyTitle: "Ничего не найдено"
                                )
                                .id(selectedTab)
                            }

                            DockBottomSpacer()
                        }
                    }
                    .scrollIndicators(.hidden)
                    .refreshable {
                        await viewModel.paginator(for: selectedTab).refresh(client: appState.client)
                    }
                    .onChange(of: selectedTab) { _ in
                        proxy.scrollTo(scrollTopID, anchor: .top)
                    }
                    .onChange(of: reselectSignal) { _ in
                        withAnimation(.easeInOut(duration: 0.3)) {
                            proxy.scrollTo(scrollTopID, anchor: .top)
                        }
                    }
                    .onChange(of: reselectTrigger) { _ in
                        withAnimation(.easeInOut(duration: 0.3)) {
                            proxy.scrollTo(scrollTopID, anchor: .top)
                        }
                    }
                }
            }
        }
        .onAppear {
            if appState.isCustomMyTabConfigured {
                viewModel.applyMyTabFilter(appState.customMyTabFilter)
            }
        }
        .task {
            await remoteConfig.pollBulletins(client: appState.client)
        }
        .alert(
            "Информация",
            isPresented: Binding(get: { bulletinInfo != nil }, set: { if !$0 { bulletinInfo = nil } }),
            presenting: bulletinInfo
        ) { _ in
            Button("Закрыть", role: .cancel) {}
        } message: { text in
            Text(text)
        }
        .onChange(of: appState.customMyTabFilter) { newValue in
            if appState.isCustomMyTabConfigured {
                viewModel.applyMyTabFilter(newValue)
            }
        }
        .sheet(isPresented: $showCustomTabSheet) {
            FiltersSheetView(
                title: appState.resolvedMyTabTitle,
                initial: appState.isCustomMyTabConfigured ? appState.customMyTabFilter : FilterRequest(sort: .popularDesc),
                applyTitle: "Сохранить",
                isCustomTabMode: true,
                initialTabTitle: appState.customMyTabTitle,
                onSaveTabTitle: { newTitle in
                    appState.customMyTabTitle = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                },
                onApply: { filter in
                    appState.updateCustomMyTabFilter(filter, title: appState.customMyTabTitle)
                    viewModel.applyMyTabFilter(filter)
                    storedTab = HomeTabPreset.myTab.rawValue
                    toast = "Параметры применены к «\(appState.resolvedMyTabTitle)»"
                }
            )
            .environmentObject(appState)
        }
        .sheet(isPresented: $showBrowseFilterSheet) {
            FiltersSheetView(
                title: "Фильтр",
                initial: selectedTab.defaultFilter,
                applyTitle: "Показать",
                onApplyToMyTab: { filter in
                    appState.updateCustomMyTabFilter(filter)
                    viewModel.applyMyTabFilter(filter)
                    storedTab = HomeTabPreset.myTab.rawValue
                    toast = "Параметры применены к «\(appState.resolvedMyTabTitle)»"
                },
                onApply: { filter in
                    navigator.push(.filtered(FilteredListRoute(title: "Фильтр", filter: filter)))
                }
            )
            .environmentObject(appState)
        }
        .anixToast($toast, bottomPadding: appState.dockContentInset + 12)
    }

    // MARK: - Announcements (`BulletinsUiController`)

    private func dismiss(_ bulletin: Bulletin) {
        withAnimation(.easeInOut(duration: 0.25)) {
            remoteConfig.dismiss(bulletin)
        }
    }

    /// Card or button tap, the same eight action types as Anixart.
    private func perform(_ action: Bulletin.Action, from bulletin: Bulletin) {
        let value = action.value.trimmingCharacters(in: .whitespacesAndNewlines)
        switch action.type {
        case 1:
            if !value.isEmpty { bulletinInfo = value }
        case 2:
            if !value.isEmpty { toast = value }
        case 3:
            if let id = Int(value) { navigator.push(.release(id)) }
        case 4:
            if let id = Int(value) { navigator.push(.collection(id)) }
        case 5:
            openLink(value)
        case 6:
            dismiss(bulletin)
        case 7:
            changeAppIcon(value)
        default:
            break
        }
    }

    /// Anixart links open inside the app, everything else in the browser.
    private func openLink(_ value: String) {
        guard let url = URL(string: value) ?? value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed).flatMap(URL.init(string:)) else {
            return
        }
        if let route = Self.inAppRoute(for: url) {
            navigator.push(route)
        } else {
            openURL(url)
        }
    }

    /// `anixart://release/1`, `https://anixart.tv/release/1`, `…/collection/5` and the like.
    static func inAppRoute(for url: URL) -> AppRoute? {
        let scheme = url.scheme?.lowercased() ?? ""
        var parts = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }.map { $0.lowercased() }
        if scheme == "anixart" {
            if let host = url.host?.lowercased(), !host.isEmpty { parts.insert(host, at: 0) }
        } else {
            guard scheme == "http" || scheme == "https",
                  let host = url.host?.lowercased(), host.contains("anixart") else { return nil }
        }
        guard parts.count >= 2, let id = Int(parts[1]) else { return nil }
        switch parts[0] {
        case "release": return .release(id)
        case "collection": return .collection(id)
        case "profile": return .profile(id)
        default: return nil
        }
    }

    /// `anixart://app-icon?name=…`: switches to the named icon, if this build has it.
    private func changeAppIcon(_ name: String) {
        let key = name.lowercased()
        guard let choice = AppIconChoice.allCases.first(where: {
            $0.rawValue.lowercased() == key || $0.title.lowercased() == key
                || ($0.alternateName?.lowercased() ?? "") == key
        }) else {
            toast = "Такой иконки в приложении нет"
            return
        }
        guard UIApplication.shared.supportsAlternateIcons else {
            toast = "Смена иконки недоступна на этом устройстве"
            return
        }
        guard UIApplication.shared.alternateIconName != choice.alternateName else {
            toast = "Эта иконка уже стоит"
            return
        }
        UIApplication.shared.setAlternateIconName(choice.alternateName) { error in
            Task { @MainActor in
                toast = error == nil ? "Иконка «\(choice.title)» установлена" : "Не удалось сменить иконку"
            }
        }
    }

    // MARK: - «Это ваша вкладка» Onboarding (`custom_tab_info.xml`)

    private var myTabOnboarding: some View {
        VStack(spacing: 0) {
            Spacer()

            // Original `custom_tab_info.xml`: looping Lottie `raw/sticker_6`, 220dp tall.
            AnixLottieView(name: "my-tab-sticker")
                .frame(width: 236, height: 220)
                .accessibilityHidden(true)
                .padding(.bottom, 8)

            Text("Это ваша вкладка")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(AnixColors.textPrimary)
                .multilineTextAlignment(.center)

            Text("Настройте её под себя и укажите,\nчто хотели бы здесь видеть")
                .font(.system(size: 15))
                .foregroundStyle(AnixColors.textSecondary)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .padding(.top, 8)
                .padding(.bottom, 22)

            Button {
                Haptics.tap()
                showCustomTabSheet = true
            } label: {
                Text("Настроить")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(AnixColors.watchButtonFg)
                    .frame(width: 190, height: 46)
                    .background(AnixColors.watchButtonBg, in: Capsule())
            }
            .buttonStyle(.plain)

            Spacer()
            DockBottomSpacer()
        }
        .padding(.horizontal, 32)
    }

    // MARK: - Configured «Моя вкладка» Active Filter Summary Bar

    private var myTabConfiguredBar: some View {
        let chips = activeFilterChips(for: appState.customMyTabFilter)
        return HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(chips, id: \.self) { label in
                        Text(label)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(AnixColors.textSecondaryLight)
                            .lineLimit(1)
                            .padding(.horizontal, 11)
                            .frame(height: 30)
                            .background(AnixColors.surface, in: Capsule())
                            .overlay(Capsule().strokeBorder(AnixColors.border, lineWidth: 1))
                    }
                }
                .padding(.leading, AnixLayout.horizontalPadding)
                .padding(.trailing, 4)
            }

            Menu {
                Button {
                    Haptics.tap()
                    showCustomTabSheet = true
                } label: {
                    Label("Изменить фильтр", systemImage: "slider.horizontal.3")
                }
                Button(role: .destructive) {
                    Haptics.selection()
                    appState.resetCustomMyTab()
                    viewModel.clearMyTab()
                    toast = "Вкладка сброшена"
                } label: {
                    Label("Сбросить вкладку", systemImage: "arrow.counterclockwise")
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 12, weight: .semibold))
                    Text("Настроить")
                        .font(.system(size: 12.5, weight: .semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(AnixColors.indicatorLabel)
                .padding(.horizontal, 12)
                .frame(height: 30)
                .background(AnixColors.indicator, in: Capsule())
            }
            .padding(.trailing, AnixLayout.horizontalPadding)
        }
    }

    private func activeFilterChips(for filter: FilterRequest) -> [String] {
        var result: [String] = []
        result.append(filter.sort.title)

        if let catId = filter.categoryId, let kind = ReleaseCategoryKind(rawValue: catId) {
            result.append(kind.title)
        }
        if let statusId = filter.statusId, let status = ReleaseStatusKind(rawValue: statusId) {
            result.append(status.title)
        }
        if let seasonRaw = filter.season, let season = AnimeSeason(rawValue: seasonRaw) {
            result.append(season.title)
        }
        if let start = filter.startYear, let end = filter.endYear {
            result.append(start == end ? "\(start)" : "\(start)–\(end)")
        } else if let start = filter.startYear {
            result.append("с \(start)")
        } else if let end = filter.endYear {
            result.append("по \(end)")
        }
        if let from = filter.episodesFrom, let to = filter.episodesTo {
            result.append("\(from)–\(to) эп")
        } else if let from = filter.episodesFrom {
            result.append("от \(from) эп")
        } else if let to = filter.episodesTo {
            result.append("до \(to) эп")
        }
        if let country = filter.country, !country.isEmpty {
            result.append(country)
        }
        if let studio = filter.studio, !studio.isEmpty {
            result.append(studio)
        }
        for ratingRaw in filter.ageRatings {
            if let rating = AgeRating(rawValue: ratingRaw) {
                result.append(rating.title)
            }
        }
        let genrePrefix = filter.genresMode == .exclude ? "− " : "+ "
        for genre in filter.genres {
            result.append(genrePrefix + genre)
        }
        for exclusion in filter.profileListExclusions {
            if let list = BookmarkType(rawValue: exclusion) {
                result.append("без «\(list.title)»")
            }
        }
        return result
    }
}
