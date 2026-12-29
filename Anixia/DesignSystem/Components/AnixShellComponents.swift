import SwiftUI
import UIKit
import AnixCore

// MARK: - Navigation routes

enum EpisodesEntryStep: Hashable {
    case voiceovers
    case episodes
}

/// Hands the release screen's live episode pipeline over to `EpisodesView`
/// (identity-based so the pushed page shares the same view model).
struct EpisodesRouteContext: Hashable {
    let viewModel: ReleaseDetailViewModel
    var initialStep: EpisodesEntryStep = .voiceovers

    static func == (lhs: EpisodesRouteContext, rhs: EpisodesRouteContext) -> Bool {
        lhs.viewModel === rhs.viewModel && lhs.initialStep == rhs.initialStep
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(ObjectIdentifier(viewModel))
        hasher.combine(initialStep)
    }
}

struct CommentsRouteContext: Hashable {
    let releaseId: Int
    let releaseTitle: String
    var focusComposer: Bool = false
}

struct RepliesRouteContext: Hashable {
    let parent: ReleaseComment
    let releaseId: Int
}

/// Ad-hoc filtered catalog page («Топ», «Фильтр» from Discover).
struct FilteredListRoute: Hashable {
    let id = UUID()
    let title: String
    let filter: FilterRequest

    static func == (lhs: FilteredListRoute, rhs: FilteredListRoute) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

/// Strongly typed navigation for every `NavigationStack` in the app.
enum AppRoute: Hashable {
    case release(Int)
    case episodes(EpisodesRouteContext)
    case platforms(StreamingPlatformsRoute)
    case comments(CommentsRouteContext)
    case replies(RepliesRouteContext)
    case collection(Int)
    case collectionsHub
    case filtered(FilteredListRoute)
    case discoverList(DiscoverListKind)
    case franchise(FranchiseRoute)
    case schedule
    case profile(Int)
    case profileLists(ProfileListsRoute)
    case article(FeedArticle)
}

/// Resolves an `AppRoute` into its screen.
struct AnixRouteDestination: View {
    let route: AppRoute

    var body: some View {
        switch route {
        case .release(let id):
            ReleaseDetailView(releaseId: id)
                .anixScreen()
        case .episodes(let context):
            EpisodesView(viewModel: context.viewModel, initialStep: context.initialStep)
                .anixScreen()
        case .platforms(let route):
            StreamingPlatformsView(route: route)
                .anixScreen()
        case .comments(let context):
            CommentsView(context: context)
                .anixScreen()
        case .replies(let context):
            RepliesView(context: context)
                .anixScreen()
        case .collection(let id):
            CollectionDetailView(collectionId: id)
                .anixScreen()
        case .collectionsHub:
            CollectionsHubView()
                .anixScreen()
        case .filtered(let route):
            FilteredReleasesView(route: route)
                .anixScreen()
        case .discoverList(let kind):
            DiscoverListView(kind: kind)
                .anixScreen()
        case .franchise(let route):
            FranchiseView(route: route)
                .anixScreen()
        case .schedule:
            ScheduleView()
                .anixScreen()
        case .profile(let id):
            ProfileView(profileId: id)
                .anixScreen()
        case .profileLists(let route):
            ProfileListsView(route: route)
                .anixScreen()
        case .article(let article):
            FeedArticleView(article: article)
                .anixScreen()
        }
    }
}

// MARK: - Programmatic navigation

/// Lets any screen push a route onto the `NavigationStack` that hosts it.
struct AnixNavigator {
    var push: (AppRoute) -> Void = { _ in }
    var popToRoot: () -> Void = {}
}

private struct AnixNavigatorKey: EnvironmentKey {
    static var defaultValue: AnixNavigator { AnixNavigator() }
}

extension EnvironmentValues {
    var anixNavigator: AnixNavigator {
        get { self[AnixNavigatorKey.self] }
        set { self[AnixNavigatorKey.self] = newValue }
    }
}

/// `NavigationStack` bound to an external path with every `AppRoute` registered
/// and an `AnixNavigator` injected for programmatic pushes.
struct AnixNavigationStack<Root: View>: View {
    @Binding var path: NavigationPath
    private let root: Root

    init(path: Binding<NavigationPath>, @ViewBuilder root: () -> Root) {
        self._path = path
        self.root = root()
    }

