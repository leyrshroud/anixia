import SwiftUI
import UIKit
import AnixCore

// MARK: - Profile showcase theme

/// Draws a server theme the way the original app does: an optional picture, a gradient over it and
/// randomly scattered icons that may drift and spin. A disabled theme leaves only the base colour.
struct ProfileThemeBackground: View {
    let spec: ShowcaseThemeSpec
    /// Colour under the theme: the showcase band, or an announcement card's surface.
    var baseColor: Color = AnixColors.surface

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @StateObject private var iconLoader = RemoteImageLoader()
    @StateObject private var backgroundLoader = RemoteImageLoader()
    @State private var particles = ThemeParticle.scatter(count: 600)
    @State private var startDate = Date()

    /// The original sizes and speeds are raw pixels of a 3x screen.
    private static let pixelsPerPoint: CGFloat = 3

    init(profile: Profile) {
        self.spec = ShowcaseThemeSpec(profile: profile)
    }

    init(spec: ShowcaseThemeSpec, baseColor: Color) {
        self.spec = spec
        self.baseColor = baseColor
    }

    var body: some View {
        ZStack {
            baseColor
            if spec.enabled {
                backgroundLayer
                gradientLayer
                iconLayer
            }
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear(perform: loadImages)
        .onChange(of: iconURL) { _ in loadImages() }
        .onChange(of: backgroundURL) { _ in loadImages() }
    }

    private func loadImages() {
        iconLoader.load(urlString: iconURL)
        backgroundLoader.load(urlString: backgroundURL)
    }

    // MARK: Picture

    private var backgroundURL: String {
        spec.enabled ? Self.normalized(spec.backgroundUrl) : ""
    }

    @ViewBuilder
    private var backgroundLayer: some View {
        if let image = backgroundLoader.image {
            Color.clear
                .overlay { backgroundPicture(image.images?.first ?? image) }
                .clipped()
                .opacity(min(max(spec.backgroundAlpha ?? 0.5, 0), 1))
        }
    }

    @ViewBuilder
    private func backgroundPicture(_ image: UIImage) -> some View {
        switch Self.normalized(spec.backgroundMode) {
        case "tile":
            Image(uiImage: image.cgImage.map { UIImage(cgImage: $0, scale: Self.pixelsPerPoint, orientation: .up) } ?? image)
                .resizable(resizingMode: .tile)
        case "fit_xy":
            Image(uiImage: image).resizable()
        default:
            Image(uiImage: image).resizable().scaledToFill()
        }
    }

    // MARK: Gradient

    /// Colours are `#AARRGGBB`. A fully transparent end takes the hue of the other one, so the fade stays clean.
    private var gradientColors: [Color]? {
        let start = Self.color(spec.gradientStartColor)
        let end = Self.color(spec.gradientEndColor)
        switch (start, end) {
        case (nil, nil): return nil
        case let (start?, nil): return [start, start.opacity(0)]
        case let (nil, end?): return [end.opacity(0), end]
        case let (start?, end?): return [start, end]
        }
    }

    @ViewBuilder
    private var gradientLayer: some View {
        if let colors = gradientColors {
            switch Self.normalized(spec.gradientAngle) {
            case "radial_from_center":
                GeometryReader { proxy in
                    RadialGradient(
                        colors: colors,
                        center: .center,
                        startRadius: 0,
                        endRadius: max(hypot(proxy.size.width, proxy.size.height) / 2 * 0.8, 1)
                    )
                }
            case "bottom_to_top":
                LinearGradient(colors: colors, startPoint: .bottom, endPoint: .top)
            case "left_to_right":
                LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)
            case "diagonal_tl_br":
                LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
            case "diagonal_tr_bl":
                LinearGradient(colors: colors, startPoint: .topTrailing, endPoint: .bottomLeading)
            default:
                LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
            }
        }
    }

    // MARK: Icons

    private var iconResourceName: String {
        Self.normalized(spec.iconResName)
    }

    /// A built-in icon wins over a remote one.
    private var iconURL: String {
        spec.enabled && iconResourceName.isEmpty ? (spec.iconUrl ?? "").trimmingCharacters(in: .whitespacesAndNewlines) : ""
    }

    private var iconImage: UIImage? {
        iconResourceName.isEmpty ? iconLoader.image : Self.builtInIcon(named: iconResourceName)
    }

    /// Icons per pixel of height.
    private var density: CGFloat {
        switch Self.normalized(spec.iconDensity) {
        case "low": return 0.02
        case "high": return 0.07
        default: return 0.04
        }
    }

    private var pixelSizes: ClosedRange<CGFloat> {
        switch Self.normalized(spec.iconSize) {
        case "small": return 25...55
        case "large": return 70...140
        case "ultra": return 150...250
        default: return 40...90
        }
    }

    private var speed: CGFloat {
        switch Self.normalized(spec.animationSpeed) {
        case "medium": return 5
        case "high": return 10
        case "ultra": return 50
        default: return 1
        }
    }

