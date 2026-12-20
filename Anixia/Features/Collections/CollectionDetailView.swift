import SwiftUI
import UIKit
import AnixCore

@MainActor
final class CollectionDetailViewModel: ObservableObject {
    let collectionId: Int

    @Published private(set) var collection: AnimeCollection?
    @Published private(set) var watchingCount = 0
    @Published private(set) var planCount = 0
    @Published private(set) var completedCount = 0
    @Published private(set) var holdOnCount = 0
    @Published private(set) var droppedCount = 0
    @Published private(set) var isFavorite = false
    @Published private(set) var favoritesCount = 0
    @Published private(set) var isLoading = false
    @Published private(set) var isPickingRandom = false
    @Published private(set) var errorMessage: String?
    @Published var commentCountOverride: Int?
    @Published var toast: String?

    let releasesPaginator: Paginator<Release>

    init(collectionId: Int) {
        self.collectionId = collectionId
        self.releasesPaginator = Paginator<Release> { client, page in
            try await client.collectionReleases(collectionId: collectionId, page: page)
        }
    }

    var totalStatsCount: Int {
        watchingCount + planCount + completedCount + holdOnCount + droppedCount
    }

    var hasStats: Bool {
        totalStatsCount > 0
    }

    var commentCount: Int {
        commentCountOverride ?? collection?.commentCount ?? 0
    }