    var body: some View {
        let binding = $path
        NavigationStack(path: $path) {
            root
                .anixScreen()
                .navigationDestination(for: AppRoute.self) { route in
                    AnixRouteDestination(route: route)
                }
        }
        .environment(\.anixNavigator, AnixNavigator(
            push: { route in binding.wrappedValue.append(route) },
            popToRoot: { binding.wrappedValue = NavigationPath() }
        ))
    }
}

/// Root of every modal sheet (Search, Notifications, Settings, Profile): its own
/// navigation path plus local hosts for the player and auth sheet, because a sheet
/// cannot present on top of itself from the root view.
struct AnixSheetStack<Root: View>: View {
    @EnvironmentObject private var appState: AppState
    @State private var path = NavigationPath()
    private let root: Root

    init(@ViewBuilder root: () -> Root) {
        self.root = root()
    }

    var body: some View {
        AnixNavigationStack(path: $path) {
            root
        }
        .fullScreenCover(item: $appState.activePlayerSession) { context in
            PlayerView(context: context, appState: appState)
                .environmentObject(appState)
        }
        .sheet(isPresented: $appState.showAuthSheet) {
            AuthView()
                .environmentObject(appState)
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - Screen chrome

extension View {
    /// Paints `#121212`, hides the native navigation bar (screens draw their own headers)
    /// and keeps the native edge swipe-back gesture alive.
    func anixScreen() -> some View {
        modifier(AnixScreenModifier())
    }
}

private struct AnixScreenModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(AnixColors.background.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .background(SwipeBackEnabler().frame(width: 0, height: 0))
    }
}

/// Re-enables `interactivePopGestureRecognizer` when the navigation bar is hidden.
struct SwipeBackEnabler: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> SwipeBackEnablerController {
        SwipeBackEnablerController()
    }

    func updateUIViewController(_ uiViewController: SwipeBackEnablerController, context: Context) {
        uiViewController.attach()
    }
}

final class SwipeBackEnablerController: UIViewController {
    override func loadView() {
        let view = UIView(frame: .zero)
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        self.view = view
    }

    override func didMove(toParent parent: UIViewController?) {
        super.didMove(toParent: parent)
        attach()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        attach()
    }

    func attach() {
        guard let gesture = navigationController?.interactivePopGestureRecognizer else { return }
        gesture.delegate = SwipeBackGestureDelegate.shared
        gesture.isEnabled = true
    }
}

final class SwipeBackGestureDelegate: NSObject, UIGestureRecognizerDelegate {
    static let shared = SwipeBackGestureDelegate()

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        var responder: UIResponder? = gestureRecognizer.view
        while let current = responder, !(current is UINavigationController) {
            responder = current.next
        }
        guard let navigation = responder as? UINavigationController else { return false }
        return navigation.viewControllers.count > 1
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        false
    }
}

// MARK: - Floating dock

/// Floating `56pt` capsule dock with the 4 root tabs and a separate trailing search or profile button.
/// The active tab expands into a `#494458` pill with icon + label; inactive tabs are icon-only.
struct AnixFloatingDock: View {
    @Binding var selection: RootTab
    /// «Компактный вид меню»: the active tab shows only its icon.
    var isCompact: Bool = false
    /// The trailing button shows the avatar and opens the profile instead of search.
    var showsProfile: Bool = false
    var avatarURL: String = ""
    var onReselect: (RootTab) -> Void
    var onSearch: () -> Void
    var onProfile: () -> Void = {}

    @Namespace private var pillNamespace

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 0) {
                ForEach(RootTab.allCases) { tab in
                    item(tab)
                }
            }
            .padding(4)
            .frame(height: 56)
            .anixFloatingSurface(Capsule())