    @ViewBuilder
    private var iconLayer: some View {
        if let image = iconImage {
            let frames = image.images ?? [image]
            let isMoving = spec.animationEnabled && !reduceMotion
            let isPlaying = frames.count > 1 && !reduceMotion
            if isMoving || isPlaying {
                let frameDuration = max(image.duration / Double(frames.count), 1.0 / 30.0)
                TimelineView(.animation(minimumInterval: isMoving ? 1.0 / 30.0 : frameDuration)) { timeline in
                    let elapsed = max(timeline.date.timeIntervalSince(startDate), 0)
                    let index = isPlaying ? Int(elapsed / max(image.duration / Double(frames.count), 0.01)) % frames.count : 0
                    iconCanvas(frames[index], isAnimated: frames.count > 1, elapsed: isMoving ? elapsed : 0)
                }
            } else {
                iconCanvas(frames[0], isAnimated: frames.count > 1, elapsed: 0)
            }
        }
    }

    private func iconCanvas(_ image: UIImage, isAnimated: Bool, elapsed: TimeInterval) -> some View {
        let scale = Self.pixelsPerPoint
        let sizes = pixelSizes
        let speed = speed
        let density = density
        let opacity = min(max(spec.iconAlpha ?? 0.5, 0), 1)
        // Animated pictures keep their own colours, as in the original.
        let tint = isAnimated ? nil : Self.color(spec.iconColor)
        let isTemplate = tint != nil || image.isSymbolImage

        return Canvas { context, canvas in
            guard canvas.width > 0, canvas.height > 0 else { return }
            var icon = context.resolve(
                Image(uiImage: image.withRenderingMode(isTemplate ? .alwaysTemplate : .alwaysOriginal))
            )
            if isTemplate { icon.shading = .color(tint ?? .white) }
            let aspect = image.isSymbolImage ? image.size.width / max(image.size.height, 1) : 1

            let count = min(max(Int(canvas.height * scale * density), 1), particles.count)
            for particle in particles.prefix(count) {
                let side = (sizes.lowerBound + particle.size * (sizes.upperBound - sizes.lowerBound)) / scale
                let travel = CGFloat(elapsed) * speed * 30 / scale
                let x = Self.wrap(particle.x * canvas.width + particle.velocityX * travel, length: canvas.width, margin: side)
                let y = Self.wrap(particle.y * canvas.height + particle.velocityY * travel, length: canvas.height, margin: side)
                let angle = particle.angle * 60 + particle.spin * 15 * speed * CGFloat(elapsed)

                var cell = context
                cell.opacity = opacity * particle.opacity
                cell.translateBy(x: x, y: y)
                cell.rotate(by: .degrees(Double(angle)))
                cell.draw(icon, in: CGRect(x: -side / 2, y: -side / (2 * aspect), width: side, height: side / aspect))
            }
        }
    }

    // MARK: Helpers

    /// Icons that leave one edge come back from the opposite one.
    private static func wrap(_ value: CGFloat, length: CGFloat, margin: CGFloat) -> CGFloat {
        let period = length + margin * 2
        let shifted = (value + margin).truncatingRemainder(dividingBy: period)
        return (shifted < 0 ? shifted + period : shifted) - margin
    }

    private static func normalized(_ value: String?) -> String {
        (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// `nil` for a missing, malformed or fully transparent colour.
    private static func color(_ value: String?) -> Color? {
        let hex = (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6 || digits.count == 8, UInt64(digits, radix: 16) != nil else { return nil }
        if digits.count == 8, digits.hasPrefix("00") { return nil }
        return Color(hex: digits)
    }

    private static func builtInIcon(named name: String) -> UIImage? {
        let symbol: String
        switch name {
        case "ic_heart": symbol = "heart.fill"
        case "ic_star": symbol = "star.fill"
        default: return nil
        }
        return UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 48))
    }
}

/// One scattered icon: everything is a fraction, so it survives size changes of the showcase.
private struct ThemeParticle {
    let x = CGFloat.random(in: 0..<1)
    let y = CGFloat.random(in: 0..<1)
    let size = CGFloat.random(in: 0..<1)
    let opacity = Double.random(in: 0..<1)
    let angle = CGFloat.random(in: -0.5..<0.5)
    let velocityX = CGFloat.random(in: -0.5..<0.5)
    let velocityY = CGFloat.random(in: -0.5..<0.5)
    let spin = CGFloat.random(in: -0.5..<0.5)

    static func scatter(count: Int) -> [ThemeParticle] {
        (0..<count).map { _ in ThemeParticle() }
    }
}

// MARK: - Theme fields

/// Showcase theme fields, shared by profiles and announcement cards.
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
    }
}

// MARK: - Showcase settings and theme picker sheet

struct ProfileShowcaseSettingsSheet: View {
    let onThemeChanged: (_ themeId: Int, _ reply: ProfileTheme?) async -> Void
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
                        Text("Доступных тем пока нет. Они зависят от любимых жанров, аудитории и тематик в статистике профиля.")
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
            let reply = try await appState.client.selectProfileTheme(themeId: theme.id)
            await onThemeChanged(theme.id, reply)
            toast = "Тема «\(theme.name)» применена"
            Haptics.success()
        } catch {
            selectedThemeId = previous
            toast = error.localizedDescription
            Haptics.error()
        }
    }
}
