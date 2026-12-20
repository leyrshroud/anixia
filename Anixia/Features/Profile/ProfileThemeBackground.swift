import SwiftUI
import UIKit
import AnixCore

// MARK: - Dynamic Profile Showcase Theme (`ThemedContainerLayout`)

/// Renders either the profile's server-assigned theme (`theme_enabled == true`: gradient, background image,
/// tilted/staggered icon watermark grid, optional drift animation) or a subtle genre-driven fallback theme
/// derived from `profile.preferredGenres.first` so the showcase band matches Anixart v11 screenshots #1 & #2.
struct ProfileThemeBackground: View {
    let spec: ShowcaseThemeSpec
    /// Colour under the theme: the showcase band, or an announcement card's surface.
    var baseColor: Color = AnixColors.surface

    @StateObject private var iconLoader = RemoteImageLoader()

    init(profile: Profile) {
        self.spec = ShowcaseThemeSpec(profile: profile)
    }

    init(spec: ShowcaseThemeSpec, baseColor: Color) {
        self.spec = spec
        self.baseColor = baseColor
    }

    private var serverThemeActive: Bool {
        spec.enabled
    }

    private var genreStyle: GenreThemeStyle? {
        guard !serverThemeActive, let topGenre = spec.fallbackGenre else {
            return nil
        }
        return GenreThemeStyle.match(genreName: topGenre)
    }

