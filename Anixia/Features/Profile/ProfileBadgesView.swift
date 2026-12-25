import SwiftUI
import UIKit
import AnixCore

// MARK: - Store

/// Badge catalog of one profile: showcase, sections (paged in on demand),
/// the badge set next to the nickname, and the actions on them.
@MainActor
final class ProfileBadgesStore: ObservableObject {
    /// The server allows up to three badges on the showcase.
    static let showcaseLimit = 3

    let profileId: Int

    @Published private(set) var showcased: [ProfileBadge] = []
    @Published private(set) var sections: [ProfileBadgeSection] = []
    @Published private(set) var totalCount = 0
    @Published private(set) var loadingSectionIds: Set<Int> = []
    @Published var selectedId: Int?
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?

    init(profileId: Int, selectedId: Int?) {
        self.profileId = profileId
        self.selectedId = selectedId
    }

    var hasContent: Bool {
        !showcased.isEmpty || sections.contains { !$0.content.isEmpty }
    }

    func isPinned(_ badge: ProfileBadge) -> Bool {
        showcased.contains { $0.id == badge.id }
    }

    /// Latest copy of a badge (the detail sheet may outlive a reload).
    func badge(withId id: Int) -> ProfileBadge? {
        if let hit = showcased.first(where: { $0.id == id }) { return hit }
        for section in sections {
            if let hit = section.content.first(where: { $0.id == id }) { return hit }
        }
        return nil
    }

