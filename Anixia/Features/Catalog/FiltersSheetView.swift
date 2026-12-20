import SwiftUI
import AnixCore

/// Official dark filter sheet. Used both for saving «Моя вкладка»
/// (`appState.updateCustomMyTabFilter`) and for ad-hoc filtered browsing.
struct FiltersSheetView: View {
    let title: String
    let applyTitle: String
    let isCustomTabMode: Bool
    let onSaveTabTitle: ((String) -> Void)?
    let onApplyToMyTab: ((FilterRequest) -> Void)?
    let onApply: (FilterRequest) -> Void

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var filter: FilterRequest
    @State private var studioText: String
    @State private var tabTitleText: String
    @State private var episodesFromText: String
    @State private var episodesToText: String

    private static let countries = ["Япония", "Китай", "Южная Корея"]
    private static let statuses: [ReleaseStatusKind] = [.airing, .finished, .announced]
    private static let years: [Int] = {
        let current = Calendar.current.component(.year, from: Date()) + 1
        return Array((1960...current).reversed())
    }()

    init(
        title: String = "Фильтр",
        initial: FilterRequest,
        applyTitle: String = "Применить",
        isCustomTabMode: Bool = false,
        initialTabTitle: String = "",
        onSaveTabTitle: ((String) -> Void)? = nil,
        onApplyToMyTab: ((FilterRequest) -> Void)? = nil,
        onApply: @escaping (FilterRequest) -> Void
    ) {
        self.title = title
        self.applyTitle = applyTitle
        self.isCustomTabMode = isCustomTabMode
        self.onSaveTabTitle = onSaveTabTitle
        self.onApplyToMyTab = onApplyToMyTab
        self.onApply = onApply
        self._filter = State(initialValue: initial)
        self._studioText = State(initialValue: initial.studio ?? "")
        self._tabTitleText = State(initialValue: initialTabTitle)
        self._episodesFromText = State(initialValue: initial.episodesFrom.map(String.init) ?? "")
        self._episodesToText = State(initialValue: initial.episodesTo.map(String.init) ?? "")
    }

    var body: some View {
        VStack(spacing: 0) {
            AnixSheetGrip()
            header

            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if isCustomTabMode {
                        Text("Выберите с помощью фильтров то, что хотите видеть на своей вкладке. Изменения будут доступны только на этом устройстве.")
                            .font(.system(size: 13.5))
                            .foregroundStyle(AnixColors.textSecondary)
                            .lineSpacing(2)
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(AnixColors.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                        section("Название вкладки") {
                            AnixTextField(placeholder: "Моя вкладка", text: $tabTitleText, submitLabel: .done)
                        }
                    }

                    sortSection
                    section("Категория") {
                        FlowStack {
                            ForEach(ReleaseCategoryKind.filterableCases) { kind in
                                AnixChip(title: kind.title, isSelected: filter.categoryId == kind.rawValue) {
                                    filter.categoryId = filter.categoryId == kind.rawValue ? nil : kind.rawValue
                                }
                            }
                        }
                    }
                    section("Статус") {
                        FlowStack {
                            ForEach(Self.statuses) { status in
                                AnixChip(title: status.title, isSelected: filter.statusId == status.rawValue) {
                                    filter.statusId = filter.statusId == status.rawValue ? nil : status.rawValue
                                }
                            }
                        }
                    }
                    section("Сезон") {
                        FlowStack {
                            ForEach(AnimeSeason.allCases) { season in
                                AnixChip(title: season.title, isSelected: filter.season == season.rawValue) {
                                    filter.season = filter.season == season.rawValue ? nil : season.rawValue
                                }
                            }
                        }
                    }
                    yearsSection
                    episodesSection
                    section("Страна") {
                        FlowStack {
                            ForEach(Self.countries, id: \.self) { country in
                                AnixChip(title: country, isSelected: filter.country == country) {
                                    filter.country = filter.country == country ? nil : country
                                }
                            }
                        }
                    }
                    section("Студия") {
                        AnixTextField(placeholder: "Например, MAPPA", text: $studioText, submitLabel: .done)
                    }
                    section("Возрастной рейтинг") {
                        FlowStack {
                            ForEach(AgeRating.allCases) { rating in
                                AnixChip(title: rating.title, isSelected: filter.ageRatings.contains(rating.rawValue)) {
                                    toggle(&filter.ageRatings, rating.rawValue)
                                }
                            }
                        }
                    }
                    genresSection
                    if appState.isAuthenticated {
                        section("Исключить мои списки") {
                            FlowStack {
                                ForEach(BookmarkType.allCases) { type in
                                    AnixChip(
                                        title: type.title,
                                        isSelected: filter.profileListExclusions.contains(type.rawValue),
                                        selectedFill: type.tileFill,
                                        selectedForeground: type.tileLabelColor
                                    ) {
                                        toggle(&filter.profileListExclusions, type.rawValue)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, AnixLayout.horizontalPadding)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)

            footer
        }
        .background(AnixColors.background.ignoresSafeArea())
        .presentationDetents([.large])
        .presentationDragIndicator(.hidden)
        .preferredColorScheme(.dark)
    }

    // MARK: Sections

    private var header: some View {
        HStack {
            Text(title)
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(AnixColors.textPrimary)
            if filter.activeFilterCount > 0 {
                Text("\(filter.activeFilterCount)")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AnixColors.indicatorLabel)
                    .padding(.horizontal, 8)
                    .frame(height: 22)
                    .background(AnixColors.indicator, in: Capsule())
            }
            Spacer()
            AnixIconButton("xmark", accessibilityLabel: "Закрыть") {
                dismiss()
            }
        }
        .padding(.leading, AnixLayout.horizontalPadding)
        .padding(.trailing, 4)
    }

    private var sortSection: some View {
        section("Сортировка") {
            Menu {
                Picker("Сортировка", selection: $filter.sort) {
                    ForEach(FilterSort.allCases) { sort in
                        Text(sort.title).tag(sort)
                    }
                }
            } label: {
                menuLabel(filter.sort.title, systemImage: "arrow.up.arrow.down")
            }
        }
    }

    private var yearsSection: some View {
        section("Годы выхода") {
            HStack(spacing: 10) {
                yearMenu(prefix: "с", value: $filter.startYear)
                yearMenu(prefix: "по", value: $filter.endYear)
            }
        }
    }

    private func yearMenu(prefix: String, value: Binding<Int?>) -> some View {
        Menu {
            Button("Любой") { value.wrappedValue = nil }
            ForEach(Self.years, id: \.self) { year in
                Button(String(year)) { value.wrappedValue = year }
            }
        } label: {
            menuLabel(value.wrappedValue.map { "\(prefix) \($0)" } ?? "\(prefix) —", systemImage: "calendar")
        }
    }

    private var genresSection: some View {
        section("Жанры") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 6) {
                    ForEach(FilterGenresMode.allCases) { mode in
                        AnixChip(title: mode.title, isSelected: filter.genresMode == mode) {
                            filter.genresMode = mode
                            filter.isGenresExcludeModeEnabled = mode == .exclude
                        }
                    }
                }
                FlowStack {
                    ForEach(FilterRequest.commonGenres, id: \.self) { genre in
                        AnixChip(
                            title: genre,
                            isSelected: filter.genres.contains(genre),
                            selectedFill: filter.genresMode == .exclude ? AnixColors.voteNegative.opacity(0.3) : nil
                        ) {
                            toggle(&filter.genres, genre)
                        }
                    }
                }
            }
        }
    }