    func load(client: AnixClient) async {
        isLoading = true
        errorMessage = nil
        do {
            let res = try await client.collection(id: collectionId)
            if let col = res.collection {
                collection = col
                isFavorite = col.isFavorite
                favoritesCount = max(col.favoritesCount, res.favoriteCount)
                if commentCountOverride == nil {
                    commentCountOverride = col.commentCount
                }
            }
            watchingCount = res.watchingCount
            planCount = res.planCount
            completedCount = res.completedCount
            holdOnCount = res.holdOnCount
            droppedCount = res.droppedCount
            if collection == nil {
                errorMessage = "Коллекция не найдена"
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    func toggleFavorite(client: AnixClient) async {
        let target = !isFavorite
        isFavorite = target
        favoritesCount = max(0, favoritesCount + (target ? 1 : -1))
        do {
            if target {
                try await client.addCollectionFavorite(collectionId: collectionId)
                toast = "Добавлено в избранные коллекции"
            } else {
                try await client.removeCollectionFavorite(collectionId: collectionId)
                toast = "Удалено из избранного"
            }
            Haptics.success()
        } catch {
            isFavorite = !target
            favoritesCount = max(0, favoritesCount + (target ? -1 : 1))
            toast = error.localizedDescription
            Haptics.error()
        }
    }

    func pickRandomRelease(client: AnixClient) async -> Release? {
        guard !isPickingRandom else { return nil }
        isPickingRandom = true
        defer { isPickingRandom = false }

        do {
            return try await client.randomCollectionRelease(collectionId: collectionId, extendedMode: true)
        } catch {
            if let fallback = releasesPaginator.items.randomElement() {
                return fallback
            }
            toast = error.localizedDescription
            Haptics.error()
            return nil
        }
    }
}

/// Official Anixart v11 collection detail screen (`fragment_collection.xml` + `item_collection_hero.xml`).
struct CollectionDetailView: View {
    let collectionId: Int

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.anixNavigator) private var navigator
    @StateObject private var viewModel: CollectionDetailViewModel
    @StateObject private var releasesPaginator: Paginator<Release>

    @State private var isDescriptionExpanded = false
    @State private var showMoreSheet = false
    @State private var showCommentsSheet = false

    init(collectionId: Int) {
        self.collectionId = collectionId
        let vm = CollectionDetailViewModel(collectionId: collectionId)
        _viewModel = StateObject(wrappedValue: vm)
        _releasesPaginator = StateObject(wrappedValue: vm.releasesPaginator)
    }

    private var coverURL: String {
        if let img = viewModel.collection?.image, !img.isEmpty { return img }
        return releasesPaginator.items.first?.image ?? ""
    }

    private var collectionURLString: String {
        "https://anixart.tv/collection/\(collectionId)"
    }

    private var collectionURL: URL? {
        URL(string: collectionURLString)
    }

    private var totalReleasesCount: Int {
        if releasesPaginator.totalCount > 0 { return releasesPaginator.totalCount }
        if viewModel.totalStatsCount > 0 { return viewModel.totalStatsCount }
        return max(releasesPaginator.items.count, viewModel.collection?.releases.count ?? 0)
    }

    var body: some View {
        ZStack(alignment: .top) {
            AnixColors.background.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 0) {
                    if let error = viewModel.errorMessage, viewModel.collection == nil {
                        Color.clear.frame(height: 80)
                        EmptyStateView.error(error) {
                            Task { await viewModel.load(client: appState.client) }
                        }
                    } else {
                        heroSection
                            .padding(.bottom, 16)

                        VStack(alignment: .leading, spacing: 20) {
                            if let col = viewModel.collection, col.isPrivate {
                                privateNoticeBanner
                            }

                            if let desc = viewModel.collection?.description.trimmingCharacters(in: .whitespacesAndNewlines),
                               !desc.isEmpty {
                                descriptionSection(HTMLText.plain(desc))
                            }

                            if viewModel.hasStats {
                                listsBreakdownCard
                            }

                            VStack(alignment: .leading, spacing: 12) {
                                AnixSectionHeader("Релизы", count: totalReleasesCount)

                                PaginatedReleaseGrid(
                                    paginator: releasesPaginator,
                                    emptyIcon: "rectangle.stack",
                                    emptyTitle: "В коллекции пока пусто"
                                )
                            }
                        }
                        .anixReadableWidth(960)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.bottom, 36)
            }
            .ignoresSafeArea(edges: .top)
            .scrollIndicators(.hidden)
            .refreshable {
                await viewModel.load(client: appState.client)
                await releasesPaginator.refresh(client: appState.client)
            }

            floatingTopBar
        }
        .task {
            if viewModel.collection == nil {
                await viewModel.load(client: appState.client)
            }
        }
        .sheet(isPresented: $showMoreSheet) {
            CollectionMoreSheet(
                urlString: collectionURLString,
                shareURL: collectionURL,
                onCopy: {
                    UIPasteboard.general.string = collectionURLString
                    showMoreSheet = false
                    viewModel.toast = "Ссылка скопирована"
                    Haptics.success()
                }
            )
            .presentationDetents([.height(210)])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showCommentsSheet) {
            CollectionCommentsSheet(
                collectionId: collectionId,
                collectionTitle: viewModel.collection?.title ?? "Коллекция",
                onCountChange: { count in
                    viewModel.commentCountOverride = count
                },
                onOpenProfile: { profileId in
                    showCommentsSheet = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        navigator.push(.profile(profileId))
                    }
                }
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .anixToast($viewModel.toast)
    }

    // MARK: - Floating Top Bar (`fragment_collection.xml`)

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
                showMoreSheet = true
            } label: {
                FloatingSquircleIcon(systemName: "ellipsis")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Ещё")
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
    }

    // MARK: - Hero (`item_collection_hero.xml`)

    private var heroSection: some View {
        ZStack(alignment: .top) {
            if !coverURL.isEmpty {
                Color.clear
                    .frame(height: 300)
                    .frame(maxWidth: .infinity)
                    .overlay(
                        AsyncPosterImage(
                            urlString: coverURL,
                            contentMode: .fill,
                            showsPlaceholderIcon: false,
                            showsBackground: false,
                            alignment: .center
                        )
                    )
                    .clipped()
                    .overlay(
                        LinearGradient(
                            stops: [
                                .init(color: AnixColors.background, location: 0.0),
                                .init(color: AnixColors.background.opacity(0.84), location: 0.22),
                                .init(color: AnixColors.background.opacity(0.75), location: 0.48),
                                .init(color: AnixColors.background.opacity(0.89), location: 0.76),
                                .init(color: AnixColors.background, location: 0.95),
                                .init(color: AnixColors.background, location: 1.0),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            }

            VStack(spacing: 0) {
                Color.clear.frame(height: 96)

                let coverShape = RoundedRectangle(cornerRadius: 24, style: .continuous)
                Color.clear
                    .frame(maxWidth: 520)
                    .aspectRatio(16.0 / 9.0, contentMode: .fit)
                    .overlay {
                        if coverURL.isEmpty {
                            ZStack {
                                AnixColors.surface
                                Image(systemName: "rectangle.stack.fill")
                                    .font(.system(size: 36))
                                    .foregroundStyle(AnixColors.indicatorLabel.opacity(0.7))
                            }
                        } else {
                            AsyncPosterImage(urlString: coverURL, contentMode: .fill)
                        }
                    }
                    .clipShape(coverShape)
                    .overlay(coverShape.strokeBorder(AnixColors.border, lineWidth: 1))
                    .shadow(color: .black.opacity(0.35), radius: 14, x: 0, y: 6)
                    .padding(.horizontal, 24)

                Text(viewModel.collection?.title ?? "Загрузка...")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(AnixColors.textPrimary)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .padding(.horizontal, 20)
                    .padding(.top, 16)

                if let creator = viewModel.collection?.creator, !creator.login.isEmpty {
                    Button {
                        if creator.id > 0 {
                            Haptics.tap()
                            navigator.push(.profile(creator.id))
                        }
                    } label: {
                        HStack(spacing: 7) {
                            AvatarView(urlString: creator.avatar, size: 20)
                            Text(creator.login)
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(AnixColors.textSecondary)
                                .lineLimit(1)
                            ProfileMarks(
                                isVerified: creator.isVerified,
                                isSponsor: creator.isSponsor,
                                badgeImage: creator.badgeImage,
                                badgeName: creator.badgeName
                            )
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(AnixColors.textTertiary)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 4)
                }

                factsRow
                    .padding(.top, 12)
                    .padding(.horizontal, AnixLayout.horizontalPadding)

                randomAndProgressControl
                    .padding(.top, 16)
                    .padding(.horizontal, AnixLayout.horizontalPadding)

                actionTilesRow
                    .padding(.top, 12)
                    .padding(.horizontal, AnixLayout.horizontalPadding)
            }
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - 3-Column Facts Row

    private var factsRow: some View {
        HStack(spacing: 0) {
            factColumn(
                value: "\(totalReleasesCount)",
                label: Self.releasesPlural(totalReleasesCount)
            )

            if let updated = viewModel.collection?.lastUpdateDate, updated > 0 {
                Rectangle()
                    .fill(AnixColors.separator)
                    .frame(width: 1, height: 28)

                factColumn(
                    value: Self.genitiveDate(updated),
                    label: "обновлена"
                )
            }

            if let created = viewModel.collection?.creationDate, created > 0 {
                Rectangle()
                    .fill(AnixColors.separator)
                    .frame(width: 1, height: 28)

                factColumn(
                    value: Self.yearString(created),
                    label: "создана"
                )
            }
        }
    }

    private func factColumn(value: String, label: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(AnixColors.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(AnixColors.textSecondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 4)
    }

    // MARK: - Random Release Button + Attached Progress Strip

    private var randomAndProgressControl: some View {
        let total = totalReleasesCount
        let watched = min(viewModel.completedCount, max(total, viewModel.completedCount))
        let fraction = total > 0 ? min(1.0, max(0.0, Double(watched) / Double(total))) : 0

        return VStack(spacing: 0) {
            Button {
                Haptics.tap()
                Task {
                    if let picked = await viewModel.pickRandomRelease(client: appState.client), picked.id > 0 {
                        navigator.push(.release(picked.id))
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    if viewModel.isPickingRandom {
                        ProgressView()
                            .tint(AnixColors.watchButtonFg)
                            .scaleEffect(0.9)
                    } else {
                        Image(systemName: "shuffle")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    Text("Случайный релиз")
                        .font(.system(size: 16, weight: .semibold))
                }
                .foregroundStyle(AnixColors.watchButtonFg)
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .background(AnixColors.watchButtonBg, in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(viewModel.isPickingRandom)
            .zIndex(1)

            if total > 0 {
                let stripShape = CornerRadiiRectangle(topLeading: 0, topTrailing: 0, bottomLeading: 18, bottomTrailing: 18)
                ZStack {
                    AnixColors.watchStripBg

                    GeometryReader { geo in
                        Rectangle()
                            .fill(Color.white.opacity(0.14))
                            .frame(width: geo.size.width * fraction)
                            .frame(maxHeight: .infinity)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    Text("Просмотрено \(watched) из \(total)")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(AnixColors.textSecondaryLight)
                        .lineLimit(1)
                        .padding(.top, 16)
                        .padding(.horizontal, 14)
                }
                .frame(height: 50)
                .frame(maxWidth: .infinity)
                .clipShape(stripShape)
                .padding(.top, -16)
            }
        }
    }

    // MARK: - 3 Equal Action Tiles

    private var actionTilesRow: some View {
        HStack(spacing: 8) {
            collectionTile(
                systemName: viewModel.isFavorite ? "bookmark.fill" : "bookmark",
                label: AnixFormat.compact(viewModel.favoritesCount),
                tint: viewModel.isFavorite ? AnixColors.indicatorLabel : AnixColors.textPrimary
            ) {
                guard appState.isAuthenticated else {
                    appState.showAuthSheet = true
                    return
                }
                Haptics.tap()
                Task { await viewModel.toggleFavorite(client: appState.client) }
            }

            collectionTile(
                systemName: "bubble.left",
                label: AnixFormat.compact(viewModel.commentCount)
            ) {
                Haptics.tap()
                showCommentsSheet = true
            }

            if let shareURL = collectionURL {
                ShareLink(item: shareURL) {
                    tileContent(systemName: "square.and.arrow.up", label: "Поделиться", tint: AnixColors.textPrimary)
                }
                .buttonStyle(.plain)
            } else {
                collectionTile(systemName: "square.and.arrow.up", label: "Поделиться") {
                    UIPasteboard.general.string = collectionURLString
                    viewModel.toast = "Ссылка скопирована"
                }
            }
        }
    }

    private func collectionTile(
        systemName: String,
        label: String,
        tint: Color = AnixColors.textPrimary,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            tileContent(systemName: systemName, label: label, tint: tint)
        }
        .buttonStyle(.plain)
    }

    private func tileContent(systemName: String, label: String, tint: Color) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return VStack(spacing: 5) {
            Image(systemName: systemName)
                .font(.system(size: 19, weight: .regular))
                .foregroundStyle(tint)
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(AnixColors.textPrimary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 64)
        .background(AnixColors.tile, in: shape)
        .overlay(shape.strokeBorder(AnixColors.border, lineWidth: 1))
        .contentShape(shape)
    }

    // MARK: - Private Notice & Description

    private var privateNoticeBanner: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return HStack(spacing: 12) {
            Image(systemName: "lock")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(AnixColors.textSecondary)
            Text("Эта коллекция приватная и видна только вам")
                .font(.system(size: 13))
                .foregroundStyle(AnixColors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(AnixColors.surfaceBlock, in: shape)
        .overlay(shape.strokeBorder(AnixColors.border, lineWidth: 1))
        .padding(.horizontal, AnixLayout.horizontalPadding)
    }

    private func descriptionSection(_ text: String) -> some View {
        let canExpand = text.count > 120 || text.components(separatedBy: "\n").count > 2
        return VStack(alignment: .leading, spacing: 6) {
            Text(text)
                .font(.system(size: 14))
                .foregroundStyle(AnixColors.textBody)
                .lineSpacing(3)
                .lineLimit(isDescriptionExpanded ? nil : 3)
                .frame(maxWidth: .infinity, alignment: .leading)

            if canExpand {
                Button {
                    Haptics.tap()
                    withAnimation(.easeInOut(duration: 0.2)) {
                        isDescriptionExpanded.toggle()
                    }
                } label: {
                    Text(isDescriptionExpanded ? "свернуть" : "ещё")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(AnixColors.textSecondaryLight)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, AnixLayout.horizontalPadding)
    }

    // MARK: - Lists Breakdown Card (`item_collection_lists.xml`)

    private var listsBreakdownCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("В списках")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(AnixColors.textPrimary)
                Spacer()
                Text(AnixFormat.compact(viewModel.totalStatsCount))
                    .font(.system(size: 14))
                    .foregroundStyle(AnixColors.textSecondary)
            }

            AnixListDistributionBar(
                watching: viewModel.watchingCount,
                inPlans: viewModel.planCount,
                completed: viewModel.completedCount,
                holdOn: viewModel.holdOnCount,
                dropped: viewModel.droppedCount,
                showsLegend: true
            )
        }
        .padding(16)
        .anixCard(radius: 18, fill: AnixColors.card)
        .padding(.horizontal, AnixLayout.horizontalPadding)
    }

    // MARK: - Formatting helpers

    private static let genitiveMonths = [
        "января", "февраля", "марта", "апреля", "мая", "июня",
        "июля", "августа", "сентября", "октября", "ноября", "декабря",
    ]

    private static func releasesPlural(_ count: Int) -> String {
        let mod100 = abs(count) % 100
        let mod10 = mod100 % 10
        if mod100 >= 11 && mod100 <= 19 { return "релизов" }
        switch mod10 {
        case 1: return "релиз"
        case 2, 3, 4: return "релиза"
        default: return "релизов"
        }
    }

    private static func genitiveDate(_ timestamp: Int) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(timestamp))
        let calendar = Calendar.current
        let parts = calendar.dateComponents([.day, .month, .year], from: date)
        let day = parts.day ?? 1
        let month = genitiveMonths[max(0, min(11, (parts.month ?? 1) - 1))]
        let currentYear = calendar.component(.year, from: Date())
        if let year = parts.year, year < currentYear {
            return "\(day) \(month) \(year)"
        }
        return "\(day) \(month)"
    }

    private static func yearString(_ timestamp: Int) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(timestamp))
        return "\(Calendar.current.component(.year, from: date))"
    }
}

// MARK: - More Bottom Sheet (`bottom_sheet_collection_more.xml`)

private struct CollectionMoreSheet: View {
    let urlString: String
    let shareURL: URL?
    let onCopy: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let shareURL {
                ShareLink(item: shareURL) {
                    sheetRow(systemName: "square.and.arrow.up", title: "Поделиться")
                }
                .buttonStyle(.plain)
            }

            Button(action: onCopy) {
                sheetRow(systemName: "doc.on.doc", title: "Скопировать ссылку")
            }
            .buttonStyle(.plain)

            Spacer(minLength: 0)
        }
        .padding(.top, 20)
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(AnixColors.surface.ignoresSafeArea())
    }

    private func sheetRow(systemName: String, title: String) -> some View {
        HStack(spacing: 16) {
            Image(systemName: systemName)
                .font(.system(size: 20, weight: .regular))
                .foregroundStyle(AnixColors.textPrimary)
                .frame(width: 26)
            Text(title)
                .font(.system(size: 16))
                .foregroundStyle(AnixColors.textPrimary)
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .contentShape(Rectangle())
    }
}

// MARK: - Collection Comments Sheet

@MainActor
private final class CollectionCommentsViewModel: ObservableObject {
    let collectionId: Int

    @Published private(set) var sort: CommentSortType = .newest
    @Published private(set) var isSubmitting = false
    @Published var draftText = ""
    @Published var draftSpoiler = false
    @Published var editingComment: ReleaseComment?
    @Published var replyingTo: ReleaseComment?
    @Published var toast: String?

    let paginator: Paginator<ReleaseComment>

    init(collectionId: Int) {
        self.collectionId = collectionId
        self.paginator = Paginator<ReleaseComment> { client, page in
            try await client.collectionComments(collectionId: collectionId, page: page, sort: .newest)
        }
    }

    func changeSort(_ newSort: CommentSortType, client: AnixClient) async {
        guard newSort != sort else { return }
        sort = newSort
        let id = collectionId
        paginator.reset { client, page in
            try await client.collectionComments(collectionId: id, page: page, sort: newSort)
        }
        await paginator.loadIfNeeded(client: client)
    }

    func beginEdit(_ comment: ReleaseComment) {
        replyingTo = nil
        editingComment = comment
        draftText = comment.message
        draftSpoiler = comment.isSpoiler
    }

    func beginReply(_ comment: ReleaseComment) {
        editingComment = nil
        replyingTo = comment
        if draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !comment.profile.login.isEmpty {
            draftText = "\(comment.profile.login), "
        }
    }

    func cancelBanner() {
        if editingComment != nil {
            editingComment = nil
            draftText = ""
            draftSpoiler = false
        } else {
            replyingTo = nil
        }
    }

    func submit(client: AnixClient) async -> Int? {
        let message = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty, !isSubmitting else { return nil }
        isSubmitting = true
        defer { isSubmitting = false }

        do {
            if let editing = editingComment {
                try await client.editCollectionComment(commentId: editing.id, message: message, spoiler: draftSpoiler)
                paginator.replace(editing.updating(message: message, isSpoiler: draftSpoiler, isEdited: true))
                editingComment = nil
                toast = "Комментарий изменён"
            } else {
                let parent = replyingTo
                let created = try await client.addCollectionComment(
                    collectionId: collectionId,
                    message: message,
                    spoiler: draftSpoiler,
                    parentCommentId: parent?.id,
                    replyToProfileId: parent?.profile.id
                )
                if let parent {
                    paginator.replace(parent.updating(replyCount: parent.replyCount + 1))
                } else {
                    paginator.prepend(created)
                }
                replyingTo = nil
                toast = "Комментарий отправлен"
            }
            draftText = ""
            draftSpoiler = false
            Haptics.success()
            return paginator.totalCount > 0 ? paginator.totalCount : paginator.items.count
        } catch {
            toast = error.localizedDescription
            Haptics.error()
            return nil
        }
    }

    func vote(_ comment: ReleaseComment, tapped: CommentVoteType, client: AnixClient) async {
        guard tapped != .none else { return }
        let next = CommentVoting.next(current: comment.voteType, tapped: tapped)
        let optimistic = comment.applyingVote(next)
        paginator.replace(optimistic)
        do {
            try await client.voteCollectionComment(commentId: comment.id, vote: tapped)
        } catch {
            paginator.replace(comment)
            toast = error.localizedDescription
            Haptics.error()
        }
    }

    func delete(_ comment: ReleaseComment, client: AnixClient) async {
        do {
            try await client.deleteCollectionComment(commentId: comment.id)
            paginator.replace(comment.updating(message: "", isDeleted: true))
            toast = "Комментарий удалён"
            Haptics.success()
        } catch {
            toast = error.localizedDescription
            Haptics.error()
        }
    }
}

private struct CollectionCommentsSheet: View {
    let collectionId: Int
    let collectionTitle: String
    var onCountChange: (Int) -> Void
    var onOpenProfile: (Int) -> Void

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @StateObject private var viewModel: CollectionCommentsViewModel
    @StateObject private var paginator: Paginator<ReleaseComment>

    init(
        collectionId: Int,
        collectionTitle: String,
        onCountChange: @escaping (Int) -> Void,
        onOpenProfile: @escaping (Int) -> Void
    ) {
        self.collectionId = collectionId
        self.collectionTitle = collectionTitle
        self.onCountChange = onCountChange
        self.onOpenProfile = onOpenProfile
        let vm = CollectionCommentsViewModel(collectionId: collectionId)
        _viewModel = StateObject(wrappedValue: vm)
        _paginator = StateObject(wrappedValue: vm.paginator)
    }

    private var bannerText: String? {
        if viewModel.editingComment != nil { return "Редактирование комментария" }
        if let replying = viewModel.replyingTo { return "Ответ пользователю \(replying.profile.login)" }
        return nil
    }

    var body: some View {
        ZStack {
            AnixColors.background.ignoresSafeArea()

            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(paginator.totalCount > 0 ? "Комментарии (\(AnixFormat.compact(paginator.totalCount)))" : "Комментарии")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(AnixColors.textPrimary)
                        Text(collectionTitle)
                            .font(.system(size: 12))
                            .foregroundStyle(AnixColors.textSecondary)
                            .lineLimit(1)
                    }

                    Spacer()

                    Button {
                        dismiss()
                    } label: {
                        AnixSquareIcon(systemName: "xmark", size: 36)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Закрыть")
                }
                .padding(.horizontal, AnixLayout.horizontalPadding)
                .padding(.top, 18)
                .padding(.bottom, 12)

                Rectangle()
                    .fill(AnixColors.border)
                    .frame(height: 1)

                ScrollView {
                    VStack(spacing: 0) {
                        filterBar
                        commentsContent
                    }
                    .padding(.bottom, 16)
                }
                .scrollDismissesKeyboard(.interactively)
                .refreshable {
                    await paginator.refresh(client: appState.client)
                    if paginator.totalCount > 0 {
                        onCountChange(paginator.totalCount)
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                CommentComposerBar(
                    text: $viewModel.draftText,
                    isSpoiler: $viewModel.draftSpoiler,
                    placeholder: viewModel.editingComment == nil ? "Ваш комментарий" : "Редактировать комментарий...",
                    rulesURL: URL(string: "https://anixart-app.com/in-app/collection-rules?dark=true")!,
                    bannerText: bannerText,
                    onCancelBanner: { viewModel.cancelBanner() },
                    isSubmitting: viewModel.isSubmitting,
                    isAuthenticated: appState.isAuthenticated,
                    onRequireAuth: { appState.showAuthSheet = true },
                    onSubmit: {
                        Task {
                            if let updatedCount = await viewModel.submit(client: appState.client) {
                                onCountChange(updatedCount)
                            }
                        }
                    }
                )
            }
        }
        .task(id: PaginatorLoadKey(paginator)) {
            await paginator.loadIfNeeded(client: appState.client)
            if paginator.totalCount > 0 {
                onCountChange(paginator.totalCount)
            }
        }
        .anixToast($viewModel.toast, bottomPadding: 110)
    }

    private var displayedTotal: Int {
        paginator.totalCount > 0 ? paginator.totalCount : paginator.items.count
    }

    private var filterBar: some View {
        HStack(spacing: 12) {
            Text("\(displayedTotal) всего")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(AnixColors.textSecondary)
                .lineLimit(1)

            Spacer(minLength: 8)

            Menu {
                ForEach(CommentSortType.allCases) { option in
                    Button {
                        Haptics.selection()
                        Task { await viewModel.changeSort(option, client: appState.client) }
                    } label: {
                        HStack {
                            Text(option.title)
                            if viewModel.sort == option {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "line.3.horizontal.decrease")
                        .font(.system(size: 13, weight: .semibold))
                    Text(viewModel.sort.title)
                        .font(.system(size: 13.5, weight: .medium))
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(AnixColors.textSecondaryLight)
                .padding(.horizontal, 14)
                .frame(height: 36)
                .background(AnixColors.surface, in: Capsule())
                .overlay(Capsule().strokeBorder(AnixColors.border, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Сортировка комментариев")
        }
        .padding(.horizontal, AnixLayout.horizontalPadding)
        .padding(.top, 10)
        .padding(.bottom, 6)
    }

    @ViewBuilder
    private var commentsContent: some View {
        if paginator.items.isEmpty && (paginator.isLoading || !paginator.hasLoaded) {
            VStack(spacing: 0) {
                ForEach(0..<5, id: \.self) { _ in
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
                systemImage: "bubble.left.and.bubble.right",
                title: "Нет комментариев",
                message: "Будьте первым, кто поделится мнением об этой коллекции."
            )
            .padding(.top, 40)
        } else {
            LazyVStack(spacing: 0) {
                ForEach(paginator.items) { comment in
                    CommentRowView(
                        comment: comment,
                        isOwn: appState.currentProfile?.id == comment.profile.id,
                        showsRepliesLink: false,
                        onReply: {
                            guard appState.isAuthenticated else {
                                appState.showAuthSheet = true
                                return
                            }
                            viewModel.beginReply(comment)
                        },
                        onVote: { tapped in
                            guard appState.isAuthenticated else {
                                appState.showAuthSheet = true
                                return
                            }
                            Task { await viewModel.vote(comment, tapped: tapped, client: appState.client) }
                        },
                        onEdit: {
                            viewModel.beginEdit(comment)
                        },
                        onDelete: {
                            Task { await viewModel.delete(comment, client: appState.client) }
                        },
                        onAuthorTap: {
                            if comment.profile.id > 0 {
                                onOpenProfile(comment.profile.id)
                            }
                        }
                    )
                    .onAppear {
                        Task { await paginator.loadMoreIfNeeded(current: comment, client: appState.client) }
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
