import SwiftUI
import AnixCore

/// Official Anixart v11 Release Detail screen (matches screenshots #3 & #5).
/// Keeps our existing Comments block style intact as requested.
struct ReleaseDetailView: View {
    let releaseId: Int

    @EnvironmentObject private var appState: AppState
    @StateObject private var viewModel: ReleaseDetailViewModel

    init(releaseId: Int) {
        self.releaseId = releaseId
        _viewModel = StateObject(wrappedValue: ReleaseDetailViewModel(releaseId: releaseId))
    }

    var body: some View {
        ReleaseDetailScreen(viewModel: viewModel)
            .onAppear {
                viewModel.bind(appState)
            }
            .task {
                viewModel.bind(appState)
                await viewModel.loadIfNeeded()
            }
            .onChange(of: appState.isAuthenticated) { _ in
                Task { await viewModel.refresh() }
            }
    }
}

private struct ReleaseDetailScreen: View {
    @ObservedObject var viewModel: ReleaseDetailViewModel

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.anixNavigator) private var navigator
    @Environment(\.openURL) private var openURL

    @State private var isDescriptionExpanded = false
    @State private var isFranchiseExpanded = false
    @State private var showBookmarkSheet = false
    @State private var showTitlesSheet = false
    @State private var showCollectionsSheet = false
    @State private var showVideosSheet = false
    @State private var selectedScreenshot: ScreenshotSelection?

    var body: some View {
        ZStack(alignment: .top) {
            AnixColors.background.ignoresSafeArea()

            if let release = viewModel.release {
                ScrollView {
                    VStack(spacing: 0) {
                        heroSection(release)

                        VStack(alignment: .leading, spacing: 24) {
                            // Notice banner for upcoming / special notes (screenshot #5)
                            if let note = effectiveNote(release) {
                                noticeBanner(note, release: release)
                            }

                            // Description (no header) + wrapped lowercase genre chips
                            descriptionAndGenresSection(release)

                            // Кадры
                            if !release.screenshotImages.isEmpty {
                                screenshotsSection(release)
                            }

                            // Видео bento tiles (screenshot #3)
                            if hasVideos(release) {
                                videosSection(release)
                            }

                            // Франшиза vertical timeline card (screenshot #5)
                            if !release.relatedReleases.isEmpty {
                                franchiseTimelineSection(release)
                            }

                            // Оценки и списки / Списки (connected segments)
                            ratingsAndListsSection(release)

                            // Подробности (connected rows)
                            detailsSection(release)

                            // В коллекциях / Добавить в свою коллекцию (connected 2-row card)
                            collectionsCardSection(release)

                            // Комментарии — EXACT existing style preserved
                            commentsPreviewSection(release)

                            // Рекомендуем также
                            if !release.recommendedReleases.isEmpty {
                                recommendationsSection(release)
                            }
                        }
                        .padding(.top, 16)
                        .padding(.bottom, 40)
                        .anixReadableWidth()
                    }
                }
                .ignoresSafeArea(edges: .top)
                .scrollIndicators(.hidden)
                .refreshable {
                    await viewModel.refresh()
                }
            } else if let error = viewModel.errorMessage {
                VStack(spacing: 0) {
                    Color.clear.frame(height: 80)
                    EmptyStateView.error(error) {
                        Task { await viewModel.load() }
                    }
                    Spacer()
                }
            } else {
                loadingSkeleton
            }

            floatingTopBar
        }
        .sheet(isPresented: $showBookmarkSheet) {
            BookmarkPickerSheet(
                current: viewModel.bookmark,
                onSelect: { choice in
                    showBookmarkSheet = false
                    Task { await viewModel.setBookmark(choice) }
                }
            )
            .presentationDetents([.height(420)])
            .presentationDragIndicator(.hidden)
        }
        .sheet(isPresented: $showTitlesSheet) {
            if let release = viewModel.release {
                TitlesSheet(release: release)
                    .presentationDetents([.medium])
                    .presentationDragIndicator(.hidden)
            }
        }
        .sheet(isPresented: $showCollectionsSheet) {
            if let release = viewModel.release {
                ReleaseCollectionsSheet(
                    releaseId: release.id,
                    releaseTitle: release.displayTitle,
                    onOpenCollection: { colId in
                        navigator.push(.collection(colId))
                    }
                )
                .environmentObject(appState)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.hidden)
            }
        }
        .sheet(isPresented: $showVideosSheet) {
            if let release = viewModel.release {
                ReleaseVideosSheet(
                    releaseId: release.id,
                    title: release.displayTitle,
                    banners: release.videoBanners,
                    blocks: viewModel.videoBlocks,
                    onOpenRelease: { id in
                        showVideosSheet = false
                        if id != release.id {
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                                navigator.push(.release(id))
                            }
                        }
                    }
                )
                .environmentObject(appState)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.hidden)
            }
        }
        .fullScreenCover(item: $selectedScreenshot) { selection in
            // Either a specific set (the poster) or the release's frames.
            if let shots = selection.urls ?? viewModel.release?.screenshotImages, !shots.isEmpty {
                ScreenshotViewer(urls: shots, startIndex: selection.index)
            }
        }
        .anixToast($viewModel.actionError)
    }

    // MARK: - Top floating buttons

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

            if let release = viewModel.release {
                Menu {
                    if let shareURL = URL(string: "https://anixart.tv/release/\(release.id)") {
                        ShareLink(item: shareURL) {
                            Label("Поделиться", systemImage: "square.and.arrow.up")
                        }
                    }
                    Button {
                        showCollectionsSheet = true
                    } label: {
                        Label("Коллекции", systemImage: "rectangle.stack")
                    }
                    Button {
                        navigator.push(.comments(CommentsRouteContext(releaseId: release.id, releaseTitle: release.displayTitle)))
                    } label: {
                        Label("Комментарии", systemImage: "bubble.left")
                    }
                    if !viewModel.isUpcoming {
                        Button {
                            navigator.push(.episodes(EpisodesRouteContext(viewModel: viewModel, initialStep: .voiceovers)))
                        } label: {
                            Label("Выбрать озвучку", systemImage: "waveform")
                        }
                    }
                    if !release.screenshotImages.isEmpty {
                        Button {
                            selectedScreenshot = ScreenshotSelection(index: 0)
                        } label: {
                            Label("Скриншоты", systemImage: "photo.on.rectangle")
                        }
                    }
                } label: {
                    FloatingSquircleIcon(systemName: "ellipsis")
                }
                .accessibilityLabel("Ещё")
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
    }

    // MARK: - Hero (Screenshots #3 & #5)

    private func heroSection(_ release: Release) -> some View {
        ZStack(alignment: .top) {
            Color.clear
                .frame(height: 390)
                .frame(maxWidth: .infinity)
                .overlay(
                    AsyncPosterImage(
                        urlString: release.image,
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

            VStack(spacing: 0) {
                Color.clear.frame(height: 78)

                let posterShape = RoundedRectangle(cornerRadius: 30, style: .continuous)
                Color.clear
                    .frame(width: 200, height: 300)
                    .overlay(AsyncPosterImage(urlString: release.image))
                    .clipShape(posterShape)
                    .overlay(posterShape.strokeBorder(AnixColors.border, lineWidth: 1))
                    .shadow(color: .black.opacity(0.35), radius: 14, x: 0, y: 6)
                    .contentShape(posterShape)
                    .onTapGesture {
                        guard !release.image.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                        Haptics.tap()
                        selectedScreenshot = ScreenshotSelection(index: 0, urls: [release.image])
                    }
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel("Открыть постер на весь экран")
                    .padding(.bottom, 16)

                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(release.displayTitle)
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(AnixColors.textPrimary)
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                    if let age = release.ageRatingDisplay {
                        AgeRatingBadge(title: age)
                            .alignmentGuide(.firstTextBaseline) { d in d[.bottom] - 2 }
                    }
                }
                .padding(.horizontal, 20)

                if !release.titleOriginal.isEmpty || !release.titleAlt.isEmpty {
                    Button {
                        Haptics.tap()
                        showTitlesSheet = true
                    } label: {
                        HStack(spacing: 4) {
                            Text(release.titleOriginal.isEmpty ? release.titleAlt : release.titleOriginal)
                                .font(.system(size: 14))
                                .foregroundStyle(AnixColors.textSecondary)
                                .lineLimit(1)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(AnixColors.textTertiary)
                        }
                        .padding(.horizontal, 24)
                        .padding(.top, 5)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                // Adaptive facts row
                factsRow(release)
                    .padding(.top, 14)
                    .padding(.horizontal, AnixLayout.horizontalPadding)

                // Watch button / «Скоро» pill
                watchControl(release)
                    .padding(.top, 16)
                    .padding(.horizontal, AnixLayout.horizontalPadding)

                // 4 equal action tiles
                actionTiles(release)
                    .padding(.top, 12)
                    .padding(.horizontal, AnixLayout.horizontalPadding)
            }
        }
    }

    @ViewBuilder
    private func factsRow(_ release: Release) -> some View {
        if viewModel.isUpcoming || (release.voteCount == 0 && release.episodesReleased == 0) {
            VStack(spacing: 2) {
                Text(seasonYearFactValue(release))
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(AnixColors.textPrimary)
                Text(release.category?.name.lowercased() ?? "сериал")
                    .font(.system(size: 12.5))
                    .foregroundStyle(AnixColors.textSecondary)
            }
            .frame(maxWidth: .infinity)
        } else {
            HStack(spacing: 0) {
                VStack(spacing: 2) {
                    HStack(spacing: 3) {
                        Text(release.grade > 0 ? AnixFormat.grade(release.grade) : "—")
                            .font(.system(size: 15, weight: .bold).monospacedDigit())
                            .foregroundStyle(AnixColors.textPrimary)
                        if release.grade > 0 {
                            Image(systemName: "star.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(viewModel.myVote > 0 ? AnixColors.favoriteGold : AnixColors.textPrimary)
                        }
                    }
                    Text(release.voteCount > 0 ? "\(AnixFormat.compact(release.voteCount)) оценок" : "Нет оценок")
                        .font(.system(size: 12))
                        .foregroundStyle(AnixColors.textSecondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)

                Rectangle()
                    .fill(AnixColors.separator)
                    .frame(width: 1, height: 32)

                VStack(spacing: 2) {
                    Text(episodesFactValue(release))
                        .font(.system(size: 15, weight: .bold).monospacedDigit())
                        .foregroundStyle(AnixColors.textPrimary)
                        .lineLimit(1)
                    Text(release.duration > 0 ? "эп. по \(release.duration) мин" : "серий")
                        .font(.system(size: 12))
                        .foregroundStyle(AnixColors.textSecondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)

                Rectangle()
                    .fill(AnixColors.separator)
                    .frame(width: 1, height: 32)

                VStack(spacing: 2) {
                    Text(seasonYearFactValue(release))
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(AnixColors.textPrimary)
                        .lineLimit(1)
                    Text(categoryStatusFact(release))
                        .font(.system(size: 12))
                        .foregroundStyle(AnixColors.textSecondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func episodesFactValue(_ release: Release) -> String {
        let statusKind = release.status?.kind ?? ReleaseStatusKind(rawValue: release.statusId) ?? .unknown
        if let total = release.episodesTotal, total > 0 {
            return release.episodesReleased > 0 && release.episodesReleased < total
                ? "\(release.episodesReleased) из \(total)"
                : "\(total) эп."
        }
        if statusKind == .airing {
            return "\(release.episodesReleased) из ?"
        }
        if release.episodesReleased > 0 {
            return "\(release.episodesReleased) эп."
        }
        return "—"
    }

    private func seasonYearFactValue(_ release: Release) -> String {
        let season = release.seasonDisplayName
        if let season, !release.year.isEmpty { return "\(season) \(release.year)" }
        if !release.year.isEmpty { return release.year }
        if let season { return season }
        return "—"
    }

    private func categoryStatusFact(_ release: Release) -> String {
        let cat = release.category?.name.lowercased() ?? ""
        let status = release.statusFactText
        if !cat.isEmpty && !status.isEmpty { return "\(cat) · \(status)" }
        return !cat.isEmpty ? cat : (status.isEmpty ? "релиз" : status)
    }

    // MARK: - Watch Control (Exact Official Behavior!)

    @ViewBuilder
    private func watchControl(_ release: Release) -> some View {
        if viewModel.isUpcoming {
            // Official upcoming button: dark pill «⏱ Скоро»
            Button {
                Haptics.tap()
                if let note = effectiveNote(release) {
                    viewModel.actionError = HTMLText.plain(note)
                } else {
                    viewModel.actionError = "Релиз ещё не вышел"
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "clock")
                        .font(.system(size: 16, weight: .medium))
                    Text("Скоро")
                        .font(.system(size: 16, weight: .semibold))
                }
                .foregroundStyle(AnixColors.textPrimary)
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .background(AnixColors.surface, in: Capsule())
                .overlay(Capsule().strokeBorder(AnixColors.border, lineWidth: 1))
            }
            .buttonStyle(.plain)
        } else {
            VStack(spacing: 0) {
                Button {
                    Haptics.tap()
                    handleWatchButtonTap(release)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 15, weight: .bold))
                        Text(viewModel.hasStartedWatching ? "Продолжить" : "Смотреть")
                            .font(.system(size: 16, weight: .semibold))
                    }
                    .foregroundStyle(AnixColors.watchButtonFg)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background(AnixColors.watchButtonBg, in: Capsule())
                    .contentShape(Capsule())
                    .opacity(release.isPlayDisabled ? 0.5 : 1)
                }
                .buttonStyle(.plain)
                .disabled(release.isPlayDisabled)
                .zIndex(1)

                if let caption = watchStripCaption(release) {
                    Button {
                        Haptics.tap()
                        handleStripTap(release)
                    } label: {
                        HStack(spacing: 8) {
                            if caption.isNew {
                                Text("Новая")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(AnixColors.watchButtonFg)
                                    .padding(.horizontal, 8)
                                    .frame(height: 20)
                                    .background(AnixColors.watchButtonBg, in: Capsule())
                            }
                            Text(caption.text)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(AnixColors.textBody)
                                .lineLimit(1)
                        }
                        .padding(.top, 22)
                        .padding(.bottom, 10)
                        .padding(.horizontal, 14)
                        .frame(maxWidth: .infinity)
                        .background(
                            AnixColors.watchStripBg,
                            in: CornerRadiiRectangle(topLeading: 0, topTrailing: 0, bottomLeading: 18, bottomTrailing: 18)
                        )
                        .padding(.top, -16)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    /// Official Anixart behavior:
    /// - If user has already started watching (local progress or server lastViewEpisode): resume immediately!
    /// - Otherwise: push `EpisodesView` at Step 1 («Выберите вариант») so they pick their voiceover/subtitles.
    private func handleWatchButtonTap(_ release: Release) {
        if let local = viewModel.localProgress {
            Task {
                do {
                    try await appState.resumeWatchProgress(local)
                } catch {
                    navigator.push(.episodes(EpisodesRouteContext(viewModel: viewModel, initialStep: .episodes)))
                }
            }
            return
        }
        if release.lastViewEpisode != nil && viewModel.canPlay {
            viewModel.play()
            return
        }
        navigator.push(.episodes(EpisodesRouteContext(viewModel: viewModel, initialStep: .voiceovers)))
    }

    /// Tapping the «Новая» update strip jumps directly to that voiceover's episode list.
    private func handleStripTap(_ release: Release) {
        if let update = release.episodeLastUpdate, update.lastEpisodeTypeUpdateId > 0 {
            Task {
                _ = await viewModel.selectVoiceoverById(
                    update.lastEpisodeTypeUpdateId,
                    preferredSourceId: update.lastEpisodeSourceUpdateId > 0 ? update.lastEpisodeSourceUpdateId : nil
                )
                navigator.push(.episodes(EpisodesRouteContext(viewModel: viewModel, initialStep: .episodes)))
            }
        } else {
            navigator.push(.episodes(EpisodesRouteContext(viewModel: viewModel, initialStep: .episodes)))
        }
    }

    private func watchStripCaption(_ release: Release) -> (isNew: Bool, text: String)? {
        if let update = release.episodeLastUpdate {
            let ep = update.lastEpisodeUpdateName.isEmpty ? "Новая серия" : update.lastEpisodeUpdateName
            var voice = update.lastEpisodeTypeUpdateName
            if !update.lastEpisodeSourceUpdateName.isEmpty {
                voice += voice.isEmpty ? update.lastEpisodeSourceUpdateName : " (\(update.lastEpisodeSourceUpdateName))"
            }
            return (true, voice.isEmpty ? ep : "\(ep) · \(voice)")
        }
        if let progress = viewModel.localProgress {
            let ep = progress.episodeName.isEmpty ? "\(progress.episodePosition) серия" : progress.episodeName
            return (false, "\(ep) · \(progress.voiceoverName)")
        }
        return nil
    }

    // MARK: - 4 Equal Action Tiles (Bookmark icon matches screenshots #3 & #5!)

    private func actionTiles(_ release: Release) -> some View {
        let bm = viewModel.bookmark
        let fav = viewModel.isFavorite
        let favCount = max(viewModel.favoriteCount, release.favoriteCount)
        let commentCount = max(viewModel.commentsTotalCount, release.commentCount)

        return HStack(spacing: 8) {
            actionTile(
                icon: bm != nil ? bm!.systemImage : "plus",
                label: bm?.title ?? "В список",
                fill: bm?.tileFill ?? AnixColors.tile,
                iconColor: bm?.tileIconColor ?? AnixColors.textSecondaryLight,
                labelColor: bm?.tileLabelColor ?? AnixColors.textSecondaryLight
            ) {
                showBookmarkSheet = true
            }

            actionTile(
                icon: fav ? "bookmark.fill" : "bookmark",
                label: favCount > 0 ? spacedInt(favCount) : "Избранное",
                fill: fav ? Color(hex: "#3DDB9D39") : AnixColors.tile,
                iconColor: fav ? AnixColors.favoriteGold : AnixColors.textSecondaryLight,
                labelColor: fav ? Color(hex: "#F8DDA6") : AnixColors.textSecondaryLight
            ) {
                Task { await viewModel.toggleFavorite() }
            }

            actionTile(
                icon: "bubble.left",
                label: commentCount > 0 ? spacedInt(commentCount) : "Отзывы",
                fill: AnixColors.tile,
                iconColor: AnixColors.textSecondaryLight,
                labelColor: AnixColors.textSecondaryLight
            ) {
                navigator.push(.comments(CommentsRouteContext(releaseId: release.id, releaseTitle: release.displayTitle)))
            }

            actionTile(
                icon: "plus.square.on.square",
                label: "В коллекцию",
                fill: AnixColors.tile,
                iconColor: AnixColors.textSecondaryLight,
                labelColor: AnixColors.textSecondaryLight
            ) {
                showCollectionsSheet = true
            }
        }
    }

    private func actionTile(
        icon: String,
        label: String,
        fill: Color,
        iconColor: Color,
        labelColor: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(iconColor)
                Text(label)
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(labelColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity)
            .frame(height: 64)
            .background(fill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(AnixColors.border, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Notice Banner (`item_release_notice.xml`, screenshot #5)

    private func effectiveNote(_ release: Release) -> String? {
        if let note = release.note?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty {
            return note
        }
        if let rest = release.restrictionNote?.trimmingCharacters(in: .whitespacesAndNewlines), !rest.isEmpty {
            return rest
        }
        return nil
    }

    private func noticeBanner(_ text: String, release: Release) -> some View {
        let bgColor = release.noteBackgroundColorDark.isEmpty
            ? Color(hex: "#1E1E20")
            : Color(hex: release.noteBackgroundColorDark)
        let fgColor = release.noteTextColorDark.isEmpty
            ? AnixColors.textBody
            : Color(hex: release.noteTextColorDark)
        // Notes come as HTML (`<br>`, `<b>`, links) — render it, links stay tappable.
        return Text(FeedHTML.attributedString(
            from: text,
            fontSize: 15,
            textColor: fgColor,
            linkColor: AnixColors.verifiedBlue
        ))
            .tint(AnixColors.verifiedBlue)
            .lineSpacing(3)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(bgColor, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(AnixColors.border, lineWidth: 1)
            )
            .padding(.horizontal, AnixLayout.horizontalPadding)
    }

    // MARK: - Description (NO title header) + Wrapped Genre Chips

    private func descriptionAndGenresSection(_ release: Release) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if !release.description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(HTMLText.plain(release.description))
                        .font(.system(size: 15))
                        .foregroundStyle(AnixColors.textBody)
                        .lineSpacing(3)
                        .lineLimit(isDescriptionExpanded ? nil : 4)
                    Button {
                        Haptics.tap()
                        withAnimation(.easeInOut(duration: 0.2)) {
                            isDescriptionExpanded.toggle()
                        }
                    } label: {
                        Text(isDescriptionExpanded ? "свернуть" : "ещё")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(AnixColors.textPrimary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, AnixLayout.horizontalPadding)
            }

            if !release.genreList.isEmpty {
                FlowStack(horizontalSpacing: 8, verticalSpacing: 8) {
                    ForEach(release.genreList, id: \.self) { genre in
                        Button {
                            Haptics.tap()
                            let filter = FilterRequest(sort: .popularDesc, genres: [genre])
                            navigator.push(.filtered(FilteredListRoute(title: genre, filter: filter)))
                        } label: {
                            Text(genre.lowercased())
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(AnixColors.textBody)
                                .padding(.horizontal, 12)
                                .frame(height: 30)
                                .overlay(
                                    Capsule().strokeBorder(AnixColors.chipBorder, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, AnixLayout.horizontalPadding)
            }
        }
    }

    // MARK: - Кадры

    private func screenshotsSection(_ release: Release) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            AnixSectionHeader("Кадры", count: release.screenshotImages.count)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    ForEach(Array(release.screenshotImages.enumerated()), id: \.offset) { idx, shot in
                        Button {
                            Haptics.tap()
                            selectedScreenshot = ScreenshotSelection(index: idx)
                        } label: {
                            Color.clear
                                .frame(width: 240, height: 135)
                                .overlay(AsyncPosterImage(urlString: shot))
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .strokeBorder(AnixColors.border, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, AnixLayout.horizontalPadding)
            }
        }
    }

    // MARK: - Видео Bento Tiles (Screenshot #3)

    private func hasVideos(_ release: Release) -> Bool {
        !release.videoBanners.isEmpty || !viewModel.videoBlocks.isEmpty
    }

    private func videosSection(_ release: Release) -> some View {
        let tiles: [(title: String, image: String, url: String)] = {
            if !release.videoBanners.isEmpty {
                return release.videoBanners.prefix(4).map { ($0.name, $0.image, $0.value) }
            }
            return viewModel.videoBlocks.prefix(4).compactMap { block in
                guard let first = block.videos.first else { return nil }
                return (block.categoryName.isEmpty ? first.title : block.categoryName, first.image, first.url)
            }
        }()

        return VStack(alignment: .leading, spacing: 12) {
            AnixSectionHeader("Видео", actionTitle: "Показать все") {
                showVideosSheet = true
            }

            if let first = tiles.first {
                VStack(spacing: 10) {
                    videoTile(title: first.title, image: first.image, url: first.url, height: 192)

                    if tiles.count > 1 {
                        HStack(spacing: 10) {
                            ForEach(Array(tiles.dropFirst().prefix(2).enumerated()), id: \.offset) { _, tile in
                                videoTile(title: tile.title, image: tile.image, url: tile.url, height: 104)
                            }
                        }
                    }
                }
                .padding(.horizontal, AnixLayout.horizontalPadding)
            }
        }
    }

    private func videoTile(title: String, image: String, url: String, height: CGFloat) -> some View {
        Button {
            Haptics.tap()
            if let link = URL(string: url), link.scheme?.hasPrefix("http") == true {
                openURL(link)
            } else {
                showVideosSheet = true
            }
        } label: {
            let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
            ZStack(alignment: .bottomLeading) {
                Color.clear
                    .frame(maxWidth: .infinity)
                    .frame(height: height)
                    .overlay(AsyncPosterImage(urlString: image))

                LinearGradient(
                    colors: [.clear, .black.opacity(0.75)],
                    startPoint: .center,
                    endPoint: .bottom
                )

                HStack(spacing: 6) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 12, weight: .bold))
                    Text(title)
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(.white)
                .padding(12)
            }
            .frame(height: height)
            .clipShape(shape)
            .overlay(shape.strokeBorder(AnixColors.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Франшиза Vertical Timeline Card (Screenshot #5)

    private func franchiseTimelineSection(_ release: Release) -> some View {
        let all = release.relatedReleases
        let visible = isFranchiseExpanded ? all : Array(all.prefix(3))
        let hasMore = all.count > 3 && !isFranchiseExpanded

        return VStack(alignment: .leading, spacing: 12) {
            AnixSectionHeader("Франшиза", count: max(release.relatedCount, all.count))

            VStack(spacing: 0) {
                ForEach(Array(visible.enumerated()), id: \.element.id) { idx, item in
                    let isFirst = idx == 0
                    let isLast = idx == visible.count - 1 && !hasMore
                    NavigationLink(value: AppRoute.release(item.id)) {
                        HStack(spacing: 0) {
                            // Vertical timeline rail + dot
                            ZStack {
                                VStack(spacing: 0) {
                                    Rectangle()
                                        .fill(isFirst ? Color.clear : AnixColors.separator)
                                        .frame(width: 2)
                                    Rectangle()
                                        .fill(isLast ? Color.clear : AnixColors.separator)
                                        .frame(width: 2)
                                }
                                Circle()
                                    .fill(item.id == release.id ? AnixColors.textPrimary : AnixColors.textSecondary)
                                    .frame(width: item.id == release.id ? 9 : 6, height: item.id == release.id ? 9 : 6)
                            }
                            .frame(width: 34, height: 92)

                            AsyncPosterImage(urlString: item.image)
                                .frame(width: 48, height: 72)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(AnixColors.border, lineWidth: 1)
                                )

                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.displayTitle)
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(AnixColors.textPrimary)
                                    .lineLimit(2)
                                let meta = [item.category?.name, item.year.isEmpty ? nil : item.year].compactMap { $0 }.joined(separator: " · ")
                                if !meta.isEmpty {
                                    Text(meta)
                                        .font(.system(size: 13))
                                        .foregroundStyle(AnixColors.textSecondary)
                                }
                            }
                            .padding(.leading, 14)
                            .frame(maxWidth: .infinity, alignment: .leading)

                            Image(systemName: "chevron.right")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(AnixColors.textTertiary)
                                .padding(.trailing, 14)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                if hasMore {
                    Button {
                        Haptics.tap()
                        withAnimation(.easeInOut(duration: 0.2)) {
                            isFranchiseExpanded = true
                        }
                    } label: {
                        HStack(spacing: 0) {
                            VStack(spacing: 0) {
                                Rectangle().fill(AnixColors.separator).frame(width: 2)
                                Color.clear
                            }
                            .frame(width: 34, height: 48)

                            Text("Все \(max(release.relatedCount, all.count)) \(AnixFormat.plural(max(release.relatedCount, all.count), "часть", "части", "частей"))")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(AnixColors.textPrimary)
                                .frame(maxWidth: .infinity, alignment: .leading)

                            Image(systemName: "chevron.right")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(AnixColors.textSecondary)
                                .padding(.trailing, 14)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 6)
            .background(AnixColors.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(AnixColors.border, lineWidth: 1)
            )
            .padding(.horizontal, AnixLayout.horizontalPadding)
        }
    }

    // MARK: - Оценки и списки / Списки (Connected Segments — Screenshots #3 & #5)

    private func ratingsAndListsSection(_ release: Release) -> some View {
        let hasVotes = release.voteCount > 0 && !viewModel.isUpcoming
        let counts = [
            (5, release.vote5Count),
            (4, release.vote4Count),
            (3, release.vote3Count),
            (2, release.vote2Count),
            (1, release.vote1Count),
        ]
        let maxVote = max(counts.map(\.1).max() ?? 1, 1)
        let listTotal = release.watchingCount + release.planCount + release.completedCount + release.holdOnCount + release.droppedCount

        return VStack(alignment: .leading, spacing: 12) {
            AnixSectionHeader(hasVotes ? "Оценки и списки" : "Списки")

            VStack(spacing: 2) {
                if hasVotes {
                    // Segment 1: Large split grade + 5-to-1 bars
                    HStack(alignment: .center, spacing: 20) {
                        VStack(alignment: .leading, spacing: 4) {
                            splitGradeText(release.grade)
                            Text("\(spacedInt(release.voteCount)) оценок")
                                .font(.system(size: 13))
                                .foregroundStyle(AnixColors.textSecondary)
                                .lineLimit(1)
                        }
                        .frame(minWidth: 88, alignment: .leading)

                        VStack(spacing: 5) {
                            ForEach(counts, id: \.0) { star, count in
                                HStack(spacing: 8) {
                                    Text("\(star)")
                                        .font(.system(size: 12.5, weight: .medium).monospacedDigit())
                                        .foregroundStyle(AnixColors.textSecondary)
                                        .frame(width: 10)
                                    GeometryReader { geo in
                                        ZStack(alignment: .leading) {
                                            Capsule().fill(Color.white.opacity(0.10))
                                            Capsule()
                                                .fill(AnixColors.textBody)
                                                .frame(width: count > 0 ? max(4, geo.size.width * CGFloat(count) / CGFloat(maxVote)) : 0)
                                        }
                                    }
                                    .frame(height: 6)
                                }
                            }
                        }
                    }
                    .padding(16)
                    .background(
                        AnixColors.card,
                        in: CornerRadiiRectangle(topLeading: 16, topTrailing: 16, bottomLeading: 4, bottomTrailing: 4)
                    )

                    // Segment 2: Interactive inline «Ваша оценка» + 5 stars
                    HStack {
                        Text("Ваша оценка")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(AnixColors.textPrimary)
                        Spacer()
                        HStack(spacing: 10) {
                            ForEach(1...5, id: \.self) { star in
                                Button {
                                    Haptics.selection()
                                    let next = viewModel.myVote == star ? 0 : star
                                    Task { await viewModel.vote(next) }
                                } label: {
                                    Image(systemName: star <= viewModel.myVote ? "star.fill" : "star")
                                        .font(.system(size: 20))
                                        .foregroundStyle(star <= viewModel.myVote ? AnixColors.favoriteGold : AnixColors.textSecondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .frame(height: 54)
                    .background(AnixColors.card, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                }

                // Final segment: «В списках у людей»
                if listTotal > 0 {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("В списках у людей")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(AnixColors.textPrimary)
                            Spacer()
                            Text(AnixFormat.compact(listTotal))
                                .font(.system(size: 14, weight: .medium).monospacedDigit())
                                .foregroundStyle(AnixColors.textSecondary)
                        }

                        // Horizontal 5-color bar
                        AnixListDistributionBar(
                            watching: release.watchingCount,
                            inPlans: release.planCount,
                            completed: release.completedCount,
                            holdOn: release.holdOnCount,
                            dropped: release.droppedCount,
                            showsLegend: false
                        )

                        // Only non-zero statuses in compact 2-column legend
                        let nonZero: [(BookmarkType, Int)] = [
                            (.watching, release.watchingCount),
                            (.inPlans, release.planCount),
                            (.completed, release.completedCount),
                            (.holdOn, release.holdOnCount),
                            (.dropped, release.droppedCount),
                        ].filter { $0.1 > 0 }

                        LazyVGrid(
                            columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
                            alignment: .leading,
                            spacing: 8
                        ) {
                            ForEach(nonZero, id: \.0.rawValue) { type, count in
                                HStack(spacing: 6) {
                                    Circle().fill(type.chartColor).frame(width: 7, height: 7)
                                    Text("\(type.title) \(AnixFormat.compact(count))")
                                        .font(.system(size: 13))
                                        .foregroundStyle(AnixColors.textSecondary)
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    .padding(16)
                    .background(
                        AnixColors.card,
                        in: CornerRadiiRectangle(
                            topLeading: hasVotes ? 4 : 16,
                            topTrailing: hasVotes ? 4 : 16,
                            bottomLeading: 16,
                            bottomTrailing: 16
                        )
                    )
                }
            }
            .padding(.horizontal, AnixLayout.horizontalPadding)
        }
    }

    private func splitGradeText(_ grade: Double) -> some View {
        let formatted = String(format: "%.2f", grade).replacingOccurrences(of: ".", with: ",")
        let mainPart = String(formatted.dropLast())
        let tailDigit = String(formatted.suffix(1))
        return HStack(alignment: .lastTextBaseline, spacing: 1) {
            Text(mainPart)
                .font(.system(size: 36, weight: .bold).monospacedDigit())
                .foregroundStyle(AnixColors.textPrimary)
            Text(tailDigit)
                .font(.system(size: 20, weight: .bold).monospacedDigit())
                .foregroundStyle(AnixColors.textSecondaryLight)
        }
    }

    // MARK: - Подробности (Connected Rows — Screenshots #3 & #5)

    private func detailsSection(_ release: Release) -> some View {
        let rows = buildDetailRows(release)
        return Group {
            if !rows.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    AnixSectionHeader("Подробности")

                    VStack(spacing: 2) {
                        ForEach(Array(rows.enumerated()), id: \.offset) { idx, row in
                            let isFirst = idx == 0
                            let isLast = idx == rows.count - 1
                            HStack(alignment: .center, spacing: 12) {
                                Text(row.label)
                                    .font(.system(size: 14.5))
                                    .foregroundStyle(AnixColors.textSecondary)
                                Spacer(minLength: 12)
                                if let action = row.action {
                                    Button {
                                        Haptics.tap()
                                        action()
                                    } label: {
                                        Text(row.value)
                                            .font(.system(size: 14.5, weight: .medium))
                                            .foregroundStyle(AnixColors.textPrimary)
                                            .underline()
                                            .multilineTextAlignment(.trailing)
                                    }
                                    .buttonStyle(.plain)
                                } else {
                                    Text(row.value)
                                        .font(.system(size: 14.5, weight: .medium))
                                        .foregroundStyle(AnixColors.textPrimary)
                                        .multilineTextAlignment(.trailing)
                                }
                            }
                            .padding(.horizontal, 16)
                            .frame(minHeight: 50)
                            .background(
                                AnixColors.card,
                                in: CornerRadiiRectangle(
                                    topLeading: isFirst ? 16 : 4,
                                    topTrailing: isFirst ? 16 : 4,
                                    bottomLeading: isLast ? 16 : 4,
                                    bottomTrailing: isLast ? 16 : 4
                                )
                            )
                        }
                    }
                    .padding(.horizontal, AnixLayout.horizontalPadding)
                }
            }
        }
    }

    private struct DetailRowData {
        let label: String
        let value: String
        var action: (() -> Void)? = nil
    }

    private func buildDetailRows(_ release: Release) -> [DetailRowData] {
        var rows: [DetailRowData] = []
        if !release.country.isEmpty {
            let val = release.countryFlagEmoji.map { "\($0) \(release.country)" } ?? release.country
            rows.append(DetailRowData(label: "Страна", value: val))
        }
        let seasonYear = seasonYearFactValue(release)
        if seasonYear != "—" {
            rows.append(DetailRowData(label: "Сезон", value: seasonYear))
        }
        let epText = episodesFactValue(release)
        if epText != "—" {
            let fullEp = release.duration > 0 ? "\(epText) эп. по ~\(release.duration) мин." : "\(epText) эп."
            rows.append(DetailRowData(label: "Эпизоды", value: fullEp))
        }
        let cat = release.category?.name ?? "Сериал"
        if let schedule = release.broadcastScheduleText, !release.isAnnouncedRelease {
            rows.append(DetailRowData(label: "Выход", value: "\(cat), выходит \(schedule)"))
        } else if !release.statusFactText.isEmpty {
            rows.append(DetailRowData(label: "Выход", value: "\(cat), \(release.statusFactText)"))
        }
        if !release.studio.isEmpty {
            let studio = release.studio
            rows.append(DetailRowData(label: "Студия", value: studio) {
                let filter = FilterRequest(studio: studio, sort: .popularDesc)
                navigator.push(.filtered(FilteredListRoute(title: studio, filter: filter)))
            })
        }
        if !release.director.isEmpty {
            rows.append(DetailRowData(label: "Режиссёр", value: release.director))
        }
        if !release.author.isEmpty {
            rows.append(DetailRowData(label: "Автор оригинала", value: release.author))
        }
        if !release.source.isEmpty {
            rows.append(DetailRowData(label: "Первоисточник", value: release.source.lowercased()))
        }
        return rows
    }

    // MARK: - В коллекциях / Добавить в свою коллекцию (Screenshots #3 & #5)

    private func collectionsCardSection(_ release: Release) -> some View {
        VStack(spacing: 2) {
            Button {
                Haptics.tap()
                showCollectionsSheet = true
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("В коллекциях")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(AnixColors.textPrimary)
                        Text("\(release.collectionCount) \(AnixFormat.plural(release.collectionCount, "коллекция", "коллекции", "коллекций"))")
                            .font(.system(size: 13))
                            .foregroundStyle(AnixColors.textSecondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(AnixColors.textSecondary)
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 60)
                .background(
                    AnixColors.card,
                    in: CornerRadiiRectangle(topLeading: 16, topTrailing: 16, bottomLeading: 4, bottomTrailing: 4)
                )
            }
            .buttonStyle(.plain)

            Button {
                Haptics.tap()
                showCollectionsSheet = true
            } label: {
                HStack {
                    Text("Добавить в свою коллекцию")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(AnixColors.textPrimary)
                    Spacer()
                    Image(systemName: "plus")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(AnixColors.textSecondaryLight)
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 52)
                .background(
                    AnixColors.card,
                    in: CornerRadiiRectangle(topLeading: 4, topTrailing: 4, bottomLeading: 16, bottomTrailing: 16)
                )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, AnixLayout.horizontalPadding)
    }

    // MARK: - Комментарии Preview (EXACT existing style kept!)

    private func commentsPreviewSection(_ release: Release) -> some View {
        let count = max(viewModel.commentsTotalCount, release.commentCount)
        return VStack(alignment: .leading, spacing: 10) {
            AnixSectionHeader("Комментарии", count: count, actionTitle: "Все") {
                navigator.push(.comments(CommentsRouteContext(releaseId: release.id, releaseTitle: release.displayTitle)))
            }

            Button {
                Haptics.tap()
                navigator.push(.comments(CommentsRouteContext(releaseId: release.id, releaseTitle: release.displayTitle, focusComposer: true)))
            } label: {
                HStack(spacing: 10) {
                    AvatarView(urlString: appState.currentProfile?.avatar ?? "", size: 32)
                    Text("Написать комментарий...")
                        .font(.system(size: 14.5))
                        .foregroundStyle(AnixColors.textTertiary)
                    Spacer()
                    Image(systemName: "paperplane")
                        .font(.system(size: 15))
                        .foregroundStyle(AnixColors.textSecondary)
                }
                .padding(.horizontal, 12)
                .frame(height: 48)
                .background(AnixColors.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(AnixColors.border, lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .padding(.horizontal, AnixLayout.horizontalPadding)

            if viewModel.isLoadingComments && viewModel.previewComments.isEmpty {
                VStack(spacing: 0) {
                    ForEach(0..<3, id: \.self) { _ in
                        SkeletonCommentRow()
                    }
                }
            } else if viewModel.previewComments.isEmpty {
                Text("Пока нет комментариев — станьте первым!")
                    .font(.system(size: 14))
                    .foregroundStyle(AnixColors.textSecondary)
                    .padding(.horizontal, AnixLayout.horizontalPadding)
                    .padding(.vertical, 8)
            } else {
                VStack(spacing: 0) {
                    ForEach(viewModel.previewComments) { comment in
                        CommentRowView(
                            comment: comment,
                            isOwn: appState.currentProfile?.id == comment.profile.id,
                            messageLineLimit: 5,
                            onReply: {
                                navigator.push(.replies(RepliesRouteContext(parent: comment, releaseId: release.id)))
                            },
                            onVote: { tapped in
                                Task { await viewModel.votePreviewComment(comment, tapped: tapped) }
                            },
                            onDelete: {
                                Task { await viewModel.deletePreviewComment(comment) }
                            },
                            onShowReplies: {
                                navigator.push(.replies(RepliesRouteContext(parent: comment, releaseId: release.id)))
                            },
                            onAuthorTap: {
                                if comment.profile.id > 0 {
                                    navigator.push(.profile(comment.profile.id))
                                }
                            }
                        )
                        CommentDivider()
                    }
                }
                .background(AnixColors.composer, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(AnixColors.border, lineWidth: 1)
                )
                .padding(.horizontal, AnixLayout.horizontalPadding)

                AnixFilledButton(
                    count > 0 ? "Показать все комментарии (\(AnixFormat.compact(count)))" : "Открыть комментарии",
                    systemImage: "bubble.left.and.bubble.right",
                    kind: .tonal,
                    height: 44
                ) {
                    navigator.push(.comments(CommentsRouteContext(releaseId: release.id, releaseTitle: release.displayTitle)))
                }
                .padding(.horizontal, AnixLayout.horizontalPadding)
                .padding(.top, 4)
            }
        }
    }

    // MARK: - Рекомендуем также

    private func recommendationsSection(_ release: Release) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            AnixSectionHeader("Рекомендуем также")
            ReleaseRail(releases: release.recommendedReleases)
        }
    }

    // MARK: - Loading Skeleton

    private var loadingSkeleton: some View {
        VStack(spacing: 18) {
            Color.clear.frame(height: 78)
            SkeletonView(width: 200, height: 300, cornerRadius: 30)
            SkeletonView(width: 240, height: 22, cornerRadius: 6)
            SkeletonView(width: 160, height: 14, cornerRadius: 4)
            SkeletonView(height: 48, cornerRadius: 24)
                .padding(.horizontal, AnixLayout.horizontalPadding)
            HStack(spacing: 8) {
                ForEach(0..<4, id: \.self) { _ in
                    SkeletonView(height: 64, cornerRadius: 16)
                }
            }
            .padding(.horizontal, AnixLayout.horizontalPadding)
            Spacer()
        }
    }

    private func spacedInt(_ value: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.groupingSeparator = " "
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }
}

// MARK: - Supporting Views & Sheets

struct StarsView: View {
    let rating: Double
    var size: CGFloat = 14

    var body: some View {
        HStack(spacing: 2) {
            ForEach(1...5, id: \.self) { i in
                let symbol: String = {
                    if rating >= Double(i) - 0.25 { return "star.fill" }
                    if rating >= Double(i) - 0.75 { return "star.leadinghalf.filled" }
                    return "star"
                }()
                Image(systemName: symbol)
                    .font(.system(size: size))
                    .foregroundStyle(AnixColors.favoriteGold)
            }
        }
    }
}

struct BookmarkPickerSheet: View {
    let current: BookmarkType?
    let onSelect: (BookmarkType?) -> Void

    var body: some View {
        VStack(spacing: 0) {
            AnixSheetGrip()
            Text("Добавить в список")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(AnixColors.textPrimary)
                .padding(.bottom, 14)

            VStack(spacing: 8) {
                ForEach(BookmarkType.allCases) { item in
                    let isSelected = item == current
                    Button {
                        Haptics.selection()
                        onSelect(item)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: item.systemImage)
                                .font(.system(size: 18))
                                .foregroundStyle(item.tileIconColor)
                                .frame(width: 28)
                            Text(item.title)
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(isSelected ? item.tileLabelColor : AnixColors.textPrimary)
                            Spacer()
                            if isSelected {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(item.tileIconColor)
                            }
                        }
                        .padding(.horizontal, 16)
                        .frame(height: 50)
                        .background(isSelected ? item.tileFill : AnixColors.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                if current != nil {
                    Button {
                        Haptics.tap()
                        onSelect(nil)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "trash")
                            Text("Убрать из списка")
                        }
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Color(hex: "#F2A7A5"))
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(AnixColors.voteNegative.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 4)
                }
            }
            .padding(.horizontal, 16)
            Spacer()
        }
        .background(AnixColors.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }
}

private struct ReleaseVideosSheet: View {
    let releaseId: Int
    let title: String
    let banners: [ReleaseVideoBanner]
    let blocks: [ReleaseVideoBlock]
    var onOpenRelease: ((Int) -> Void)?

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var selectedVideo: ReleaseVideoItem?
    @State private var selectedVideoFallbackCategory = ""
    @State private var favoriteOverrides: [Int: Bool] = [:]
    @State private var updatingVideoIds: Set<Int> = []
    @State private var toast: String?

    private func isSaved(_ video: ReleaseVideoItem) -> Bool {
        favoriteOverrides[video.id] ?? video.isFavorite
    }

    private func videoMetaLine(_ video: ReleaseVideoItem) -> String {
        let author = video.authorLogin.isEmpty ? video.hostingName : video.authorLogin
        let date = video.timestamp > 0 ? FeedDateFormatter.articleTimestamp(video.timestamp) : ""
        if !author.isEmpty && !date.isEmpty { return "\(author) • \(date)" }
        return !author.isEmpty ? author : date
    }

    private func toggleFavorite(_ video: ReleaseVideoItem) {
        guard appState.isAuthenticated else {
            appState.showAuthSheet = true
            return
        }
        guard !updatingVideoIds.contains(video.id) else { return }
        let target = !isSaved(video)
        favoriteOverrides[video.id] = target
        updatingVideoIds.insert(video.id)

        Task {
            defer { updatingVideoIds.remove(video.id) }
            do {
                if target {
                    try await appState.client.addFavoriteReleaseVideo(videoId: video.id)
                    toast = "Видео добавлено в профиль"
                } else {
                    try await appState.client.removeFavoriteReleaseVideo(videoId: video.id)
                    toast = "Видео удалено из профиля"
                }
                Haptics.success()
            } catch {
                favoriteOverrides[video.id] = !target
                toast = error.localizedDescription
                Haptics.error()
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            AnixSheetGrip()
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Видео")
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(AnixColors.textPrimary)
                    Text(title)
                        .font(.system(size: 13))
                        .foregroundStyle(AnixColors.textSecondary)
                        .lineLimit(1)
                }
                Spacer()
                AnixIconButton("xmark", accessibilityLabel: "Закрыть", color: AnixColors.textSecondary) {
                    dismiss()
                }
            }
            .padding(.leading, 20)
            .padding(.trailing, 8)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if !blocks.isEmpty {
                        ForEach(blocks) { block in
                            VStack(alignment: .leading, spacing: 10) {
                                Text(block.categoryName)
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(AnixColors.textPrimary)
                                ForEach(block.videos) { video in
                                    let resolvedCategory = video.categoryName.isEmpty ? block.categoryName : video.categoryName
                                    let meta = videoMetaLine(video)
                                    let relTitle = video.releaseTitle.isEmpty ? title : video.releaseTitle
                                    HStack(alignment: .top, spacing: 12) {
                                        Button {
                                            if let url = URL(string: video.url), url.scheme?.hasPrefix("http") == true {
                                                openURL(url)
                                            }
                                        } label: {
                                            HStack(alignment: .top, spacing: 12) {
                                                Color.clear
                                                    .frame(width: 124, height: 72)
                                                    .overlay(AsyncPosterImage(urlString: video.image))
                                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                                    .overlay(
                                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                            .strokeBorder(AnixColors.border, lineWidth: 1)
                                                    )

                                                VStack(alignment: .leading, spacing: 3) {
                                                    Text(video.title)
                                                        .font(.system(size: 14.5, weight: .medium))
                                                        .foregroundStyle(AnixColors.textPrimary)
                                                        .lineLimit(2)
                                                        .multilineTextAlignment(.leading)

                                                    if !meta.isEmpty {
                                                        Text(meta)
                                                            .font(.system(size: 12))
                                                            .foregroundStyle(AnixColors.textSecondary)
                                                            .lineLimit(1)
                                                    }

                                                    if !relTitle.isEmpty {
                                                        Text(relTitle)
                                                            .font(.system(size: 12))
                                                            .foregroundStyle(AnixColors.textSecondary)
                                                            .lineLimit(1)
                                                    }

                                                    if !resolvedCategory.isEmpty {
                                                        Text(resolvedCategory)
                                                            .font(.system(size: 12))
                                                            .foregroundStyle(AnixColors.textSecondary)
                                                            .lineLimit(1)
                                                    }
                                                }
                                                Spacer(minLength: 0)
                                            }
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)

                                        Button {
                                            Haptics.tap()
                                            selectedVideoFallbackCategory = block.categoryName
                                            selectedVideo = video
                                        } label: {
                                            Image(systemName: "ellipsis")
                                                .font(.system(size: 15, weight: .semibold))
                                                .foregroundStyle(AnixColors.textSecondary)
                                                .rotationEffect(.degrees(90))
                                                .frame(width: 36, height: 44)
                                                .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel("Действия с видео")
                                    }
                                    .padding(10)
                                    .anixCard(radius: 14, fill: AnixColors.card)
                                }
                            }
                        }
                    } else {
                        ForEach(banners) { banner in
                            Button {
                                if let url = URL(string: banner.value), url.scheme?.hasPrefix("http") == true {
                                    openURL(url)
                                }
                            } label: {
                                HStack(spacing: 12) {
                                    Color.clear
                                        .frame(width: 112, height: 64)
                                        .overlay(AsyncPosterImage(urlString: banner.image))
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    Text(banner.name)
                                        .font(.system(size: 15, weight: .medium))
                                        .foregroundStyle(AnixColors.textPrimary)
                                    Spacer()
                                    Image(systemName: "arrow.up.right")
                                        .foregroundStyle(AnixColors.textSecondary)
                                }
                                .padding(10)
                                .anixCard(radius: 14, fill: AnixColors.card)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(16)
            }
        }
        .background(AnixColors.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .sheet(item: $selectedVideo) { video in
            VideoActionSheet(
                video: video,
                fallbackReleaseId: releaseId,
                fallbackReleaseTitle: title,
                fallbackCategoryName: selectedVideoFallbackCategory,
                isSaved: isSaved(video),
                isUpdatingFavorite: updatingVideoIds.contains(video.id),
                onGoToRelease: onOpenRelease,
                onToggleFavorite: {
                    toggleFavorite(video)
                },
                onCopyLink: {
                    toast = "Ссылка скопирована"
                }
            )
            .presentationDetents([.height(380), .medium])
            .presentationDragIndicator(.hidden)
        }
        .anixToast($toast)
    }
}

struct TitlesSheet: View {
    let release: Release
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            AnixSheetGrip()
            HStack {
                Text("Названия")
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
                VStack(alignment: .leading, spacing: 14) {
                    if !release.titleRu.isEmpty {
                        titleBlock("На русском", release.titleRu)
                    }
                    if !release.titleOriginal.isEmpty {
                        titleBlock("Оригинальное", release.titleOriginal)
                    }
                    if !release.titleAlt.isEmpty {
                        titleBlock("Альтернативные", release.titleAlt)
                    }
                }
                .padding(20)
            }
        }
        .background(AnixColors.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }

    private func titleBlock(_ caption: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(caption)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AnixColors.textSecondary)
            Text(value)
                .font(.system(size: 16))
                .foregroundStyle(AnixColors.textPrimary)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .anixCard(radius: 14)
    }
}

struct ScreenshotSelection: Identifiable {
    let id = UUID()
    let index: Int
    /// Images to show instead of the release's frames (e.g. just the poster).
    var urls: [String]? = nil
}

struct ScreenshotViewer: View {
    let urls: [String]
    let startIndex: Int

    @Environment(\.dismiss) private var dismiss
    @State private var current: Int

    init(urls: [String], startIndex: Int) {
        self.urls = urls
        self.startIndex = startIndex
        _current = State(initialValue: startIndex)
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()

            TabView(selection: $current) {
                ForEach(Array(urls.enumerated()), id: \.offset) { idx, url in
                    AsyncPosterImage(
                        urlString: url,
                        contentMode: .fit,
                        showsPlaceholderIcon: false,
                        showsBackground: false
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .tag(idx)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .automatic))

            Button {
                dismiss()
            } label: {
                FloatingSquircleIcon(systemName: "xmark")
            }
            .buttonStyle(.plain)
            .padding(16)
        }
        .preferredColorScheme(.dark)
    }
}
