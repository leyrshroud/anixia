import SwiftUI
import AnixCore

private enum VoiceoverFilter: String, CaseIterable, Identifiable {
    case all
    case dub
    case sub

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "Все"
        case .dub: return "Озвучки"
        case .sub: return "Субтитры"
        }
    }
}

private enum EpisodesViewStep: Equatable {
    case voiceovers
    case sources
    case episodes
}

/// Official Anixart v11 3-step selector (`Выберите вариант` -> `Источник` -> `Серии`, screenshot #4).
struct EpisodesView: View {
    @ObservedObject var viewModel: ReleaseDetailViewModel
    let initialStep: EpisodesEntryStep

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @AppStorage("anix.episodes.hideHint") private var hideHint = false

    @State private var step: EpisodesViewStep = .voiceovers
    @State private var filter: VoiceoverFilter = .all

    init(viewModel: ReleaseDetailViewModel, initialStep: EpisodesEntryStep = .voiceovers) {
        self.viewModel = viewModel
        self.initialStep = initialStep
        _step = State(initialValue: initialStep == .episodes ? .episodes : .voiceovers)
    }

    private var filteredVoiceovers: [Voiceover] {
        switch filter {
        case .all: return viewModel.voiceovers
        case .dub: return viewModel.voiceovers.filter { !$0.isSub }
        case .sub: return viewModel.voiceovers.filter { $0.isSub }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header

            Group {
                switch step {
                case .voiceovers:
                    voiceoversStep
                case .sources:
                    sourcesStep
                case .episodes:
                    episodesStep
                }
            }
            .anixReadableWidth()
        }
        .background(AnixColors.background.ignoresSafeArea())
        .onAppear {
            viewModel.bind(appState)
        }
        .task {
            if viewModel.voiceovers.isEmpty {
                await viewModel.loadVoiceovers()
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 8) {
            Button {
                Haptics.tap()
                handleBack()
            } label: {
                AnixSquareIcon(systemName: "arrow.left")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Назад")

            VStack(alignment: .leading, spacing: 1) {
                Text(headerTitle)
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(AnixColors.textPrimary)
                    .lineLimit(1)
                if let subtitle = headerSubtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 12.5))
                        .foregroundStyle(AnixColors.textSecondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if step == .voiceovers, viewModel.hasStartedWatching {
                Button {
                    Haptics.tap()
                    if let local = viewModel.localProgress {
                        Task {
                            try? await appState.resumeWatchProgress(local)
                        }
                    } else {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            step = .episodes
                        }
                    }
                } label: {
                    AnixHeaderIcon(systemName: "clock.arrow.circlepath")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Вернуться к последней серии")
            } else if step == .episodes {
                Button {
                    Haptics.selection()
                    viewModel.episodesAscending.toggle()
                } label: {
                    AnixHeaderIcon(systemName: "arrow.up.arrow.down")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Сортировка серий")

                Button {
                    Haptics.tap()
                    withAnimation(.easeInOut(duration: 0.18)) {
                        step = .voiceovers
                    }
                } label: {
                    AnixHeaderIcon(systemName: "waveform")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Сменить озвучку")
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 56)
        .background(AnixColors.background)
    }

    private var headerTitle: String {
        switch step {
        case .voiceovers: return "Выберите вариант"
        case .sources: return viewModel.selectedVoiceover?.name ?? "Источник"
        case .episodes: return viewModel.selectedVoiceover?.name ?? "Серии"
        }
    }

    private var headerSubtitle: String? {
        switch step {
        case .voiceovers: return nil
        case .sources: return "Выберите источник"
        case .episodes: return viewModel.selectedSource?.name
        }
    }

    private func handleBack() {
        switch step {
        case .voiceovers:
            dismiss()
        case .sources:
            withAnimation(.easeInOut(duration: 0.18)) { step = .voiceovers }
        case .episodes:
            if viewModel.sources.count > 1 {
                withAnimation(.easeInOut(duration: 0.18)) { step = .sources }
            } else {
                withAnimation(.easeInOut(duration: 0.18)) { step = .voiceovers }
            }
        }
    }

    // MARK: - Step 1: «Выберите вариант» (Screenshot #4)

    private var voiceoversStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                // Filter pills: ✓ Все | Озвучки | Субтитры
                HStack(spacing: 8) {
                    ForEach(VoiceoverFilter.allCases) { option in
                        let isSelected = filter == option
                        Button {
                            Haptics.selection()
                            withAnimation(.easeInOut(duration: 0.15)) {
                                filter = option
                            }
                        } label: {
                            HStack(spacing: 6) {
                                if isSelected {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 12, weight: .bold))
                                }
                                Text(option.title)
                                    .font(.system(size: 14, weight: .medium))
                            }
                            .foregroundStyle(isSelected ? AnixColors.indicatorLabel : AnixColors.textBody)
                            .padding(.horizontal, 14)
                            .frame(height: 36)
                            .background(
                                isSelected ? AnixColors.indicator : Color.clear,
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(isSelected ? Color.clear : AnixColors.chipBorder, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, AnixLayout.horizontalPadding)
                .padding(.top, 4)

                // Dismissible hint box
                if !hideHint {
                    HStack(alignment: .top, spacing: 10) {
                        Text("Напротив каждого варианта озвучки указано общее количество доступных серий. Статистика просмотров обновляется ежедневно.")
                            .font(.system(size: 13.5))
                            .foregroundStyle(AnixColors.textSecondary)
                            .lineSpacing(2)
                        Button {
                            withAnimation(.easeOut(duration: 0.2)) { hideHint = true }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 18))
                                .foregroundStyle(AnixColors.textTertiary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Скрыть подсказку")
                    }
                    .padding(14)
                    .background(Color.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(AnixColors.border, lineWidth: 1)
                    )
                    .padding(.horizontal, AnixLayout.horizontalPadding)
                    .padding(.vertical, 4)
                }

                if viewModel.isLoadingVoiceovers && viewModel.voiceovers.isEmpty {
                    VStack(spacing: 12) {
                        ForEach(0..<8, id: \.self) { _ in
                            HStack(spacing: 14) {
                                SkeletonView(width: 48, height: 48, cornerRadius: 12)
                                VStack(alignment: .leading, spacing: 6) {
                                    SkeletonView(width: 140, height: 15, cornerRadius: 4)
                                    SkeletonView(width: 90, height: 12, cornerRadius: 4)
                                }
                                Spacer()
                            }
                        }
                    }
                    .padding(.horizontal, AnixLayout.horizontalPadding)
                    .padding(.top, 6)
                } else if filteredVoiceovers.isEmpty {
                    EmptyStateView(
                        systemImage: "waveform.slash",
                        title: "Нет вариантов",
                        message: "В этой категории пока нет доступных озвучек."
                    )
                    .padding(.top, 36)
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(filteredVoiceovers) { vo in
                            voiceoverRow(vo)
                            Rectangle()
                                .fill(AnixColors.border.opacity(0.6))
                                .frame(height: 0.5)
                                .padding(.leading, AnixLayout.horizontalPadding + 62)
                        }
                    }
                }
            }
            .padding(.bottom, 32)
        }
    }

    private func voiceoverRow(_ vo: Voiceover) -> some View {
        let isUpdated = viewModel.release?.episodeLastUpdate?.lastEpisodeTypeUpdateId == vo.id
        return Button {
            Haptics.tap()
            Task {
                let sourceCount = await viewModel.selectVoiceoverForStep(vo)
                withAnimation(.easeInOut(duration: 0.18)) {
                    step = sourceCount > 1 ? .sources : .episodes
                }
            }
        } label: {
            HStack(spacing: 14) {
                // 48x48 rounded-square studio icon
                Group {
                    if vo.icon.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        ZStack {
                            Color(hex: "#2A2A2C")
                            Image(systemName: "mic.fill")
                                .font(.system(size: 18))
                                .foregroundStyle(AnixColors.textTertiary)
                        }
                    } else {
                        AsyncPosterImage(urlString: vo.icon, showsPlaceholderIcon: false)
                    }
                }
                .frame(width: 48, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(AnixColors.border, lineWidth: 1)
                )

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(vo.name)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(AnixColors.textPrimary)
                            .lineLimit(1)

                        if vo.isSub {
                            Text("СУБТИТРЫ")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(AnixColors.textSecondaryLight)
                                .padding(.horizontal, 6)
                                .frame(height: 18)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .strokeBorder(AnixColors.chipBorder, lineWidth: 1)
                                )
                        }
                    }

                    HStack(spacing: 8) {
                        Text("\(vo.episodesCount) \(AnixFormat.plural(vo.episodesCount, "эпизод", "эпизода", "эпизодов"))")
                            .font(.system(size: 13.5))
                            .foregroundStyle(AnixColors.textSecondary)

                        if let qualityLabel = qualityBadgeLabel(vo.quality) {
                            Text(qualityLabel)
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(Color(hex: "#A5B1DA"))
                                .padding(.horizontal, 6)
                                .frame(height: 18)
                                .background(Color(hex: "#292C39"), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if isUpdated {
                    Text("НОВИНКА")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(Color(hex: "#F2A7A5"))
                        .padding(.horizontal, 6)
                        .frame(height: 18)
                        .background(AnixColors.voteNegative.opacity(0.16), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .strokeBorder(AnixColors.voteNegative.opacity(0.5), lineWidth: 1)
                        )
                }

                if vo.viewCount > 0 {
                    HStack(spacing: 4) {
                        Text(compactViews(vo.viewCount))
                            .font(.system(size: 13).monospacedDigit())
                        Image(systemName: "eye")
                            .font(.system(size: 13))
                    }
                    .foregroundStyle(AnixColors.textSecondary)
                }
            }
            .padding(.horizontal, AnixLayout.horizontalPadding)
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Step 2: Sources Selector (when voiceover has >1 sources)

    private var sourcesStep: some View {
        ScrollView {
            LazyVStack(spacing: 8) {
                ForEach(viewModel.sources) { source in
                    Button {
                        Haptics.tap()
                        Task {
                            await viewModel.selectSource(source)
                            withAnimation(.easeInOut(duration: 0.18)) {
                                step = .episodes
                            }
                        }
                    } label: {
                        HStack(spacing: 14) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(AnixColors.surface)
                                Image(systemName: "play.rectangle.fill")
                                    .font(.system(size: 18))
                                    .foregroundStyle(AnixColors.indicatorLabel)
                            }
                            .frame(width: 46, height: 46)

                            VStack(alignment: .leading, spacing: 3) {
                                Text(source.name)
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(AnixColors.textPrimary)
                                HStack(spacing: 8) {
                                    Text("\(source.episodesCount) \(AnixFormat.plural(source.episodesCount, "эпизод", "эпизода", "эпизодов"))")
                                        .font(.system(size: 13))
                                        .foregroundStyle(AnixColors.textSecondary)
                                    if let q = qualityBadgeLabel(source.quality) {
                                        Text(q)
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundStyle(Color(hex: "#A5B1DA"))
                                            .padding(.horizontal, 6)
                                            .frame(height: 17)
                                            .background(Color(hex: "#292C39"), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                                    }
                                }
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(AnixColors.textTertiary)
                        }
                        .padding(12)
                        .anixCard(radius: 16, fill: AnixColors.card)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, AnixLayout.horizontalPadding)
            .padding(.top, 10)
            .padding(.bottom, 32)
        }
    }

    // MARK: - Step 3: Episodes List (`item_episode.xml`)

    private var episodesStep: some View {
        ScrollView {
            Group {
                if viewModel.isLoadingEpisodes {
                    VStack(spacing: 8) {
                        ForEach(0..<8, id: \.self) { _ in
                            SkeletonView(height: 56, cornerRadius: 14)
                        }
                    }
                } else if let error = viewModel.episodesError, viewModel.episodes.isEmpty {
                    EmptyStateView.error(error) {
                        if let vo = viewModel.selectedVoiceover {
                            Task { await viewModel.selectVoiceover(vo, preferredSourceId: viewModel.selectedSource?.id) }
                        }
                    }
                    .padding(.top, 32)
                } else if viewModel.episodes.isEmpty {
                    EmptyStateView(
                        systemImage: "play.slash",
                        title: "Серий пока нет",
                        message: "Попробуйте выбрать другую озвучку или источник."
                    )
                    .padding(.top, 40)
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(viewModel.sortedEpisodes) { episode in
                            EpisodeTile(
                                episode: episode,
                                progress: viewModel.progress(for: episode),
                                onPlay: {
                                    Haptics.tap()
                                    viewModel.play(episode)
                                },
                                onToggleWatched: {
                                    Task { await viewModel.toggleWatched(episode) }
                                }
                            )
                            Rectangle()
                                .fill(AnixColors.border.opacity(0.6))
                                .frame(height: 0.5)
                        }
                    }
                }
            }
            .padding(.bottom, 32)
        }
        .refreshable {
            await viewModel.refresh()
        }
    }

    private func qualityBadgeLabel(_ quality: Int) -> String? {
        if quality >= 2160 { return "4K" }
        if quality >= 1440 { return "1440p" }
        if quality >= 1080 || quality == 3 { return "1080p" }
        if quality >= 720 || quality == 2 { return "720p" }
        return nil
    }

    private func compactViews(_ value: Int) -> String {
        if value >= 1_000_000 { return "\(value / 1_000_000)M" }
        if value >= 1_000 { return "\(value / 1_000)K" }
        return "\(value)"
    }
}

struct EpisodeTile: View {
    let episode: Episode
    let progress: Double?
    let onPlay: () -> Void
    let onToggleWatched: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onPlay) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(episode.displayName)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(episode.isWatched ? AnixColors.indicatorLabel : AnixColors.textPrimary)
                            .lineLimit(1)

                        if episode.quality >= 1080 {
                            Text("1080p")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(Color(hex: "#A5B1DA"))
                                .padding(.horizontal, 5)
                                .frame(height: 16)
                                .background(Color(hex: "#292C39"), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                        }

                        if episode.isFiller {
                            Text("ФИЛЛЕР")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(AnixColors.textTertiary)
                                .padding(.horizontal, 5)
                                .frame(height: 16)
                                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                        }
                    }

                    if let progress, progress > 0 {
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.14))
                                Capsule()
                                    .fill(AnixColors.indicatorLabel)
                                    .frame(width: geo.size.width * min(max(progress, 0), 1))
                            }
                        }
                        .frame(width: 140, height: 3)
                    } else if episode.isWatched {
                        Text("Просмотрено")
                            .font(.system(size: 12))
                            .foregroundStyle(AnixColors.textTertiary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button(action: onToggleWatched) {
                Image(systemName: episode.isWatched ? "checkmark.circle.fill" : "checkmark.circle")
                    .font(.system(size: 20))
                    .foregroundStyle(episode.isWatched ? AnixColors.votePositive : AnixColors.textTertiary)
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(episode.isWatched ? "Отметить непросмотренной" : "Отметить просмотренной")
        }
        .padding(.horizontal, AnixLayout.horizontalPadding)
        .frame(minHeight: 58)
        .background(episode.isWatched ? AnixColors.indicator.opacity(0.28) : Color.clear)
    }
}