    private var episodesSection: some View {
        section("Количество серий") {
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Text("от")
                        .font(.system(size: 14))
                        .foregroundStyle(AnixColors.textSecondary)
                    TextField(
                        "",
                        text: $episodesFromText,
                        prompt: Text("—").foregroundColor(AnixColors.textTertiary)
                    )
                    .keyboardType(.numberPad)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(AnixColors.textPrimary)
                }
                .padding(.horizontal, 14)
                .frame(height: 46)
                .frame(maxWidth: .infinity)
                .background(AnixColors.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(AnixColors.border, lineWidth: 1)
                )

                HStack(spacing: 6) {
                    Text("до")
                        .font(.system(size: 14))
                        .foregroundStyle(AnixColors.textSecondary)
                    TextField(
                        "",
                        text: $episodesToText,
                        prompt: Text("—").foregroundColor(AnixColors.textTertiary)
                    )
                    .keyboardType(.numberPad)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(AnixColors.textPrimary)
                }
                .padding(.horizontal, 14)
                .frame(height: 46)
                .frame(maxWidth: .infinity)
                .background(AnixColors.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(AnixColors.border, lineWidth: 1)
                )
            }
        }
    }

    private func buildResultFilter() -> FilterRequest {
        var result = filter
        let studio = studioText.trimmingCharacters(in: .whitespacesAndNewlines)
        result.studio = studio.isEmpty ? nil : studio
        if let start = result.startYear, let end = result.endYear, start > end {
            result.startYear = end
            result.endYear = start
        }
        let epFrom = Int(episodesFromText.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0 > 0 ? $0 : nil }
        let epTo = Int(episodesToText.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0 > 0 ? $0 : nil }
        if let epFrom, let epTo, epFrom > epTo {
            result.episodesFrom = epTo
            result.episodesTo = epFrom
        } else {
            result.episodesFrom = epFrom
            result.episodesTo = epTo
        }
        return result
    }

    private var footer: some View {
        VStack(spacing: 10) {
            if !isCustomTabMode, let onApplyToMyTab {
                Button {
                    Haptics.tap()
                    onApplyToMyTab(buildResultFilter())
                    dismiss()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "pin")
                            .font(.system(size: 13, weight: .semibold))
                        Text("Установить для «Моя вкладка»")
                            .font(.system(size: 13.5, weight: .medium))
                    }
                    .foregroundStyle(AnixColors.indicatorLabel)
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                    .background(AnixColors.indicator.opacity(0.35), in: Capsule())
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 10) {
                AnixFilledButton("Сбросить", kind: .neutral, height: 50) {
                    filter.reset()
                    studioText = ""
                    episodesFromText = ""
                    episodesToText = ""
                }
                AnixFilledButton(applyTitle, kind: .primary, height: 50) {
                    onSaveTabTitle?(tabTitleText)
                    onApply(buildResultFilter())
                    dismiss()
                }
            }
        }
        .padding(.horizontal, AnixLayout.horizontalPadding)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background(AnixColors.composer.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) {
            Rectangle().fill(AnixColors.border).frame(height: 1)
        }
    }

    // MARK: Helpers

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(AnixColors.textSecondaryLight)
            content()
        }
    }

    private func menuLabel(_ text: String, systemImage: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.system(size: 14))
                .foregroundStyle(AnixColors.indicatorLabel)
            Text(text)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(AnixColors.textPrimary)
                .lineLimit(1)
            Spacer(minLength: 4)
            Image(systemName: "chevron.up.chevron.down")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AnixColors.textSecondary)
        }
        .padding(.horizontal, 14)
        .frame(height: 46)
        .frame(maxWidth: .infinity)
        .background(AnixColors.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(AnixColors.border, lineWidth: 1)
        )
    }

    private func toggle<T: Equatable>(_ list: inout [T], _ value: T) {
        if let index = list.firstIndex(of: value) {
            list.remove(at: index)
        } else {
            list.append(value)
        }
    }
}
