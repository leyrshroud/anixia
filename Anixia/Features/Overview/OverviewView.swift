import SwiftUI
import UIKit
import AnixCore

/// «Обзор» (`fragment_discover.xml`): Интересное, super menu, Сейчас смотрят, Обсуждаемое сегодня,
/// Коллекции недели, Комментарии недели and Рекомендации.
struct OverviewView: View {
    let reselectSignal: Int

    @EnvironmentObject private var appState: AppState
    @Environment(\.anixNavigator) private var navigator
    @Environment(\.openURL) private var openURL
    @StateObject private var viewModel = OverviewViewModel()
    @State private var showFilters = false
    @State private var toast: String?

    private let scrollTopID = "discover-top"

    var body: some View {
        VStack(spacing: 0) {
            MainHeaderBar()

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 28) {
                        Color.clear.frame(height: 0).id(scrollTopID)
                        content
                    }
                    .padding(.top, 8)
                    .padding(.bottom, appState.dockContentInset)
                }
                .scrollIndicators(.hidden)
                .refreshable {
                    await viewModel.load(client: appState.client)
                }
                .onChange(of: reselectSignal) { _ in
                    withAnimation(.easeInOut(duration: 0.3)) {
                        proxy.scrollTo(scrollTopID, anchor: .top)
                    }
                }
            }
        }
        .task {
            await viewModel.loadIfNeeded(client: appState.client)
        }
        .sheet(isPresented: $showFilters) {
            FiltersSheetView(title: "Фильтр", initial: FilterRequest(sort: .popularDesc)) { filter in
                navigator.push(.filtered(FilteredListRoute(title: "Фильтр", filter: filter)))
            }
            .environmentObject(appState)
        }
        .anixToast($toast, bottomPadding: appState.dockContentInset)
    }

    @ViewBuilder
    private var content: some View {
        if !viewModel.hasLoaded && viewModel.isLoading {
            loadingPlaceholder
        } else if let error = viewModel.errorMessage, viewModel.isEmpty {
            superMenu
            EmptyStateView.error(error) {
                Task { await viewModel.load(client: appState.client) }
            }
        } else {
            if !viewModel.interesting.isEmpty {
                interestingSection
            }
            superMenu
            if !viewModel.watching.isEmpty {
                railSection("Сейчас смотрят", releases: viewModel.watching, kind: .watching)
            }
            if !viewModel.discussing.isEmpty {
                discussingSection
            }
            if !viewModel.weeklyCollections.isEmpty {
                collectionsSection
            }
            if !viewModel.weeklyComments.isEmpty {
                commentsSection
            }
            if !viewModel.recommendations.isEmpty {
                railSection(
                    "Рекомендации",
                    subtitle: "На основе ваших оценок",
                    releases: viewModel.recommendations,
                    kind: .recommendations
                )
            }
        }
    }

    // MARK: Интересное (`item_discover_interesting.xml`)

    private var interestingSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            AnixSectionHeader("Интересное")
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(viewModel.interesting) { item in
                        Button {
                            open(item)
                        } label: {
                            InterestingCard(item: item)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, AnixLayout.horizontalPadding)
            }
        }
    }

    private func open(_ item: InterestingItem) {
        Haptics.tap()
        let action = item.action.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: action), let scheme = url.scheme?.lowercased(),
           scheme.hasPrefix("http"), !action.lowercased().contains("/release/") {
            openURL(url)
        } else if let id = item.targetReleaseId {
            navigator.push(.release(id))
        } else if let url = URL(string: action), url.scheme != nil {
            openURL(url)
        }
    }

    // MARK: Super menu (`discover_super_menu.xml`)

    private var superMenu: some View {
        HStack(alignment: .top, spacing: 0) {
            superTile("Расписание", systemImage: "calendar") {
                navigator.push(.schedule)
            }
            superTile("Коллекции", systemImage: "rectangle.stack") {
                navigator.push(.collectionsHub)
            }
            superTile("Фильтр", systemImage: "slider.horizontal.3") {
                showFilters = true
            }
            superTile("Случайное", systemImage: "dice", isLoading: viewModel.isRandomLoading) {
                Task {
                    if let id = await viewModel.randomReleaseId(client: appState.client) {
                        navigator.push(.release(id))
                    } else {
                        toast = "Не удалось получить случайный релиз"
                    }
                }
            }
            superTile("Топ", systemImage: "flame") {
                navigator.push(.filtered(FilteredListRoute(title: "Топ", filter: FilterRequest(sort: .popularDesc))))
            }
        }
        .padding(.horizontal, 8)
    }

    private func superTile(
        _ title: String,
        systemImage: String,
        isLoading: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(AnixColors.surface)
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(AnixColors.border, lineWidth: 1)
                        )
                    if isLoading {
                        ProgressView().tint(AnixColors.indicatorLabel)
                    } else {
                        Image(systemName: systemImage)
                            .font(.system(size: 20, weight: .medium))
                            .foregroundStyle(AnixColors.indicatorLabel)
                    }
                }
                .frame(width: 48, height: 48)
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(AnixColors.textBody)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    // MARK: Rails

    private func railSection(
        _ title: String,
        subtitle: String? = nil,
        releases: [Release],
        kind: DiscoverListKind
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            AnixSectionHeader(title, subtitle: subtitle, actionTitle: "Показать все") {
                navigator.push(.discoverList(kind))
            }
            ReleaseRail(releases: releases)
        }
    }

    // MARK: Обсуждаемое сегодня (`item_discover_discuss.xml`)

    private var discussingSection: some View {
        let rows = Array(viewModel.discussing.prefix(5))
        return VStack(alignment: .leading, spacing: 12) {
            AnixSectionHeader("Обсуждаемое сегодня")

            VStack(spacing: 2) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, release in
                    let isFirst = index == 0
                    let isLast = index == rows.count - 1
                    let topRadius: CGFloat = isFirst ? 18 : 4
                    let bottomRadius: CGFloat = isLast ? 18 : 4
                    let shape = CornerRadiiRectangle(
                        topLeading: topRadius,
                        topTrailing: topRadius,
                        bottomLeading: bottomRadius,
                        bottomTrailing: bottomRadius
                    )

                    discussingRow(release)
                        .background(AnixColors.card, in: shape)
                        .overlay(shape.stroke(AnixColors.border, lineWidth: 1))
                }
            }
            .padding(.horizontal, AnixLayout.horizontalPadding)
        }
    }

    private func discussingRow(_ release: Release) -> some View {
        let count = release.commentPerDayCount > 0 ? release.commentPerDayCount : release.commentCount
        let shareURL = URL(string: "https://anixart.tv/release/\(release.id)")

        return HStack(spacing: 14) {
            Button {
                Haptics.tap()
                navigator.push(.release(release.id))
            } label: {
                HStack(spacing: 14) {
                    let posterShape = RoundedRectangle(cornerRadius: 8, style: .continuous)
                    Color.clear
                        .frame(width: 48, height: 68)
                        .overlay(AsyncPosterImage(urlString: release.image))
                        .clipShape(posterShape)
                        .overlay(posterShape.strokeBorder(AnixColors.border, lineWidth: 1))

                    VStack(alignment: .leading, spacing: 3) {
                        Text(release.displayTitle)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(AnixColors.textPrimary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                        if let meta = discussingMeta(release) {
                            HStack(spacing: 4) {
                                if let episodes = meta.episodes {
                                    Text(episodes)
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(AnixColors.textSecondary)
                                }
                                if meta.episodes != nil && meta.grade != nil {
                                    Text("·")
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(AnixColors.textTertiary)
                                }
                                if let grade = meta.grade {
                                    Image(systemName: "star.fill")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(AnixColors.textSecondary)
                                    Text(grade)
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(AnixColors.textSecondary)
                                }
                                if release.isFavorite {
                                    Image(systemName: "star.fill")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(AnixColors.favoriteGold)
                                }
                            }
                            .lineLimit(1)
                        }

                        HStack(spacing: 5) {
                            Image(systemName: "bubble.left")
                                .font(.system(size: 12))
                                .foregroundStyle(AnixColors.textSecondary)
                            Text("\(count) \(Self.commentsPlural(count))")
                                .font(.system(size: 12.5))
                                .foregroundStyle(AnixColors.textSecondary)
                                .lineLimit(1)
                        }
                        .padding(.top, 2)
                    }

                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Menu {
                Button {
                    navigator.push(.release(release.id))
                } label: {
                    Label("Открыть релиз", systemImage: "play.rectangle")
                }
                Button {
                    navigator.push(.comments(CommentsRouteContext(releaseId: release.id, releaseTitle: release.displayTitle)))
                } label: {
                    Label("Комментарии", systemImage: "bubble.left")
                }
                if let shareURL {
                    ShareLink(item: shareURL) {
                        Label("Поделиться", systemImage: "square.and.arrow.up")
                    }
                }
                Button {
                    UIPasteboard.general.string = "https://anixart.tv/release/\(release.id)"
                    toast = "Ссылка скопирована"
                    Haptics.success()
                } label: {
                    Label("Скопировать ссылку", systemImage: "doc.on.doc")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(AnixColors.textSecondary)
                    .rotationEffect(.degrees(90))
                    .frame(width: 36, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Действия")
        }
        .padding(.leading, 12)
        .padding(.trailing, 4)
        .padding(.vertical, 10)
    }

    private func discussingMeta(_ release: Release) -> (episodes: String?, grade: String?)? {
        let episodes: String?
        if let total = release.episodesTotal, total > 0 {
            episodes = release.episodesReleased > 0 && release.episodesReleased < total
                ? "\(release.episodesReleased) из \(total) эп"
                : "\(total) эп"
        } else if release.episodesReleased > 0 {
            episodes = "\(release.episodesReleased) эп"
        } else {
            episodes = nil
        }

        let grade: String? = release.grade > 0 ? String(format: "%.1f", release.grade) : nil
        guard episodes != nil || grade != nil else { return nil }
        return (episodes, grade)
    }

    // MARK: Коллекции недели

    private var collectionsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            AnixSectionHeader("Коллекции недели", actionTitle: "Показать все") {
                navigator.push(.collectionsHub)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(viewModel.weeklyCollections) { collection in
                        NavigationLink(value: AppRoute.collection(collection.id)) {
                            CollectionCardView(collection: collection, width: 248)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, AnixLayout.horizontalPadding)
                .padding(.top, 8)
            }
        }
    }

    // MARK: Комментарии недели

    private var commentsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            AnixSectionHeader("Комментарии недели")
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(viewModel.weeklyComments) { comment in
                        Button {
                            if let releaseId = comment.release?.id, releaseId > 0 {
                                Haptics.tap()
                                navigator.push(.release(releaseId))
                            }
                        } label: {
                            WeeklyCommentCard(comment: comment)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, AnixLayout.horizontalPadding)
            }
        }
    }

    private var loadingPlaceholder: some View {
        VStack(alignment: .leading, spacing: 28) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(0..<2, id: \.self) { _ in
                        VStack(alignment: .leading, spacing: 8) {
                            SkeletonView(width: 300, height: 169, cornerRadius: 16)
                            SkeletonView(width: 180, height: 14, cornerRadius: 4)
                            SkeletonView(width: 240, height: 12, cornerRadius: 4)
                        }
                    }
                }
                .padding(.horizontal, AnixLayout.horizontalPadding)
            }
            .disabled(true)
            superMenu
            SkeletonView(width: 180, height: 20, cornerRadius: 6)
                .padding(.horizontal, AnixLayout.horizontalPadding)
            SkeletonRail()
        }
    }

    private static func commentsPlural(_ count: Int) -> String {
        let mod100 = abs(count) % 100
        let mod10 = mod100 % 10
        if mod100 >= 11 && mod100 <= 19 { return "комментариев" }
        switch mod10 {
        case 1: return "комментарий"
        case 2, 3, 4: return "комментария"
        default: return "комментариев"
        }
    }
}