    private var gradientColors: [Color] {
        if serverThemeActive {
            let startHex = (spec.gradientStartColor ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let endHex = (spec.gradientEndColor ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !startHex.isEmpty && !endHex.isEmpty {
                return [Color(hex: startHex).opacity(0.42), Color(hex: endHex).opacity(0.28)]
            } else if !startHex.isEmpty {
                return [Color(hex: startHex).opacity(0.36), baseColor]
            } else if !endHex.isEmpty {
                return [baseColor, Color(hex: endHex).opacity(0.32)]
            }
        }
        if let genreStyle {
            return [genreStyle.startColor.opacity(0.22), genreStyle.endColor.opacity(0.14)]
        }
        return []
    }

    private var gradientPoints: (start: UnitPoint, end: UnitPoint) {
        let angle = (spec.gradientAngle ?? "").uppercased()
        switch angle {
        case "BOTTOM_TO_TOP":
            return (.bottom, .top)
        case "LEFT_TO_RIGHT":
            return (.leading, .trailing)
        case "RIGHT_TO_LEFT":
            return (.trailing, .leading)
        case "DIAGONAL_TL_BR":
            return (.topLeading, .bottomTrailing)
        case "DIAGONAL_TR_BL":
            return (.topTrailing, .bottomLeading)
        default:
            return (.top, .bottom)
        }
    }

    private var cellSpacing: CGFloat {
        switch (spec.iconDensity ?? "").uppercased() {
        case "SPARSE": return 112
        case "DENSE": return 58
        default: return 80
        }
    }

    private var iconSize: CGFloat {
        switch (spec.iconSize ?? "").uppercased() {
        case "SMALL": return 26
        case "LARGE": return 46
        default: return 36
        }
    }

    private var iconOpacity: Double {
        if serverThemeActive {
            let raw = spec.iconAlpha ?? 0.14
            return min(max(raw, 0.06), 0.35)
        }
        return 0.07
    }

    private var backgroundImageURL: String {
        guard serverThemeActive else { return "" }
        return (spec.backgroundUrl ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var iconURL: String {
        guard serverThemeActive else { return "" }
        return (spec.iconUrl ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var mappedEmoji: String? {
        if serverThemeActive {
            let resName = (spec.iconResName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !resName.isEmpty {
                return GenreThemeStyle.emoji(forResourceName: resName)
            }
            return nil
        }
        return genreStyle?.emoji
    }

    private var driftPeriod: Double {
        switch (spec.animationSpeed ?? "").uppercased() {
        case "SLOW": return 24
        case "FAST": return 8
        default: return 14
        }
    }

    var body: some View {
        ZStack {
            baseColor

            if gradientColors.count == 2 {
                LinearGradient(
                    colors: gradientColors,
                    startPoint: gradientPoints.start,
                    endPoint: gradientPoints.end
                )
            }

            if !backgroundImageURL.isEmpty {
                let mode = (spec.backgroundMode ?? "").uppercased()
                AsyncPosterImage(
                    urlString: backgroundImageURL,
                    contentMode: mode == "CONTAIN" ? .fit : .fill,
                    showsPlaceholderIcon: false,
                    showsBackground: false
                )
                .opacity(min(max(spec.backgroundAlpha ?? 0.25, 0.05), 0.65))
            }

            if iconLoader.image != nil || mappedEmoji != nil {
                watermarkLayer
            }
        }
        .clipped()
        .onAppear {
            if !iconURL.isEmpty {
                iconLoader.load(urlString: iconURL)
            }
        }
        .onChange(of: iconURL) { newValue in
            if !newValue.isEmpty {
                iconLoader.load(urlString: newValue)
            }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var watermarkLayer: some View {
        if serverThemeActive && spec.animationEnabled {
            TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: false)) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                let phase = (t / driftPeriod) * 2.0 * .pi
                patternCanvas(driftX: CGFloat(sin(phase)) * 6, driftY: CGFloat(cos(phase * 0.7)) * 6)
            }
        } else {
            patternCanvas(driftX: 0, driftY: 0)
        }
    }

    private func patternCanvas(driftX: CGFloat, driftY: CGFloat) -> some View {
        let step = cellSpacing
        let sizePt = iconSize
        let alpha = iconOpacity
        let remoteImage = iconLoader.image
        let emoji = mappedEmoji
        let tintHex = (spec.iconColor ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        return Canvas { context, size in
            let cols = Int(ceil(size.width / step)) + 2
            let rows = Int(ceil(size.height / step)) + 2
            let resolvedRemote: GraphicsContext.ResolvedImage? = remoteImage.map { uiImage in
                context.resolve(Image(uiImage: uiImage))
            }
            let resolvedEmoji: GraphicsContext.ResolvedText? = emoji.map { glyph in
                context.resolve(Text(glyph).font(.system(size: sizePt * 0.85)))
            }

            guard resolvedRemote != nil || resolvedEmoji != nil else { return }

            for row in -1..<rows {
                let rowShift: CGFloat = (row % 2 == 0) ? 0 : step * 0.5
                for col in -1..<cols {
                    let x = CGFloat(col) * step + rowShift + driftX
                    let y = CGFloat(row) * step + driftY
                    let angleDeg: Double = ((row + col) % 2 == 0) ? -16 : 14

                    var cell = context
                    cell.opacity = alpha
                    cell.translateBy(x: x, y: y)
                    cell.rotate(by: .degrees(angleDeg))

                    if let resolvedRemote {
                        let targetRect = CGRect(
                            x: -sizePt / 2,
                            y: -sizePt / 2,
                            width: sizePt,
                            height: sizePt
                        )
                        if !tintHex.isEmpty {
                            cell.addFilter(.colorMultiply(Color(hex: tintHex)))
                        }
                        cell.draw(resolvedRemote, in: targetRect)
                    } else if let resolvedEmoji {
                        cell.draw(resolvedEmoji, at: .zero, anchor: .center)
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Theme fields

/// Showcase theme fields, shared by profiles and announcement cards (`ThemedContainerLayout`).
struct ShowcaseThemeSpec {
    var enabled: Bool
    var gradientStartColor: String?
    var gradientEndColor: String?
    var gradientAngle: String?
    var iconResName: String?
    var iconUrl: String?
    var iconColor: String?
    var iconAlpha: Double?
    var iconDensity: String?
    var iconSize: String?
    var animationEnabled: Bool
    var animationSpeed: String?
    var backgroundUrl: String?
    var backgroundMode: String?
    var backgroundAlpha: Double?
    /// Profiles without a server theme get a soft look from their favourite genre.
    var fallbackGenre: String?

    init(profile: Profile) {
        enabled = profile.themeEnabled
        gradientStartColor = profile.themeGradientStartColor
        gradientEndColor = profile.themeGradientEndColor
        gradientAngle = profile.themeGradientAngle
        iconResName = profile.themeIconResName
        iconUrl = profile.themeIconUrl
        iconColor = profile.themeIconColor
        iconAlpha = profile.themeIconAlpha
        iconDensity = profile.themeIconDensity
        iconSize = profile.themeIconSize
        animationEnabled = profile.themeAnimationEnabled
        animationSpeed = profile.themeAnimationSpeed
        backgroundUrl = profile.themeBackgroundUrl
        backgroundMode = profile.themeBackgroundMode
        backgroundAlpha = profile.themeBackgroundAlpha
        fallbackGenre = profile.preferredGenres.first?.name
    }

    init(bulletinTheme theme: Bulletin.Theme) {
        enabled = theme.enabled
        gradientStartColor = theme.gradientStartColor
        gradientEndColor = theme.gradientEndColor
        gradientAngle = theme.gradientAngle
        iconResName = theme.iconResName
        iconUrl = theme.iconUrl
        iconColor = theme.iconColor
        iconAlpha = theme.iconAlpha
        iconDensity = theme.iconDensity
        iconSize = theme.iconSize
        animationEnabled = theme.animationEnabled
        animationSpeed = theme.animationSpeed
        backgroundUrl = theme.backgroundUrl
        backgroundMode = theme.backgroundMode
        backgroundAlpha = theme.backgroundAlpha
        fallbackGenre = nil
    }
}

// MARK: - Genre Fallback Styles

private struct GenreThemeStyle {
    let startColor: Color
    let endColor: Color
    let emoji: String

    static func match(genreName: String) -> GenreThemeStyle {
        let lower = genreName.lowercased()
        if lower.contains("экшен") || lower.contains("боевик") || lower.contains("action") {
            return GenreThemeStyle(startColor: Color(hex: "#6E2326"), endColor: Color(hex: "#2B1819"), emoji: "⚔️")
        }
        if lower.contains("комед") || lower.contains("comedy") {
            return GenreThemeStyle(startColor: Color(hex: "#6B521E"), endColor: Color(hex: "#282116"), emoji: "😄")
        }
        if lower.contains("фэнтез") || lower.contains("fantasy") || lower.contains("маги") {
            return GenreThemeStyle(startColor: Color(hex: "#45296B"), endColor: Color(hex: "#1E1929"), emoji: "✨")
        }
        if lower.contains("романт") || lower.contains("romance") {
            return GenreThemeStyle(startColor: Color(hex: "#6E2945"), endColor: Color(hex: "#291820"), emoji: "🌸")
        }
        if lower.contains("драм") || lower.contains("drama") {
            return GenreThemeStyle(startColor: Color(hex: "#284066"), endColor: Color(hex: "#181E28"), emoji: "🎭")
        }
        if lower.contains("ужас") || lower.contains("триллер") || lower.contains("мистик") || lower.contains("horror") {
            return GenreThemeStyle(startColor: Color(hex: "#3D1D2E"), endColor: Color(hex: "#1A141D"), emoji: "🌙")
        }
        if lower.contains("приключ") || lower.contains("adventure") {
            return GenreThemeStyle(startColor: Color(hex: "#1F5246"), endColor: Color(hex: "#152321"), emoji: "🧭")
        }
        if lower.contains("фантаст") || lower.contains("меха") || lower.contains("sci-fi") || lower.contains("кибер") {
            return GenreThemeStyle(startColor: Color(hex: "#1D4A61"), endColor: Color(hex: "#142028"), emoji: "🚀")
        }
        if lower.contains("повседнев") || lower.contains("школ") || lower.contains("slice") {
            return GenreThemeStyle(startColor: Color(hex: "#2E5238"), endColor: Color(hex: "#19241D"), emoji: "🍃")
        }
        if lower.contains("спорт") || lower.contains("sport") {
            return GenreThemeStyle(startColor: Color(hex: "#6B3C1B"), endColor: Color(hex: "#261C15"), emoji: "⚡")
        }
        if lower.contains("музык") || lower.contains("music") {
            return GenreThemeStyle(startColor: Color(hex: "#4B2A63"), endColor: Color(hex: "#1D1724"), emoji: "🎵")
        }
        if lower.contains("детектив") || lower.contains("mystery") {
            return GenreThemeStyle(startColor: Color(hex: "#524126"), endColor: Color(hex: "#211D17"), emoji: "🔍")
        }
        return GenreThemeStyle(startColor: Color(hex: "#30384A"), endColor: Color(hex: "#1B1E24"), emoji: "⭐")
    }

    static func emoji(forResourceName name: String) -> String {
        let lower = name.lowercased()
        if lower.contains("heart") || lower.contains("love") { return "❤️" }
        if lower.contains("star") { return "⭐" }
        if lower.contains("sakura") || lower.contains("flower") || lower.contains("blossom") { return "🌸" }
        if lower.contains("moon") || lower.contains("night") { return "🌙" }
        if lower.contains("fire") || lower.contains("flame") { return "🔥" }
        if lower.contains("snow") || lower.contains("winter") { return "❄️" }
        if lower.contains("cat") || lower.contains("neko") || lower.contains("paw") { return "🐾" }
        if lower.contains("music") || lower.contains("note") { return "🎵" }
        if lower.contains("sword") || lower.contains("battle") { return "⚔️" }
        if lower.contains("spark") || lower.contains("magic") { return "✨" }
        if lower.contains("leaf") || lower.contains("nature") { return "🍃" }
        if lower.contains("skull") { return "💀" }
        if lower.contains("crown") { return "👑" }
        if lower.contains("coffee") { return "☕" }
        if lower.contains("gamepad") || lower.contains("game") { return "🎮" }
        return "✨"
    }
}

// MARK: - Showcase Settings & Theme Picker Sheet (`bottom_sheet_profile_showcase_settings.xml`)

struct ProfileShowcaseSettingsSheet: View {
    let onThemeChanged: () async -> Void
    let onOpenFullSettings: () -> Void

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var availableThemes: [AvailableProfileTheme] = []
    @State private var selectedThemeId: Int = 0
    @State private var isLoading = true
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var toast: String?

    var body: some View {
        VStack(spacing: 0) {
            AnixSheetGrip()

            HStack {
                Text("Оформление витрины")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(AnixColors.textPrimary)
                Spacer()
                AnixIconButton("xmark", accessibilityLabel: "Закрыть", color: AnixColors.textSecondary) {
                    dismiss()
                }
            }
            .padding(.leading, 20)
            .padding(.trailing, 8)
            .padding(.bottom, 8)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Button {
                        Haptics.tap()
                        onOpenFullSettings()
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "slider.horizontal.3")
                                .font(.system(size: 18, weight: .medium))
                                .foregroundStyle(AnixColors.textPrimary)
                                .frame(width: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Редактировать профиль")
                                    .font(.system(size: 15.5, weight: .medium))
                                    .foregroundStyle(AnixColors.textPrimary)
                                Text("Аватар, обложка, статус, соцсети и приватность")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(AnixColors.textSecondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(AnixColors.textTertiary)
                        }
                        .padding(14)
                        .background(AnixColors.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    Text("Тема оформления")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(AnixColors.textSecondary)
                        .padding(.top, 4)

                    if isLoading {
                        HStack {
                            Spacer()
                            ProgressView().tint(AnixColors.indicatorLabel).padding(.vertical, 24)
                            Spacer()
                        }
                    } else if let errorMessage, availableThemes.isEmpty {
                        EmptyStateView.error(errorMessage) {
                            Task { await loadThemes() }
                        }
                    } else if availableThemes.isEmpty {
                        Text("Доступных тем пока нет. Используется автоматическая тема по любимым жанрам.")
                            .font(.system(size: 13.5))
                            .foregroundStyle(AnixColors.textSecondary)
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(AnixColors.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    } else {
                        VStack(spacing: 6) {
                            ForEach(availableThemes) { theme in
                                let isSelected = theme.id == selectedThemeId
                                Button {
                                    Haptics.selection()
                                    Task { await selectTheme(theme) }
                                } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: "paintpalette.fill")
                                            .font(.system(size: 16))
                                            .foregroundStyle(isSelected ? AnixColors.indicatorLabel : AnixColors.textSecondary)
                                            .frame(width: 24)
                                        Text(theme.name.isEmpty ? "Тема #\(theme.id)" : theme.name)
                                            .font(.system(size: 15, weight: .medium))
                                            .foregroundStyle(AnixColors.textPrimary)
                                        Spacer()
                                        if isSaving && isSelected {
                                            ProgressView().tint(AnixColors.indicatorLabel).scaleEffect(0.8)
                                        } else if isSelected {
                                            Image(systemName: "checkmark.circle.fill")
                                                .font(.system(size: 18))
                                                .foregroundStyle(AnixColors.indicatorLabel)
                                        }
                                    }
                                    .padding(.horizontal, 14)
                                    .frame(height: 50)
                                    .background(
                                        isSelected ? AnixColors.indicator.opacity(0.35) : AnixColors.surface,
                                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .strokeBorder(isSelected ? AnixColors.indicatorLabel.opacity(0.6) : AnixColors.border, lineWidth: 1)
                                    )
                                }
                                .buttonStyle(.plain)
                                .disabled(isSaving)
                            }
                        }
                    }
                }
                .padding(.horizontal, AnixLayout.horizontalPadding)
                .padding(.bottom, 24)
            }
        }
        .background(AnixColors.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .task { await loadThemes() }
        .anixToast($toast)
    }

    private func loadThemes() async {
        isLoading = true
        errorMessage = nil
        do {
            let prefs = try await appState.client.myProfilePreferences()
            availableThemes = prefs.availableThemes
            selectedThemeId = prefs.selectedThemeId
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func selectTheme(_ theme: AvailableProfileTheme) async {
        guard !isSaving, theme.id != selectedThemeId else { return }
        let previous = selectedThemeId
        selectedThemeId = theme.id
        isSaving = true
        defer { isSaving = false }
        do {
            try await appState.client.selectProfileTheme(themeId: theme.id)
            toast = "Тема «\(theme.name)» применена"
            await onThemeChanged()
            Haptics.success()
        } catch {
            selectedThemeId = previous
            toast = error.localizedDescription
            Haptics.error()
        }
    }
}
