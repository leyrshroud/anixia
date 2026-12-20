import SwiftUI
import AnixCore

@MainActor
final class NotificationsViewModel: ObservableObject {
    @Published private(set) var kind: NotificationFilterKind = .all
    @Published var toast: String?

    let paginator = Paginator<AppNotificationItem> { client, page in
        try await client.notifications(kind: .all, page: page)
    }

    func selectKind(_ newKind: NotificationFilterKind, client: AnixClient) async {
        guard newKind != kind else { return }
        kind = newKind
        paginator.reset { client, page in
            try await client.notifications(kind: newKind, page: page)
        }
        await paginator.loadIfNeeded(client: client)
    }
}

/// Notifications sheet (`fragment_notifications.xml`).
struct NotificationsView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.anixNavigator) private var navigator
    @StateObject private var viewModel = NotificationsViewModel()
    @StateObject private var paginator: Paginator<AppNotificationItem>

    init() {
        let vm = NotificationsViewModel()
        _viewModel = StateObject(wrappedValue: vm)
        _paginator = StateObject(wrappedValue: vm.paginator)
    }

    @Environment(\.dismiss) private var dismiss
    @State private var isCollapsed = false
    @State private var isMarkingRead = false
    @State private var chipsFrame: CGRect = .zero
    @State private var chipsViewportWidth: CGFloat = 0

    private let barHeight: CGFloat = 56
    private let spaceName = "notifications-scroll"

    /// Same layout as «Настройки»: square close button, large title that collapses into a
    /// blurred bar while scrolling, «Прочитать все» as a pill next to the title.
    var body: some View {
        ZStack(alignment: .top) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    titleRow
                        .padding(.horizontal, 20)
                        .padding(.top, barHeight + 4)
                        .padding(.bottom, 14)
                        .background(
                            GeometryReader { proxy in
                                Color.clear.preference(
                                    key: NotificationsScrollOffsetKey.self,
                                    value: proxy.frame(in: .named(spaceName)).minY
                                )
                            }
                        )

                    if appState.isAuthenticated {
                        filterChips
                            .padding(.bottom, 12)

                        listContent
                            .padding(.bottom, 32)
                    } else {
                        EmptyStateView.invite(
                            title: "Уведомления",
                            message: "Войдите в аккаунт Anixart, чтобы видеть новые серии, ответы на комментарии и заявки в друзья."
                        ) {
                            appState.showAuthSheet = true
                        }
                        .padding(.top, 60)
                    }
                }
                .anixReadableWidth()
            }
            .coordinateSpace(name: spaceName)
            .scrollIndicators(.hidden)
            .onPreferenceChange(NotificationsScrollOffsetKey.self) { offset in
                let collapsed = offset < -40
                if collapsed != isCollapsed {
                    withAnimation(.easeOut(duration: 0.18)) { isCollapsed = collapsed }
                }
            }
            .refreshable {
                guard appState.isAuthenticated else { return }
                await paginator.refresh(client: appState.client)
                await appState.refreshNotificationCount()
            }
            .task(id: PaginatorLoadKey(paginator)) {
                guard appState.isAuthenticated else { return }
                await paginator.loadIfNeeded(client: appState.client)
            }

            topBar
        }
        .background(AnixColors.background.ignoresSafeArea())
        .task {
            // The pill shows only with unread notifications: make sure the count is fresh.
            if appState.isAuthenticated { await appState.refreshNotificationCount() }
        }
        .anixToast($viewModel.toast)
    }

    // MARK: Header

    private var hasUnread: Bool {
        appState.isAuthenticated && appState.unreadNotificationsCount > 0
    }

    private var titleRow: some View {
        HStack(alignment: .center, spacing: 12) {
            Text("Уведомления")
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(AnixColors.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            if hasUnread {
                markAllPill
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
            }
        }
        .animation(.easeOut(duration: 0.2), value: hasUnread)
    }

    /// «✓✓ Прочитать все» with the unread count, tinted like the selected chip.
    private var markAllPill: some View {
        Button {
            Task { await markAllRead() }
        } label: {
            HStack(spacing: 7) {
                if isMarkingRead {
                    ProgressView()
                        .tint(AnixColors.indicatorLabel)
                        .scaleEffect(0.7)
                        .frame(width: 18, height: 18)
                } else {
                    DoubleCheckmarkShape()
                        .stroke(AnixColors.indicatorLabel, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        .frame(width: 18, height: 18)
                }
                Text("Прочитать все")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(AnixColors.indicatorLabel)
                Text(appState.unreadNotificationsCount > 99 ? "99+" : "\(appState.unreadNotificationsCount)")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(AnixColors.background)
                    .padding(.horizontal, 6)
                    .frame(minWidth: 20, minHeight: 20)
                    .background(AnixColors.indicatorLabel, in: Capsule())
            }
            .padding(.leading, 12)
            .padding(.trailing, 7)
            .frame(height: 36)
            .background(AnixColors.indicatorLabel.opacity(0.14), in: Capsule())
            .overlay(Capsule().strokeBorder(AnixColors.indicatorLabel.opacity(0.25), lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(isMarkingRead)
        .accessibilityLabel("Прочитать все уведомления")
    }

    /// Filters scroll sideways; an edge fades softly only where more chips hide behind it,
    /// so the row never looks cut off on one side.
    private var filterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(NotificationFilterKind.allCases) { item in
                    AnixChip(title: item.title, isSelected: viewModel.kind == item) {
                        Task { await viewModel.selectKind(item, client: appState.client) }
                    }
                }
            }
            .padding(.horizontal, AnixLayout.horizontalPadding)
            .padding(.vertical, 2)
            .background(
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: NotificationChipsFrameKey.self,
                        value: proxy.frame(in: .named(chipsSpace))
                    )
                }
            )
        }
        .coordinateSpace(name: chipsSpace)
        .background(
            GeometryReader { proxy in
                Color.clear
                    .onAppear { chipsViewportWidth = proxy.size.width }
                    .onChange(of: proxy.size.width) { chipsViewportWidth = $0 }
            }
        )
        .onPreferenceChange(NotificationChipsFrameKey.self) { chipsFrame = $0 }
        .mask(chipsEdgeMask)
    }

    private var chipsSpace: String { "notification-chips" }

    private var chipsEdgeMask: some View {
        let fade: CGFloat = 36
        let hiddenLeft = chipsFrame.minX < -1
        let hiddenRight = chipsViewportWidth > 0 && chipsFrame.maxX > chipsViewportWidth + 1
        return HStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                .frame(width: hiddenLeft ? fade : 0)
            Rectangle().fill(.black)
            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: hiddenRight ? fade : 0)
        }
        .animation(.easeOut(duration: 0.18), value: hiddenLeft)
        .animation(.easeOut(duration: 0.18), value: hiddenRight)
    }

    private var topBar: some View {
        ZStack {
            Text("Уведомления")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(AnixColors.textPrimary)
                .lineLimit(1)
                .padding(.horizontal, 64)
                .opacity(isCollapsed ? 1 : 0)

            HStack {
                Button {
                    Haptics.tap()
                    dismiss()
                } label: {
                    AnixSquareIcon(systemName: "xmark")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Закрыть")

                Spacer()

                // Once the big title has scrolled away, «Прочитать все» stays reachable here.
                if isCollapsed && hasUnread {
                    Button {
                        Task { await markAllRead() }
                    } label: {
                        MarkAllReadIcon()
                    }
                    .buttonStyle(.plain)
                    .disabled(isMarkingRead)
                    .accessibilityLabel("Прочитать все уведомления")
                    .transition(.opacity)
                }
            }
        }
        .padding(.horizontal, 16)
        .frame(height: barHeight)
        .frame(maxWidth: .infinity)
        .background {
            if isCollapsed {
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .overlay(AnixColors.background.opacity(0.55))
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.5)
                    }
                    .ignoresSafeArea(edges: .top)
                    .transition(.opacity)
            }
        }
    }

    private func markAllRead() async {
        guard !isMarkingRead else { return }
        isMarkingRead = true
        Haptics.success()
        await appState.markNotificationsRead()
        await paginator.refresh(client: appState.client)
        isMarkingRead = false
        viewModel.toast = "Все уведомления прочитаны"
    }

    @ViewBuilder
    private var listContent: some View {
        if paginator.items.isEmpty && (paginator.isLoading || !paginator.hasLoaded) {
            VStack(spacing: 0) {
                ForEach(0..<6, id: \.self) { _ in
                    SkeletonCommentRow()
                    CommentDivider()
                }
            }
        } else if paginator.items.isEmpty, let error = paginator.errorMessage {
            EmptyStateView.error(error) {
                Task { await paginator.refresh(client: appState.client) }
            }
            .padding(.top, 32)
        } else if paginator.items.isEmpty {
            EmptyStateView(
                systemImage: "bell.slash",
                title: "Уведомлений нет",
                message: "Здесь появятся новые серии, ответы и события."
            )
            .padding(.top, 48)
        } else {
            LazyVStack(spacing: 0) {
                ForEach(paginator.items) { item in
                    NotificationRowView(item: item) {
                        if let releaseId = item.releaseId, releaseId > 0 {
                            navigator.push(.release(releaseId))
                        } else if let profileId = item.profileId, profileId > 0 {
                            navigator.push(.profile(profileId))
                        }
                    }
                    .onAppear {
                        Task { await paginator.loadMoreIfNeeded(current: item, client: appState.client) }
                    }
                    CommentDivider()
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

private struct NotificationRowView: View {
    let item: AppNotificationItem
    let onTap: () -> Void

    @State private var revealSpoiler = false

    private var isNavigable: Bool {
        (item.releaseId ?? 0) > 0 || (item.profileId ?? 0) > 0
    }

    var body: some View {
        Button {
            Haptics.tap()
            onTap()
        } label: {
            HStack(alignment: .top, spacing: 12) {
                thumbnail

                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title)
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(AnixColors.textPrimary)
                        .lineLimit(2)

                    if item.isSpoiler && !revealSpoiler {
                        Button {
                            revealSpoiler = true
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "eye.slash")
                                Text("Спойлер — показать")
                            }
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(AnixColors.indicatorLabel)
                            .padding(.horizontal, 10)
                            .frame(height: 26)
                            .background(AnixColors.spoilerBg, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    } else if !item.message.isEmpty {
                        Text(HTMLText.plain(item.message))
                            .font(.system(size: 13.5))
                            .foregroundStyle(AnixColors.textBody)
                            .lineLimit(3)
                    }

                    Text(AnixFormat.relativeDate(item.timestamp))
                        .font(.system(size: 12))
                        .foregroundStyle(AnixColors.textTertiary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if item.isNew {
                    Circle()
                        .fill(AnixColors.badgeRed)
                        .frame(width: 8, height: 8)
                        .padding(.top, 6)
                }
            }
            .padding(.horizontal, AnixLayout.horizontalPadding)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isNavigable)
    }

    private var thumbnail: some View {
        Group {
            if item.imageURL.isEmpty {
                ZStack {
                    AnixColors.surface
                    Image(systemName: iconForType)
                        .font(.system(size: 18))
                        .foregroundStyle(AnixColors.indicatorLabel)
                }
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: item.profileId != nil ? 22 : 12, style: .continuous))
            } else if item.profileId != nil && item.releaseId == nil {
                AvatarView(urlString: item.imageURL, size: 44)
            } else {
                AsyncPosterImage(urlString: item.imageURL, showsPlaceholderIcon: false)
                    .frame(width: 44, height: 60)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(AnixColors.border, lineWidth: 1)
                    )
            }
        }
    }

    private var iconForType: String {
        switch item.type {
        case "episode": return "play.rectangle"
        case "releaseComment", "collectionComment", "articleComment": return "bubble.left"
        case "friend": return "person.badge.plus"
        case "article": return "newspaper"
        default: return "bell"
        }
    }
}

private struct NotificationsScrollOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

private struct NotificationChipsFrameKey: PreferenceKey {
    static var defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        value = nextValue()
    }
}