    func load(client: AnixClient) async {
        isLoading = sections.isEmpty && showcased.isEmpty
        errorMessage = nil
        do {
            let res = try await client.profileBadges(profileId: profileId)
            showcased = res.showcased
            sections = res.sections.filter { !$0.content.isEmpty || $0.count > 0 }
            totalCount = max(res.totalCount, sections.reduce(0) { $0 + $1.count })
            // The selected badge is the profile's `badge`; the list's `is_selected`
            // lags behind after a change, so it only fills in when the profile had none.
            if selectedId == nil && !didChangeSelection,
               let flagged = (res.showcased + res.sections.flatMap(\.content)).first(where: \.isSelected) {
                selectedId = flagged.id
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    /// Pages in the whole category: `/badge/list` only returns a short preview of it.
    func loadRest(of section: ProfileBadgeSection, client: AnixClient) async throws {
        guard section.hiddenCount > 0, !loadingSectionIds.contains(section.id) else { return }
        loadingSectionIds.insert(section.id)
        defer { loadingSectionIds.remove(section.id) }

        var collected: [ProfileBadge] = []
        var seen = Set<Int>()
        var page = 0
        while true {
            let res = try await client.profileBadgeSection(
                profileId: profileId,
                categoryId: section.id,
                page: page
            )
            let fresh = res.content.filter { seen.insert($0.id).inserted }
            collected.append(contentsOf: fresh)
            page += 1
            let lastPage = res.totalPageCount > 0 ? page >= res.totalPageCount : true
            if res.content.isEmpty || fresh.isEmpty || lastPage || collected.count >= section.count || page > 50 {
                break
            }
        }

        // Keep the preview order and append whatever the pages added.
        var merged = section.content
        var mergedIds = Set(merged.map(\.id))
        for badge in collected where mergedIds.insert(badge.id).inserted {
            merged.append(badge)
        }
        guard let index = sections.firstIndex(where: { $0.id == section.id }) else { return }
        sections[index] = ProfileBadgeSection(
            id: section.id,
            title: section.title,
            count: max(section.count, merged.count),
            content: merged
        )
    }

    /// Set by the last «Установить» / «Снять»: from then on our own state is the truth.
    private(set) var didChangeSelection = false

    /// Optimistic: show the badge at once, send `badge/edit/{id}`, roll back if it fails.
    /// Returns the badge to show next to the nickname.
    @discardableResult
    func select(_ badge: ProfileBadge, client: AnixClient) async throws -> ProfileBadge {
        let previous = selectedId
        selectedId = badge.id
        do {
            let applied = try await client.selectProfileBadge(badgeId: badge.id)
            didChangeSelection = true
            // Prefer our copy from the list: the server's may lack the picture fields.
            if let applied, badge.imageUrl.isEmpty, (badge.lottieUrl ?? "").isEmpty {
                return applied
            }
            return badge
        } catch {
            selectedId = previous
            throw error
        }
    }

    func unselect(client: AnixClient) async throws {
        let previous = selectedId
        selectedId = nil
        do {
            try await client.removeProfileBadge()
            didChangeSelection = true
        } catch {
            selectedId = previous
            throw error
        }
    }

    /// Returns `true` when the badge ended up pinned.
    @discardableResult
    func togglePin(_ badge: ProfileBadge, client: AnixClient) async throws -> Bool {
        if isPinned(badge) {
            try await client.unpinProfileBadgeFromShowcase(badgeId: badge.id)
            showcased.removeAll { $0.id == badge.id }
            replaceEverywhere(badge.withShowcased(false))
            return false
        }
        guard showcased.count < Self.showcaseLimit else {
            throw AnixError.apiError(
                code: 3,
                path: "/profile/preference/badge/showcase/pin",
                message: "На витрине можно закрепить не более 3 значков"
            )
        }
        try await client.pinProfileBadgeToShowcase(badgeId: badge.id)
        let pinned = badge.withShowcased(true)
        showcased.append(pinned)
        replaceEverywhere(pinned)
        return true
    }

    private func replaceEverywhere(_ badge: ProfileBadge) {
        sections = sections.map { section in
            guard section.content.contains(where: { $0.id == badge.id }) else { return section }
            return ProfileBadgeSection(
                id: section.id,
                title: section.title,
                count: section.count,
                content: section.content.map { $0.id == badge.id ? badge : $0 }
            )
        }
    }
}

// MARK: - Rarity

/// Rarity chip of the badge card.
enum BadgeRarity {
    case common, uncommon, rare, epic, legendary, unknown

    init?(raw: String?) {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        switch raw.lowercased() {
        case "common": self = .common
        case "uncommon": self = .uncommon
        case "rare": self = .rare
        case "epic": self = .epic
        case "legendary": self = .legendary
        default: self = .unknown
        }
    }

    var title: String {
        switch self {
        case .common: return "Обычный"
        case .uncommon: return "Необычный"
        case .rare: return "Редкий"
        case .epic: return "Эпический"
        case .legendary: return "Легендарный"
        case .unknown: return "Редкость уточняется"
        }
    }

    var foreground: Color {
        switch self {
        case .common, .unknown: return AnixColors.textSecondaryLight
        case .uncommon: return Color(hex: "#A9D8AB")
        case .rare: return Color(hex: "#9EC5FF")
        case .epic: return Color(hex: "#DDB3E0")
        case .legendary: return AnixColors.favoriteGold
        }
    }

    var background: Color {
        switch self {
        case .common, .unknown: return Color.white.opacity(0.08)
        case .uncommon: return Color(hex: "#3D70A873")
        case .rare: return Color(hex: "#3D5B9BF8")
        case .epic: return Color(hex: "#3DA770AC")
        case .legendary: return Color(hex: "#3DDB9D39")
        }
    }
}

// MARK: - Artwork

/// Badge picture: Lottie animation when the badge has one, otherwise static/animated image
/// or looping video. A broken Lottie falls back to the static picture (or a rosette).
struct BadgeArtwork: View {
    let badge: ProfileBadge
    var iconSize: CGFloat = 28

    @State private var lottieFailed = false

    private var lottieURL: URL? {
        guard let raw = badge.lottieUrl?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else { return nil }
        return URL(string: raw)
    }

    var body: some View {
        let url = badge.imageUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        if let lottieURL, !lottieFailed {
            AnixLottieView(url: lottieURL) { lottieFailed = true }
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if url.isEmpty {
            Image(systemName: "rosette")
                .font(.system(size: iconSize))
                .foregroundStyle(AnixColors.favoriteGold)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if AnixMediaURL.isVideo(url) {
            LoopVideoView(urlString: url)
                .aspectRatio(1, contentMode: .fit)
        } else {
            AsyncPosterImage(
                urlString: url,
                contentMode: .fit,
                showsPlaceholderIcon: false,
                showsBackground: false
            )
        }
    }
}

/// Grid tile: rounded square with the artwork, pin mark (top-left) and check mark (top-right).
struct BadgeTile: View {
    let badge: ProfileBadge
    var isSelected: Bool = false
    var isPinned: Bool = false

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(hex: "#18181A"))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(
                                isSelected ? AnixColors.indicatorLabel : AnixColors.border,
                                lineWidth: isSelected ? 1.5 : 1
                            )
                    )
                // Every tile is drawn at full strength regardless of `is_owned`.
                BadgeArtwork(badge: badge)
                    .padding(10)
            }
            .frame(height: 80)
            .overlay(alignment: .topLeading) {
                if isPinned {
                    mark("pin.fill")
                }
            }
            .overlay(alignment: .topTrailing) {
                if isSelected {
                    mark("checkmark")
                }
            }

            Text(badge.name)
                .font(.system(size: 11.5))
                .foregroundStyle(AnixColors.textPrimary)
                .multilineTextAlignment(.center)
                .lineLimit(2, reservesSpace: true)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func mark(_ systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 8.5, weight: .bold))
            .foregroundStyle(AnixColors.background)
            .frame(width: 18, height: 18)
            .background(Color.white.opacity(0.92), in: Circle())
            .padding(5)
    }
}