// MARK: - Interesting banner card

/// 16:9 banner (radius 16, hairline rim) with the title & 2-line description **below** the image.
struct InterestingCard: View {
    let item: InterestingItem
    var width: CGFloat = 300

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Color.clear
                .frame(width: width, height: width * 9 / 16)
                .overlay(AsyncPosterImage(urlString: item.image))
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(AnixColors.border, lineWidth: 1)
                )

            Text(item.title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(AnixColors.textPrimary)
                .lineLimit(1)
            if !item.description.isEmpty {
                Text(HTMLText.plain(item.description))
                    .font(.system(size: 13))
                    .foregroundStyle(AnixColors.textSecondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
        }
        .frame(width: width, alignment: .leading)
        .contentShape(Rectangle())
    }
}

// MARK: - Weekly comment card (`item_comment_card.xml`)

/// Official v11 `280pt` comment card: 40pt avatar + login + «к релизу Title ›», 4-line text,
/// relative date on bottom-left and `+N` vote pill on bottom-right.
struct WeeklyCommentCard: View {
    let comment: ReleaseComment

    @State private var isRevealed = false

    private var voteLabel: String {
        comment.voteCount > 0 ? "+\(comment.voteCount)" : "\(comment.voteCount)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                AvatarView(urlString: comment.profile.avatar, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(comment.profile.login)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(AnixColors.textPrimary)
                            .lineLimit(1)
                        ProfileMarks(
                            isVerified: comment.profile.isVerified,
                            isSponsor: comment.profile.isSponsor,
                            badgeImage: comment.profile.badgeImage,
                            badgeName: comment.profile.badgeName
                        )
                    }
                    if let release = comment.release {
                        HStack(spacing: 3) {
                            Text("к релизу \(release.displayTitle)")
                                .font(.system(size: 12.5))
                                .foregroundStyle(AnixColors.textSecondary)
                                .lineLimit(1)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(AnixColors.textTertiary)
                        }
                    }
                }
                Spacer(minLength: 0)
            }

            Group {
                if comment.isSpoiler && !isRevealed {
                    Button {
                        isRevealed = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "eye.slash")
                            Text("Спойлер — нажмите, чтобы показать")
                        }
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(AnixColors.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(AnixColors.spoilerBg, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                } else {
                    Text(comment.message)
                        .font(.system(size: 14))
                        .foregroundStyle(AnixColors.textBody)
                        .lineLimit(4)
                        .multilineTextAlignment(.leading)
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)

            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Text(AnixFormat.relativeDate(comment.timestamp))
                        .font(.system(size: 12.5))
                        .foregroundStyle(AnixColors.textSecondary)
                    if comment.isEdited {
                        Image(systemName: "pencil")
                            .font(.system(size: 11))
                            .foregroundStyle(AnixColors.textTertiary)
                    }
                }
                Spacer()
                Text(voteLabel)
                    .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(CommentVoting.scoreColor(comment.voteCount))
                    .padding(.horizontal, 10)
                    .frame(height: 24)
                    .background(AnixColors.surface, in: Capsule())
            }
        }
        .padding(16)
        .frame(width: 280, height: 184, alignment: .topLeading)
        .background(AnixColors.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(AnixColors.border, lineWidth: 1)
        )
        .contentShape(Rectangle())
    }
}