            Button {
                Haptics.tap()
                if showsProfile { onProfile() } else { onSearch() }
            } label: {
                Group {
                    if showsProfile {
                        // Just the avatar, without a glass circle behind it.
                        AvatarView(urlString: avatarURL, size: 44)
                            .shadow(color: .black.opacity(0.35), radius: 8, y: 3)
                    } else {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 20, weight: .medium))
                            .foregroundStyle(AnixColors.textBody)
                            .frame(width: 56, height: 56)
                            .anixFloatingSurface(Circle())
                    }
                }
                .frame(width: 56, height: 56)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(showsProfile ? "Профиль" : "Поиск")
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
    }

    private func item(_ tab: RootTab) -> some View {
        let isSelected = tab == selection
        return Button {
            if isSelected {
                onReselect(tab)
            } else {
                Haptics.selection()
                withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) {
                    selection = tab
                }
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: isSelected ? tab.selectedSystemImage : tab.systemImage)
                    .font(.system(size: 19, weight: .medium))
                if isSelected && !isCompact {
                    Text(tab.title)
                        .font(.system(size: 14, weight: .medium))
                        .lineLimit(1)
                        .fixedSize()
                        .transition(.opacity.combined(with: .scale(scale: 0.85, anchor: .leading)))
                }
            }
            .foregroundStyle(isSelected ? AnixColors.indicatorLabel : AnixColors.inactive)
            .padding(.horizontal, isSelected ? (isCompact ? 18 : 16) : 0)
            .frame(minWidth: 52)
            .frame(height: 48)
            .background {
                if isSelected {
                    Capsule()
                        .fill(AnixColors.indicator)
                        .matchedGeometryEffect(id: "dock-pill", in: pillNamespace)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tab.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Shared top header

struct MainHeaderBar: View {
    var onLogoTap: (() -> Void)? = nil

    @EnvironmentObject private var appState: AppState
    @ObservedObject private var remoteConfig = RemoteConfig.shared

    private var searchInHeader: Bool { appState.settings.appearance.searchInHeader }

    var body: some View {
        HStack(spacing: 4) {
            Button {
                Haptics.tap()
                onLogoTap?()
            } label: {
                AnixartLogoView(size: 32)
                    .frame(width: 40, height: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Anixart")

            if searchInHeader {
                HeaderSearchField {
                    appState.showSearchModal = true
                }
                .padding(.horizontal, 6)
                .transition(.opacity)
            } else {
                Spacer(minLength: 0)
            }

            headerIcon("gearshape", label: "Настройки") {
                appState.showSettingsSheet = true
            }

            Button {
                Haptics.tap()
                appState.showNotificationsSheet = true
            } label: {
                Image(systemName: "bell")
                    .font(.system(size: 20, weight: .regular))
                    .foregroundStyle(AnixColors.textBody)
                    .frame(width: 40, height: 40)
                    .overlay(alignment: .topTrailing) {
                        if appState.unreadNotificationsCount > 0 {
                            CountBadge(count: appState.unreadNotificationsCount)
                                .offset(x: 2, y: 2)
                        }
                    }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Уведомления")

            if !searchInHeader {
                Button {
                    Haptics.tap()
                    appState.showProfileSheet = true
                } label: {
                    AvatarView(urlString: appState.currentProfile?.avatar ?? "", size: 32)
                        .frame(width: 40, height: 40)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Профиль")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 52)
        .background {
            // Winter look: snow falls behind the header, up under the status bar.
            ZStack {
                AnixColors.background
                if remoteConfig.snowfall {
                    SnowfallView()
                        .transition(.opacity)
                }
            }
            .ignoresSafeArea(.container, edges: .top)
        }
        .animation(.easeOut(duration: 0.2), value: searchInHeader)
        .animation(.easeOut(duration: 0.4), value: remoteConfig.snowfall)
    }

    private func headerIcon(_ systemName: String, label: String, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            Image(systemName: systemName)
                .font(.system(size: 20, weight: .regular))
                .foregroundStyle(AnixColors.textBody)
                .frame(width: 40, height: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// A search «field» in the header that opens the search sheet.
struct HeaderSearchField: View {
    let onTap: () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            onTap()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(AnixColors.textSecondary)
                Text("Поиск")
                    .font(.system(size: 15))
                    .foregroundStyle(AnixColors.textSecondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .frame(height: 38)
            .frame(maxWidth: .infinity)
            .background(AnixColors.surface, in: Capsule())
            .overlay(Capsule().strokeBorder(AnixColors.border, lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Поиск")
    }
}

// MARK: - «Продолжить просмотр» card above the dock

extension AppState {
    /// The episode the «Продолжить просмотр» card offers, if the card should be shown.
    var continueWatchingCardProgress: WatchProgress? {
        settings.appearance.showContinueWatching ? continueWatching : nil
    }

    /// Bottom space root screens keep free: the dock plus the continue-watching card.
    var dockContentInset: CGFloat {
        AnixLayout.dockInset + (continueWatchingCardProgress == nil ? 0 : ContinueWatchingCard.height + 10)
    }
}

/// Root screens' bottom spacer: follows the dock and the continue-watching card.
struct DockBottomSpacer: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        Color.clear
            .frame(height: appState.dockContentInset)
            .animation(.easeOut(duration: 0.25), value: appState.dockContentInset)
    }
}

/// Floating card above the dock, in the dock's glass style: poster,
/// «Продолжить просмотр», title, `N серия · озвучка`, a thin progress line, play and close.
/// Tapping the card opens the release; ▶ resumes the episode.
struct ContinueWatchingCard: View {
    static let height: CGFloat = 68

    let progress: WatchProgress
    let onOpenRelease: () -> Void
    /// The server no longer lets this title play here.
    let onRestricted: (Release) -> Void

    @EnvironmentObject private var appState: AppState
    @State private var isResuming = false

    private var fraction: Double {
        guard progress.duration > 0 else { return 0 }
        return min(max(progress.seconds / progress.duration, 0), 1)
    }

    private var subtitle: String {
        let voice = progress.voiceoverName.trimmingCharacters(in: .whitespacesAndNewlines)
        let episode = "\(progress.episodePosition) серия"
        return voice.isEmpty ? episode : "\(episode) · \(voice)"
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        HStack(spacing: 12) {
            Button {
                Haptics.tap()
                onOpenRelease()
            } label: {
                HStack(spacing: 12) {
                    AsyncPosterImage(urlString: progress.releaseImage, showsPlaceholderIcon: false)
                        .frame(width: 46, height: 52)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(AnixColors.border, lineWidth: 1)
                        )

                    VStack(alignment: .leading, spacing: 1) {
                        Text("Продолжить просмотр")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(AnixColors.indicatorLabel)
                            .lineLimit(1)
                        Text(progress.releaseTitle)
                            .font(.system(size: 15.5, weight: .semibold))
                            .foregroundStyle(AnixColors.textPrimary)
                            .lineLimit(1)
                        Text(subtitle)
                            .font(.system(size: 12.5))
                            .foregroundStyle(AnixColors.textSecondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Продолжить просмотр: \(progress.releaseTitle), \(subtitle)")
            .accessibilityHint("Открыть релиз")

            Button {
                resume()
            } label: {
                ZStack {
                    Circle().fill(AnixColors.indicatorLabel)
                    if isResuming {
                        ProgressView()
                            .tint(AnixColors.background)
                            .scaleEffect(0.75)
                    } else {
                        Image(systemName: "play.fill")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(AnixColors.background)
                            .offset(x: 1)
                    }
                }
                .frame(width: 42, height: 42)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Смотреть \(progress.episodePosition) серию")

            Button {
                Haptics.tap()
                withAnimation(.easeOut(duration: 0.25)) {
                    appState.hideContinueWatching()
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(AnixColors.textSecondary)
                    .frame(width: 30, height: 42)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Скрыть")
        }
        .padding(.leading, 8)
        .padding(.trailing, 6)
        .frame(height: Self.height)
        .overlay(alignment: .bottom) {
            // Thin progress line along the bottom edge.
            GeometryReader { proxy in
                Capsule()
                    .fill(AnixColors.indicatorLabel)
                    .frame(width: max(proxy.size.width * fraction, fraction > 0 ? 6 : 0), height: 2.5)
            }
            .frame(height: 2.5)
            .padding(.horizontal, 22)
            .padding(.bottom, 3)
            .allowsHitTesting(false)
        }
        .anixFloatingSurface(shape)
        .clipShape(shape)
    }

    private func resume() {
        guard !isResuming else { return }
        Haptics.tap()
        isResuming = true
        Task {
            do {
                try await appState.resumeWatchProgress(progress)
            } catch let restricted as WatchRestrictedError {
                onRestricted(restricted.release)
            } catch {
                Haptics.error()
            }
            isResuming = false
        }
    }
}

// MARK: - Floating tabs bar

/// `40pt` `#252525` capsule with an optional leading icon and horizontally scrolling pill tabs.
struct FloatingTabsBar<Item: Hashable, Leading: View>: View {
    let items: [Item]
    @Binding var selection: Item
    let title: (Item) -> String
    /// Winter look: a snowdrift lies on the top edge of the capsule.
    var snowCovered: Bool = false
    private let leading: Leading

    @Namespace private var pillNamespace

    init(
        items: [Item],
        selection: Binding<Item>,
        snowCovered: Bool = false,
        title: @escaping (Item) -> String,
        @ViewBuilder leading: () -> Leading
    ) {
        self.items = items
        self._selection = selection
        self.snowCovered = snowCovered
        self.title = title
        self.leading = leading()
    }

    var body: some View {
        HStack(spacing: 2) {
            leading

            if AnixLayout.isPad {
                // iPad: when every tab fits, the capsule hugs them instead of
                // stretching across the whole screen; otherwise it scrolls as on iPhone.
                ViewThatFits(in: .horizontal) {
                    tabsRow
                    scrollingTabs
                }
            } else {
                scrollingTabs
            }
        }
        .padding(4)
        .frame(height: 40)
        .background(AnixColors.surface, in: Capsule())
        .overlay(Capsule().strokeBorder(AnixColors.border, lineWidth: 1))
        .overlay {
            if snowCovered {
                SnowdriftOverlay()
            }
        }
        .padding(.horizontal, AnixLayout.horizontalPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var tabsRow: some View {
        HStack(spacing: 2) {
            ForEach(items, id: \.self) { item in
                tab(item)
                    .id(item)
            }
        }
    }

    private var scrollingTabs: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                tabsRow
            }
            .clipShape(Capsule())
            .onAppear {
                proxy.scrollTo(selection, anchor: .center)
            }
            .onChange(of: selection) { newValue in
                withAnimation(.easeOut(duration: 0.25)) {
                    proxy.scrollTo(newValue, anchor: .center)
                }
            }
        }
    }

    private func tab(_ item: Item) -> some View {
        let isSelected = item == selection
        return Button {
            guard !isSelected else { return }
            Haptics.selection()
            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                selection = item
            }
        } label: {
            Text(title(item))
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(isSelected ? AnixColors.indicatorLabel : AnixColors.inactive)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, isSelected ? 14 : 12)
                .frame(height: 32)
                .background {
                    if isSelected {
                        Capsule()
                            .fill(AnixColors.indicator)
                            .matchedGeometryEffect(id: "tabs-pill", in: pillNamespace)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

extension FloatingTabsBar where Leading == EmptyView {
    init(items: [Item], selection: Binding<Item>, snowCovered: Bool = false, title: @escaping (Item) -> String) {
        self.init(items: items, selection: selection, snowCovered: snowCovered, title: title) {
            EmptyView()
        }
    }
}

/// `32×32` leading icon inside `FloatingTabsBar` (filter / sort).
struct FloatingTabsLeadingIcon: View {
    let systemName: String
    var isHighlighted: Bool = false

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(isHighlighted ? AnixColors.indicatorLabel : AnixColors.textBody)
            .frame(width: 32, height: 32)
            .background(isHighlighted ? AnixColors.indicator : Color.clear, in: Circle())
            .contentShape(Circle())
    }
}

// MARK: - Nested screen header (← title … trailing)

struct AnixNavHeader<Trailing: View>: View {
    let title: String
    var subtitle: String?
    var leadingIcon: String
    private let trailing: Trailing

    @Environment(\.dismiss) private var dismiss

    init(
        title: String,
        subtitle: String? = nil,
        leadingIcon: String = "arrow.left",
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.title = title
        self.subtitle = subtitle
        self.leadingIcon = leadingIcon
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 8) {
            Button {
                Haptics.tap()
                dismiss()
            } label: {
                AnixSquareIcon(systemName: leadingIcon)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(leadingIcon == "xmark" ? "Закрыть" : "Назад")

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(AnixColors.textPrimary)
                    .lineLimit(1)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(AnixColors.textSecondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)

            trailing
        }
        .padding(.horizontal, 12)
        .frame(height: 56)
        .background(AnixColors.background)
    }
}

extension AnixNavHeader where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil, leadingIcon: String = "arrow.left") {
        self.init(title: title, subtitle: subtitle, leadingIcon: leadingIcon) {
            EmptyView()
        }
    }
}

/// Plain `40×40` header icon used in nested headers' trailing slot.
struct AnixHeaderIcon: View {
    let systemName: String
    var color: Color = AnixColors.textBody

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 18, weight: .medium))
            .foregroundStyle(color)
            .frame(width: 40, height: 40)
            .contentShape(Rectangle())
    }
}

// MARK: - Section header

/// Bold section title with an optional subtitle, count badge, and trailing action («Показать все» or chevron).
struct AnixSectionHeader: View {
    let title: String
    var subtitle: String?
    var count: Int?
    var actionTitle: String?
    var action: (() -> Void)?

    init(
        _ title: String,
        subtitle: String? = nil,
        count: Int? = nil,
        actionTitle: String? = nil,
        action: (() -> Void)? = nil
    ) {
        self.title = title
        self.subtitle = subtitle
        self.count = count
        self.actionTitle = actionTitle
        self.action = action
    }

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(title)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(AnixColors.textPrimary)
                        .lineLimit(1)
                    if let count, count > 0 {
                        Text(AnixFormat.compact(count))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(AnixColors.indicatorLabel)
                            .padding(.horizontal, 8)
                            .frame(height: 22)
                            .background(AnixColors.indicator, in: Capsule())
                    }
                }
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 13))
                        .foregroundStyle(AnixColors.textSecondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if let action {
                Button {
                    Haptics.tap()
                    action()
                } label: {
                    HStack(spacing: 2) {
                        if let actionTitle {
                            Text(actionTitle)
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(AnixColors.textSecondaryLight)
                        } else {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(AnixColors.textSecondary)
                        }
                    }
                    .frame(minWidth: 32, minHeight: 32)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, AnixLayout.horizontalPadding)
        .accessibilityAddTraits(.isHeader)
    }
}