/// Empty badge slot: dashed rounded square with a plus, for «значок не выбран».
struct BadgeSlotPlaceholder: View {
    var size: CGFloat = 30

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
            .strokeBorder(
                AnixColors.textTertiary.opacity(0.8),
                style: StrokeStyle(lineWidth: 1.2, dash: [3, 2.5])
            )
            .overlay(
                Image(systemName: "plus")
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(AnixColors.textTertiary)
            )
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

// MARK: - All badges sheet

struct ProfileBadgesSheet: View {
    let profile: Profile
    let isOwnProfile: Bool
    /// Opened straight from a tile of the profile tab: show its card on top.
    var initialBadge: ProfileBadge? = nil
    let onBadgeChanged: () -> Void
    /// The badge next to the nickname changed (nil: removed). Applied locally.
    var onBadgeSelected: (ProfileBadge?) -> Void = { _ in }
    let onOpenRelease: (Int) -> Void

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @StateObject private var store: ProfileBadgesStore
    @State private var detailBadge: ProfileBadge?
    @State private var toast: String?
    @State private var didOpenInitial = false

    /// 4 badges per row on a portrait iPhone; more when the screen is wider (landscape, iPad).
    private let cols = [GridItem(.adaptive(minimum: 76), spacing: 8, alignment: .top)]

    init(
        profile: Profile,
        isOwnProfile: Bool,
        initialBadge: ProfileBadge? = nil,
        onBadgeChanged: @escaping () -> Void,
        onBadgeSelected: @escaping (ProfileBadge?) -> Void = { _ in },
        onOpenRelease: @escaping (Int) -> Void
    ) {
        self.profile = profile
        self.isOwnProfile = isOwnProfile
        self.initialBadge = initialBadge
        self.onBadgeChanged = onBadgeChanged
        self.onBadgeSelected = onBadgeSelected
        self.onOpenRelease = onOpenRelease
        _store = StateObject(wrappedValue: ProfileBadgesStore(profileId: profile.id, selectedId: profile.badge?.id))
    }

