import SwiftUI
import UIKit
import AnixCore

/// Phone shell: four independent `NavigationStack`s kept alive in a
/// `ZStack`, a floating capsule dock + separate Search FAB that hides on pushed screens,
/// and every global sheet / full-screen cover.
struct RootTabView: View {
    @EnvironmentObject private var appState: AppState
    @ObservedObject private var bellNotifier = BellNotifier.shared

    @State private var homePath = NavigationPath()
    @State private var discoverPath = NavigationPath()
    @State private var bookmarksPath = NavigationPath()
    @State private var feedPath = NavigationPath()

    /// Scroll-to-top / reset signal for root screens when the active tab is re-tapped.
    @State private var reselectSignal: [RootTab: Int] = [:]

    private var currentDepth: Int {
        switch appState.selectedTab {
        case .home: return homePath.count
        case .discover: return discoverPath.count
        case .bookmarks: return bookmarksPath.count
        case .feed: return feedPath.count
        }
    }

    private var isDockVisible: Bool { currentDepth == 0 }

    /// A root-level sheet is up: the player / auth sheet must then be hosted by that sheet.
    private var isRootSheetPresented: Bool {
        appState.showSearchModal
            || appState.showNotificationsSheet
            || appState.showSettingsSheet
            || appState.showProfileSheet
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            AnixColors.background.ignoresSafeArea()

            tabLayer(.home) {
                AnixNavigationStack(path: $homePath) {
                    CatalogView(reselectSignal: reselectSignal[.home, default: 0])
                }
            }
            tabLayer(.discover) {
                AnixNavigationStack(path: $discoverPath) {
                    OverviewView(reselectSignal: reselectSignal[.discover, default: 0])
                }
            }
            tabLayer(.bookmarks) {
                AnixNavigationStack(path: $bookmarksPath) {
                    ListsView(reselectSignal: reselectSignal[.bookmarks, default: 0])
                }
            }
            tabLayer(.feed) {
                AnixNavigationStack(path: $feedPath) {
                    FeedView(reselectSignal: reselectSignal[.feed, default: 0])
                }
            }

            if isDockVisible {
                VStack(spacing: 10) {
                    if let progress = appState.continueWatchingCardProgress {
                        ContinueWatchingCard(
                            progress: progress,
                            onOpenRelease: { appState.deepLinkReleaseId = progress.releaseId },
                            onRestricted: { release in
                                if release.watchAccess == .officialOnly {
                                    push(.platforms(StreamingPlatformsRoute(release: release)))
                                } else {
                                    push(.release(release.id))
                                }
                            }
                        )
                        .padding(.horizontal, 14)
                        .frame(maxWidth: AnixLayout.floatingMaxWidth)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }

                    AnixFloatingDock(
                        selection: $appState.selectedTab,
                        isCompact: appState.settings.appearance.compactDock,
                        showsProfile: appState.settings.appearance.searchInHeader,
                        avatarURL: appState.currentProfile?.avatar ?? "",
                        onReselect: { tab in reselect(tab) },
                        onSearch: { appState.showSearchModal = true },
                        onProfile: { appState.showProfileSheet = true }
                    )
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .zIndex(10)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: isDockVisible)
        .animation(.easeOut(duration: 0.25), value: appState.continueWatchingCardProgress?.releaseId)
        .onAppear {
            configureSystemBars()
            consumeDeepLink(appState.deepLinkReleaseId)
            openNotification(bellNotifier.openedTarget)
        }
        .onChange(of: bellNotifier.openedTarget) { target in
            openNotification(target)
        }
        .task {
            // `config/toggles` once per launch: winter look switch and the first announcements.
            await RemoteConfig.shared.refreshToggles(client: appState.client)
        }
        .task {
            // `config/urls`: whether this network should load pictures through mirrors.
            await AlternativeConnection.shared.refresh(client: appState.client)
        }
        .onChange(of: appState.deepLinkReleaseId) { newValue in
            consumeDeepLink(newValue)
        }
        .onChange(of: appState.selectedTab) { tab in
            CrashReporter.breadcrumb("Вкладка: \(tab)")
        }
        .onChange(of: appState.showProfileSheet) { shown in
            if shown { CrashReporter.breadcrumb("Открыт профиль") }
        }
        .onChange(of: appState.showSettingsSheet) { shown in
            if shown { CrashReporter.breadcrumb("Открыты настройки") }
        }
        .onChange(of: appState.isAuthenticated) { _ in
            Task {
                await appState.refreshNotificationCount()
                await bellNotifier.appBecameActive()
            }
        }
        // Global sheets
        .sheet(isPresented: $appState.showSearchModal) {
            AnixSheetStack { SearchView() }
                .environmentObject(appState)
        }
        .sheet(isPresented: $appState.showNotificationsSheet) {
            AnixSheetStack { NotificationsView() }
                .environmentObject(appState)
        }
        .sheet(isPresented: $appState.showSettingsSheet) {
            AnixSheetStack { SettingsView() }
                .environmentObject(appState)
        }
        .sheet(isPresented: $appState.showProfileSheet) {
            AnixSheetStack { ProfileView(profileId: nil) }
                .environmentObject(appState)
        }
        .sheet(isPresented: authBinding) {
            AuthView()
                .environmentObject(appState)
        }
        .fullScreenCover(item: playerBinding) { context in
            PlayerView(context: context, appState: appState)
                .environmentObject(appState)
        }
    }

    // MARK: - Bindings gated by root sheets

    private var playerBinding: Binding<PlayerLaunchContext?> {
        Binding(
            get: { isRootSheetPresented ? nil : appState.activePlayerSession },
            set: { appState.activePlayerSession = $0 }
        )
    }

    private var authBinding: Binding<Bool> {
        Binding(
            get: { !isRootSheetPresented && appState.showAuthSheet },
            set: { appState.showAuthSheet = $0 }
        )
    }

    // MARK: - Tabs

    /// Keeps every tab alive (scroll position, loaded pages) and only shows the selected one.
    private func tabLayer<Content: View>(_ tab: RootTab, @ViewBuilder content: () -> Content) -> some View {
        let isActive = appState.selectedTab == tab
        return content()
            .environment(\.anixTabIsActive, isActive)
            .opacity(isActive ? 1 : 0)
            .allowsHitTesting(isActive)
            .accessibilityHidden(!isActive)
            .zIndex(isActive ? 1 : 0)
    }

    private func reselect(_ tab: RootTab) {
        Haptics.selection()
        reselectSignal[tab, default: 0] += 1
    }

    private func consumeDeepLink(_ id: Int?) {
        guard let id else { return }
        push(.release(id))
        appState.deepLinkReleaseId = nil
    }

    private func push(_ route: AppRoute) {
        switch appState.selectedTab {
        case .home: homePath.append(route)
        case .discover: discoverPath.append(route)
        case .bookmarks: bookmarksPath.append(route)
        case .feed: feedPath.append(route)
        }
    }

    /// A tap in Notification Center: the release opens over everything else, the rest leads to the bell.
    private func openNotification(_ target: BellNotifier.Target?) {
        guard let target else { return }
        bellNotifier.openedTarget = nil
        let isPlaying = appState.activePlayerSession != nil
        if target == .bell, appState.showNotificationsSheet, !isPlaying { return }
        let wasCovered = isRootSheetPresented || isPlaying
        // Otherwise the player would stay on top; it remembers where it stopped.
        appState.activePlayerSession = nil
        appState.showSearchModal = false
        appState.showNotificationsSheet = false
        appState.showSettingsSheet = false
        appState.showProfileSheet = false
        switch target {
        case .release(let id):
            appState.deepLinkReleaseId = id
        case .bell:
            Task {
                // One sheet has to be gone before the next can appear.
                if wasCovered { try? await Task.sleep(nanoseconds: 600_000_000) }
                appState.showNotificationsSheet = true
            }
        }
    }

    /// Native bars are hidden everywhere; keep their appearance dark anyway so
    /// system-presented UI (share sheet, pickers) matches.
    private func configureSystemBars() {
        let nav = UINavigationBarAppearance()
        nav.configureWithOpaqueBackground()
        nav.backgroundColor = UIColor(AnixColors.background)
        nav.shadowColor = .clear
        nav.titleTextAttributes = [.foregroundColor: UIColor.white]
        nav.largeTitleTextAttributes = [.foregroundColor: UIColor.white]
        UINavigationBar.appearance().standardAppearance = nav
        UINavigationBar.appearance().compactAppearance = nav
        UINavigationBar.appearance().scrollEdgeAppearance = nav
    }
}