    var body: some View {
        VStack(spacing: 0) {
            AnixSheetGrip()
            header

            ScrollView {
                if store.isLoading {
                    ProgressView().tint(AnixColors.indicatorLabel).padding(.top, 40)
                } else if let message = store.errorMessage, !store.hasContent {
                    EmptyStateView.error(message) {
                        Task { await store.load(client: appState.client) }
                    }
                } else if !store.hasContent {
                    EmptyStateView(
                        systemImage: "rosette",
                        title: "Значков пока нет :(",
                        message: isOwnProfile
                            ? "Вы можете получить значки за определённые действия, участие в событиях и конкурсах"
                            : nil
                    )
                } else {
                    VStack(alignment: .leading, spacing: 22) {
                        if isOwnProfile {
                            commentPreview
                        }
                        if !store.showcased.isEmpty || isOwnProfile {
                            showcaseSection
                        }
                        ForEach(store.sections) { section in
                            categorySection(section)
                        }
                    }
                    .padding(16)
                }
            }
        }
        .background(AnixColors.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .task {
            // The card is a sheet on top of this sheet: wait for our own presentation
            // to finish before showing it, even when the list loads instantly.
            let startedAt = Date()
            await store.load(client: appState.client)
            if !didOpenInitial, let initialBadge {
                let remaining = 0.45 - Date().timeIntervalSince(startedAt)
                if remaining > 0 {
                    try? await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000))
                }
                didOpenInitial = true
                detailBadge = store.badge(withId: initialBadge.id) ?? initialBadge
            }
        }
        .sheet(item: $detailBadge) { badge in
            BadgeDetailSheet(
                badge: store.badge(withId: badge.id) ?? badge,
                isOwnProfile: isOwnProfile,
                store: store,
                onChanged: onBadgeChanged,
                onSelected: onBadgeSelected,
                onOpenRelease: { releaseId in
                    detailBadge = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        onOpenRelease(releaseId)
                    }
                }
            )
            .environmentObject(appState)
            .presentationDragIndicator(.hidden)
        }
        .anixToast($toast)
    }

    // MARK: Header

    private var header: some View {
        HStack {
            Text(isOwnProfile ? "Установка значка" : "Значки")
                .font(.system(size: 19, weight: .bold))
                .foregroundStyle(AnixColors.textPrimary)
            Spacer()
            if isOwnProfile && store.selectedId != nil {
                Button("Снять") {
                    Task { await unselect() }
                }
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Color(hex: "#F2A7A5"))
                .padding(.trailing, 8)
            }
            AnixIconButton("xmark", accessibilityLabel: "Закрыть", color: AnixColors.textSecondary) {
                dismiss()
            }
        }
        .padding(.leading, 20)
        .padding(.trailing, 8)
    }

    // MARK: Comment preview

    private var selectedBadge: ProfileBadge? {
        guard let id = store.selectedId else { return nil }
        if let found = store.badge(withId: id) { return found }
        return profile.badge?.id == id ? profile.badge : nil
    }

    private var commentPreview: some View {
        HStack(alignment: .top, spacing: 12) {
            AvatarView(urlString: profile.avatar, size: 42, animationURL: profile.avatarAnimation)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Text(profile.login)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(AnixColors.textPrimary)
                        .lineLimit(1)
                    if profile.isVerified || profile.isSponsor {
                        ProfileMarks(isVerified: profile.isVerified, isSponsor: profile.isSponsor)
                    }
                    if let badge = selectedBadge {
                        // The artwork of the tapped tile is already loaded, so it shows up at once.
                        BadgeArtwork(badge: badge, iconSize: 13)
                            .frame(width: 18, height: 18)
                            .id(badge.id)
                            .accessibilityLabel(badge.name)
                    } else {
                        BadgeSlotPlaceholder(size: 18)
                    }
                    Text("сегодня")
                        .font(.system(size: 13))
                        .foregroundStyle(AnixColors.textTertiary)
                        .padding(.leading, 4)
                }
                Text(selectedBadge == nil
                     ? "Выберите значок ниже — он появится рядом с ником"
                     : "Это пример вашего комментария")
                    .font(.system(size: 14.5))
                    .foregroundStyle(selectedBadge == nil ? AnixColors.textSecondary : AnixColors.textBody)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(AnixColors.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(AnixColors.border, lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Так значок будет выглядеть рядом с никнеймом")
    }

    // MARK: Sections

    private func sectionHeader(_ title: String, count: Int) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(AnixColors.textPrimary)
            Text("\(count)")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AnixColors.textSecondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
    }

    private var showcaseSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("Закрепленные", count: store.showcased.count)
            if store.showcased.isEmpty {
                Text("Откройте значок и нажмите на скрепку, чтобы закрепить его на витрине профиля. Можно закрепить до \(ProfileBadgesStore.showcaseLimit) значков.")
                    .font(.system(size: 13))
                    .foregroundStyle(AnixColors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                LazyVGrid(columns: cols, spacing: 12) {
                    ForEach(store.showcased) { badge in
                        tile(badge)
                    }
                }
            }
        }
    }

    private func categorySection(_ section: ProfileBadgeSection) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader(section.displayTitle, count: section.count)
            LazyVGrid(columns: cols, spacing: 12) {
                ForEach(section.content) { badge in
                    tile(badge)
                }
                if section.hiddenCount > 0 {
                    moreTile(section)
                }
            }
        }
    }

    private func tile(_ badge: ProfileBadge) -> some View {
        Button {
            Haptics.tap()
            detailBadge = badge
        } label: {
            BadgeTile(
                badge: badge,
                isSelected: badge.id == store.selectedId,
                isPinned: store.isPinned(badge)
            )
        }
        .buttonStyle(.plain)
    }

    /// «Show more» tile: loads the rest of the category in place.
    private func moreTile(_ section: ProfileBadgeSection) -> some View {
        let isLoading = store.loadingSectionIds.contains(section.id)
        return Button {
            Haptics.tap()
            Task { await loadRest(section) }
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color(hex: "#18181A"))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(AnixColors.border, lineWidth: 1)
                        )
                    if isLoading {
                        ProgressView().tint(AnixColors.indicatorLabel)
                    } else {
                        Image(systemName: "arrow.down")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(AnixColors.textSecondaryLight)
                    }
                }
                .frame(height: 80)
                Text("Ещё \(section.hiddenCount)")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(AnixColors.textSecondary)
                    .lineLimit(2, reservesSpace: true)
            }
        }
        .buttonStyle(.plain)
        .disabled(isLoading)
        .accessibilityLabel("Показать ещё \(section.hiddenCount) значков")
    }

    // MARK: Actions

    private func loadRest(_ section: ProfileBadgeSection) async {
        do {
            try await store.loadRest(of: section, client: appState.client)
        } catch {
            toast = error.localizedDescription
            Haptics.error()
        }
    }

    private func unselect() async {
        do {
            try await store.unselect(client: appState.client)
            toast = "Значок снят"
            onBadgeSelected(nil)
            Haptics.success()
        } catch {
            toast = error.localizedDescription
            Haptics.error()
        }
    }
}

// MARK: - Badge card

struct BadgeDetailSheet: View {
    let badge: ProfileBadge
    let isOwnProfile: Bool
    @ObservedObject var store: ProfileBadgesStore
    let onChanged: () -> Void
    let onSelected: (ProfileBadge?) -> Void
    let onOpenRelease: (Int) -> Void

    @EnvironmentObject private var appState: AppState
    @State private var isBusy = false
    @State private var toast: String?
    /// Measured height of the card's content: the sheet opens exactly this tall.
    @State private var contentHeight: CGFloat = 0

    private var isSelected: Bool { store.selectedId == badge.id }

    private var sheetHeight: CGFloat {
        guard contentHeight > 0 else { return 460 }
        let grip: CGFloat = 22
        let button: CGFloat = canManage ? 52 + 12 + 8 : 0
        let bottomInset: CGFloat = 34
        let maxHeight = UIScreen.main.bounds.height * 0.92
        return min(grip + contentHeight + button + bottomInset, maxHeight)
    }
    private var isPinned: Bool { store.isPinned(badge) }
    /// Every badge in your own list is one you have: the server's `is_owned` is not reliable
    /// enough here to hide «Установить».
    private var canManage: Bool { isOwnProfile }

    var body: some View {
        VStack(spacing: 0) {
            AnixSheetGrip()
            ScrollView {
                VStack(spacing: 14) {
                    artwork
                        .padding(.top, 8)

                    if let rarity = BadgeRarity(raw: badge.rarity) {
                        Text(rarity.title)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(rarity.foreground)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(rarity.background, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }

                    Text(badge.name)
                        .font(.system(size: 23, weight: .bold))
                        .foregroundStyle(AnixColors.textPrimary)
                        .multilineTextAlignment(.center)

                    if let description = badge.description {
                        Text(HTMLText.plain(description))
                            .font(.system(size: 15))
                            .foregroundStyle(AnixColors.textSecondaryLight)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    facts

                    if let award = badge.award {
                        awardCard(award)
                            .padding(.top, 6)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
                .background(
                    GeometryReader { proxy in
                        Color.clear
                            .onAppear { contentHeight = proxy.size.height }
                            .onChange(of: proxy.size.height) { contentHeight = $0 }
                    }
                )
            }

            if canManage {
                Button {
                    Task { await toggleSelected() }
                } label: {
                    ZStack {
                        if isBusy {
                            ProgressView().tint(AnixColors.watchButtonFg)
                        } else {
                            Text(isSelected ? "Снять" : "Установить")
                                .font(.system(size: 16, weight: .semibold))
                        }
                    }
                    .foregroundStyle(AnixColors.watchButtonFg)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(AnixColors.watchButtonBg, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(isBusy)
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
            }
        }
        .overlay(alignment: .topTrailing) {
            if canManage {
                Button {
                    Task { await togglePin() }
                } label: {
                    Image(systemName: isPinned ? "pin.fill" : "pin")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(isPinned ? AnixColors.background : AnixColors.textPrimary)
                        .frame(width: 44, height: 44)
                        .background(
                            isPinned ? AnixColors.indicatorLabel : Color.white.opacity(0.1),
                            in: Circle()
                        )
                }
                .buttonStyle(.plain)
                .disabled(isBusy)
                .padding(.top, 18)
                .padding(.trailing, 16)
                .accessibilityLabel(isPinned ? "Открепить с витрины" : "Закрепить на витрине")
            }
        }
        .background(AnixColors.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .presentationDetents([.height(sheetHeight)])
        .anixToast($toast)
    }

    // MARK: Parts

    private var artwork: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(Color(hex: "#18181A"))
                .overlay(
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
                )
            BadgeArtwork(badge: badge, iconSize: 56)
                .padding(18)
        }
        .frame(width: 148, height: 148)
    }

    @ViewBuilder
    private var facts: some View {
        let lines = factLines
        if !lines.isEmpty {
            VStack(spacing: 4) {
                ForEach(lines, id: \.self) { line in
                    Text(line)
                        .font(.system(size: 13.5))
                        .foregroundStyle(AnixColors.textTertiary)
                        .multilineTextAlignment(.center)
                }
            }
        }
    }

    private var factLines: [String] {
        var lines: [String] = []
        if badge.isAvailable == false {
            lines.append("Сейчас недоступен для получения")
        }
        if let pct = badge.ownershipPercentage {
            if pct > 0 && pct < 0.01 {
                lines.append("Есть менее чем у 0.01% пользователей")
            } else {
                lines.append("Есть у \(Self.formatPercent(pct))% пользователей")
            }
        }
        if (isOwnProfile || badge.isOwned) && badge.timestamp > 0 {
            lines.append("Получен \(Self.formatDate(badge.timestamp))")
        }
        return lines
    }

    @ViewBuilder
    private func awardCard(_ award: ProfileBadgeAward) -> some View {
        let content = awardContent(award)
        if let releaseId = award.releaseId {
            Button {
                Haptics.tap()
                onOpenRelease(releaseId)
            } label: {
                awardRow(content, showsChevron: true)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Открыть релиз")
        } else {
            awardRow(content, showsChevron: false)
        }
    }

    private struct AwardContent {
        var poster: String?
        var icon: String
        var title: String
        var detail: String?
    }

    private func awardContent(_ award: ProfileBadgeAward) -> AwardContent {
        let releaseTitle = award.releaseTitle
        switch award.trigger {
        case "EPISODE_WATCHED":
            return AwardContent(
                poster: award.releaseImage,
                icon: "play.rectangle",
                title: releaseTitle ?? "Просмотр серии",
                detail: award.episodeName.map { "Просмотр: \($0)" } ?? (releaseTitle == nil ? nil : "Просмотр серии")
            )
        case "PROFILE_LIST_STATUS":
            let listTitle = award.profileListStatus.flatMap { BookmarkType(rawValue: $0)?.title }
            return AwardContent(
                poster: award.releaseImage,
                icon: "bookmark",
                title: releaseTitle ?? "Добавление в список",
                detail: listTitle.map { "В списке «\($0)»" }
            )
        case "CLAIM_CODE":
            return AwardContent(poster: nil, icon: "qrcode", title: "Получен по коду или ссылке", detail: nil)
        case "MANUAL":
            return AwardContent(poster: nil, icon: "sparkles", title: "Выдан командой Anixart", detail: nil)
        default:
            return AwardContent(
                poster: award.releaseImage,
                icon: "rosette",
                title: releaseTitle ?? "За что получен",
                detail: award.episodeName
            )
        }
    }

    private func awardRow(_ content: AwardContent, showsChevron: Bool) -> some View {
        HStack(spacing: 14) {
            if let poster = content.poster {
                AsyncPosterImage(urlString: poster)
                    .frame(width: 56, height: 78)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            } else {
                Image(systemName: content.icon)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(AnixColors.indicatorLabel)
                    .frame(width: 48, height: 48)
                    .background(AnixColors.iconContainer, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(content.title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(AnixColors.textPrimary)
                    .lineLimit(2)
                if let detail = content.detail {
                    Text(detail)
                        .font(.system(size: 14))
                        .foregroundStyle(AnixColors.textSecondaryLight)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AnixColors.textTertiary)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AnixColors.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(AnixColors.border, lineWidth: 1)
        )
        .contentShape(Rectangle())
    }

    // MARK: Actions

    private func toggleSelected() async {
        isBusy = true
        defer { isBusy = false }
        do {
            if isSelected {
                try await store.unselect(client: appState.client)
                toast = "Значок снят"
                onSelected(nil)
            } else {
                let applied = try await store.select(badge, client: appState.client)
                toast = "Значок «\(badge.name)» установлен"
                onSelected(applied)
            }
            Haptics.success()
        } catch {
            toast = error.localizedDescription
            Haptics.error()
        }
    }

    private func togglePin() async {
        isBusy = true
        defer { isBusy = false }
        do {
            let pinned = try await store.togglePin(badge, client: appState.client)
            toast = pinned ? "Значок закреплён на витрине" : "Значок откреплён с витрины"
            onChanged()
            Haptics.success()
        } catch {
            toast = error.localizedDescription
            Haptics.error()
        }
    }

    // MARK: Formatting

    static func formatPercent(_ value: Double) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 2
        return formatter.string(from: NSNumber(value: value)) ?? String(format: "%.2f", value)
    }

    static func formatDate(_ timestamp: Int) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateFormat = "dd.MM.yyyy"
        return formatter.string(from: Date(timeIntervalSince1970: TimeInterval(timestamp)))
    }
}
