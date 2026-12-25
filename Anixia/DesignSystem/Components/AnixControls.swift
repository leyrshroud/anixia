import SwiftUI
import UIKit
import AnixCore

// MARK: - Buttons

/// Pill button family.
/// - `primary`: light `#EAEAEA` pill with `#121212` label (the «Смотреть» look).
/// - `tonal`: `#494458` pill with `#E8DEF7` label.
/// - `neutral`: `#252525` pill with white label.
/// - `danger`: red-tinted pill.
struct AnixFilledButton: View {
    enum Kind {
        case primary
        case tonal
        case neutral
        case danger
    }

    let title: String
    var systemImage: String?
    var kind: Kind
    var height: CGFloat
    var isLoading: Bool
    var isEnabled: Bool
    var fullWidth: Bool
    let action: () -> Void

    init(
        _ title: String,
        systemImage: String? = nil,
        kind: Kind = .primary,
        height: CGFloat = 48,
        isLoading: Bool = false,
        isEnabled: Bool = true,
        fullWidth: Bool = true,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.kind = kind
        self.height = height
        self.isLoading = isLoading
        self.isEnabled = isEnabled
        self.fullWidth = fullWidth
        self.action = action
    }

    private var colors: (fill: Color, text: Color) {
        switch kind {
        case .primary: return (AnixColors.watchButtonBg, AnixColors.watchButtonFg)
        case .tonal: return (AnixColors.indicator, AnixColors.indicatorLabel)
        case .neutral: return (AnixColors.surface, AnixColors.textPrimary)
        case .danger: return (AnixColors.voteNegative.opacity(0.18), Color(hex: "#F2A7A5"))
        }
    }

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            HStack(spacing: 8) {
                if isLoading {
                    ProgressView()
                        .tint(colors.text)
                } else {
                    if let systemImage {
                        Image(systemName: systemImage)
                            .font(.system(size: 16, weight: .semibold))
                    }
                    Text(title)
                        .font(.system(size: 16, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
            }
            .foregroundStyle(colors.text)
            .padding(.horizontal, 22)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .frame(height: height)
            .background(colors.fill, in: Capsule())
            .contentShape(Capsule())
            .opacity(isEnabled ? 1 : 0.45)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled || isLoading)
    }
}

/// Plain `48×48` icon button.
struct AnixIconButton: View {
    let systemName: String
    let accessibilityLabel: String
    var color: Color
    let action: () -> Void

    init(_ systemName: String, accessibilityLabel: String, color: Color = AnixColors.textBody, action: @escaping () -> Void) {
        self.systemName = systemName
        self.accessibilityLabel = accessibilityLabel
        self.color = color
        self.action = action
    }

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            AnixSquareIcon(systemName: systemName, color: color)
                .frame(width: 48, height: 48)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }
}

/// «Прочитать все»: two overlapping checkmarks (the familiar «done all» / «прочитано» mark),
/// drawn on a 24×24 grid and scaled to the frame.
struct DoubleCheckmarkShape: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 24, sy = rect.height / 24
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * sx, y: rect.minY + y * sy) }
        var path = Path()
        // Back check
        path.move(to: p(1.8, 12.6))
        path.addLine(to: p(6.3, 17.1))
        path.addLine(to: p(15.4, 8.0))
        // Front check: its short leg starts just past the first one's long leg
        path.move(to: p(11.3, 15.9))
        path.addLine(to: p(12.5, 17.1))
        path.addLine(to: p(21.8, 7.8))
        return path
    }
}

/// Square header button with the double checkmark, same look as the «закрыть» button.
struct MarkAllReadIcon: View {
    var body: some View {
        DoubleCheckmarkShape()
            .stroke(AnixColors.textPrimary, style: StrokeStyle(lineWidth: 1.9, lineCap: .round, lineJoin: .round))
            .frame(width: 22, height: 22)
            .frame(width: 40, height: 40)
            .background(AnixColors.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// The app's one style for «назад» / «закрыть»: an icon on a rounded square
/// (radius 12), used on every screen and sheet so the controls look the same everywhere.
struct AnixSquareIcon: View {
    let systemName: String
    var size: CGFloat = 40
    var color: Color = AnixColors.textPrimary

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(AnixColors.surface, in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
    }
}

/// Floating `40×40` squircle over imagery (release back / menu buttons).
struct FloatingSquircleIcon: View {
    let systemName: String

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 40, height: 40)
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.ultraThinMaterial)
                    RoundedRectangle(cornerRadius: 12, style: .continuous).fill(AnixColors.floatingControl)
                }
                .environment(\.colorScheme, .dark)
            )
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

// MARK: - Text field

/// Dark rounded input (`#252525`, radius 16, 52pt) with optional secure toggle.
struct AnixTextField: View {
    let placeholder: String
    @Binding var text: String
    var isSecure: Bool = false
    var contentType: UITextContentType?
    var keyboard: UIKeyboardType = .default
    var submitLabel: SubmitLabel = .next
    var onSubmit: () -> Void = {}

    @State private var isRevealed = false
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if isSecure && !isRevealed {
                    SecureField("", text: $text, prompt: prompt)
                } else {
                    TextField("", text: $text, prompt: prompt)
                }
            }
            .font(.system(size: 16))
            .foregroundStyle(AnixColors.textPrimary)
            .textContentType(contentType)
            .keyboardType(keyboard)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled(true)
            .submitLabel(submitLabel)
            .focused($isFocused)
            .onSubmit(onSubmit)

            if isSecure {
                Button {
                    isRevealed.toggle()
                } label: {
                    Image(systemName: isRevealed ? "eye.slash" : "eye")
                        .font(.system(size: 16))
                        .foregroundStyle(AnixColors.textSecondary)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isRevealed ? "Скрыть пароль" : "Показать пароль")
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 52)
        .background(AnixColors.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(isFocused ? AnixColors.indicatorLabel.opacity(0.6) : AnixColors.border, lineWidth: 1)
        )
        .animation(.easeOut(duration: 0.15), value: isFocused)
    }

    private var prompt: Text {
        Text(placeholder).foregroundColor(AnixColors.textTertiary)
    }
}

// MARK: - Avatar & badges

/// Circular avatar with a `person.crop.circle.fill` fallback and optional looping animation.
struct AvatarView: View {
    let urlString: String
    var size: CGFloat = 42
    var animationURL: String = ""

    /// «Режим экономии ресурсов» keeps avatars static.
    @AppStorage(AppPreferenceKeys.economyMode) private var economyMode = false

    var body: some View {
        ZStack {
            if urlString.trimmingCharacters(in: .whitespaces).isEmpty && animationURL.trimmingCharacters(in: .whitespaces).isEmpty {
                Image(systemName: "person.crop.circle.fill")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(AnixColors.inactive)
            } else {
                if !urlString.trimmingCharacters(in: .whitespaces).isEmpty {
                    AsyncPosterImage(urlString: urlString, showsPlaceholderIcon: false)
                }
                let trimmedAnim = economyMode ? "" : animationURL.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmedAnim.isEmpty {
                    if AnixMediaURL.isVideo(trimmedAnim) {
                        LoopVideoView(urlString: trimmedAnim)
                    } else {
                        AsyncPosterImage(urlString: trimmedAnim, showsPlaceholderIcon: false, showsBackground: false)
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(AnixColors.border, lineWidth: 1))
    }
}

/// Red unread counter pill (`#F04E5C`, min 18×18).
struct CountBadge: View {
    let count: Int

    var body: some View {
        Text(count > 99 ? "99+" : "\(count)")
            .font(.system(size: 10, weight: .bold).monospacedDigit())
            .foregroundStyle(.white)
            .padding(.horizontal, 5)
            .frame(minWidth: 18, minHeight: 18)
            .background(AnixColors.badgeRed, in: Capsule())
            .accessibilityLabel("\(count) непрочитанных")
    }
}

/// Colored bookmark status bubble overlapping the bottom edge of a poster.
struct StatusBubble: View {
    let type: BookmarkType

    var body: some View {
        Text(type.title.lowercased())
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(type.bubbleTextColor)
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(height: 20)
            .background(type.bubbleColor, in: Capsule())
            .overlay(Capsule().strokeBorder(AnixColors.background, lineWidth: 2))
    }
}

/// Outlined age rating badge (`16+`).
struct AgeRatingBadge: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(AnixColors.textSecondaryLight)
            .padding(.horizontal, 6)
            .frame(height: 22)
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(AnixColors.textSecondary, lineWidth: 1)
            )
    }
}

/// Verified / sponsor / badge marks shown after a login.
struct ProfileMarks: View {
    var isVerified: Bool
    var isSponsor: Bool
    var badgeImage: String? = nil
    var badgeName: String? = nil

    private var strippedBadgePath: String? {
        guard let badgeImage = badgeImage?.trimmingCharacters(in: .whitespacesAndNewlines),
              !badgeImage.isEmpty else {
            return nil
        }
        let lower = badgeImage.lowercased()
        return lower.split(separator: "?").first.map(String.init) ?? lower
    }

    private var isLottieBadge: Bool {
        guard let path = strippedBadgePath else { return false }
        return path.hasSuffix(".json") || path.hasSuffix(".lottie")
    }

    @State private var lottieFailed = false

    var body: some View {
        HStack(spacing: 4) {
            if isVerified {
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(AnixColors.verifiedBlue)
                    .accessibilityLabel("Подтверждённый профиль")
            }
            if isSponsor {
                Image(systemName: "crown.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(AnixColors.favoriteGold)
                    .accessibilityLabel("Спонсор")
            }
            if let badgeImage = badgeImage?.trimmingCharacters(in: .whitespacesAndNewlines),
               !badgeImage.isEmpty {
                Group {
                    if isLottieBadge {
                        if let url = URL(string: badgeImage), !lottieFailed {
                            AnixLottieView(url: url) { lottieFailed = true }
                                .frame(width: 18, height: 18)
                        } else {
                            Image(systemName: "rosette")
                                .font(.system(size: 13))
                                .foregroundStyle(AnixColors.indicatorLabel)
                        }
                    } else if AnixMediaURL.isVideo(badgeImage) {
                        LoopVideoView(urlString: badgeImage)
                            .frame(width: 18, height: 18)
                            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    } else {
                        AsyncPosterImage(
                            urlString: badgeImage,
                            contentMode: .fit,
                            showsPlaceholderIcon: false,
                            showsBackground: false
                        )
                        .frame(width: 18, height: 18)
                    }
                }
                .id(badgeImage)
                .accessibilityLabel(badgeName ?? "Значок")
            }
        }
    }
}

// MARK: - Sheet grip & toast

struct AnixSheetGrip: View {
    var body: some View {
        Capsule()
            .fill(AnixColors.textTertiary.opacity(0.7))
            .frame(width: 36, height: 4)
            .padding(.top, 10)
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity)
            .accessibilityHidden(true)
    }
}

/// Bottom toast pill that disappears after 2 seconds.
struct AnixToastModifier: ViewModifier {
    @Binding var message: String?
    var bottomPadding: CGFloat

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let message {
                    Text(message)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(AnixColors.textPrimary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                        .background(AnixColors.surface, in: Capsule())
                        .overlay(Capsule().strokeBorder(AnixColors.border, lineWidth: 1))
                        .shadow(color: .black.opacity(0.35), radius: 8, y: 4)
                        .padding(.horizontal, 24)
                        .padding(.bottom, bottomPadding)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.35, dampingFraction: 0.85), value: message)
            .onChange(of: message) { newValue in
                guard let newValue else { return }
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 2_200_000_000)
                    if message == newValue { message = nil }
                }
            }
    }
}

extension View {
    func anixToast(_ message: Binding<String?>, bottomPadding: CGFloat = 24) -> some View {
        modifier(AnixToastModifier(message: message, bottomPadding: bottomPadding))
    }
}

// MARK: - Shapes

/// Per-corner rounded rectangle (iOS 16 has no `UnevenRoundedRectangle`).
struct CornerRadiiRectangle: Shape {
    var topLeading: CGFloat
    var topTrailing: CGFloat
    var bottomLeading: CGFloat
    var bottomTrailing: CGFloat

    init(
        topLeading: CGFloat = 0,
        topTrailing: CGFloat = 0,
        bottomLeading: CGFloat = 0,
        bottomTrailing: CGFloat = 0
    ) {
        self.topLeading = topLeading
        self.topTrailing = topTrailing
        self.bottomLeading = bottomLeading
        self.bottomTrailing = bottomTrailing
    }

    func path(in rect: CGRect) -> Path {
        let limit = min(rect.width, rect.height) / 2
        let tl = max(0, min(topLeading, limit))
        let tr = max(0, min(topTrailing, limit))
        let bl = max(0, min(bottomLeading, limit))
        let br = max(0, min(bottomTrailing, limit))

        var path = Path()
        path.move(to: CGPoint(x: rect.minX + tl, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - tr, y: rect.minY))
        path.addArc(center: CGPoint(x: rect.maxX - tr, y: rect.minY + tr), radius: tr,
                    startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false)
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - br))
        path.addArc(center: CGPoint(x: rect.maxX - br, y: rect.maxY - br), radius: br,
                    startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
        path.addLine(to: CGPoint(x: rect.minX + bl, y: rect.maxY))
        path.addArc(center: CGPoint(x: rect.minX + bl, y: rect.maxY - bl), radius: bl,
                    startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + tl))
        path.addArc(center: CGPoint(x: rect.minX + tl, y: rect.minY + tl), radius: tl,
                    startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
        path.closeSubpath()
        return path
    }
}

// MARK: - Bookmark distribution bar (5 status colors + legend)

struct AnixListDistributionBar: View {
    struct Segment: Identifiable {
        let type: BookmarkType
        let count: Int
        var id: Int { type.rawValue }
    }

    let segments: [Segment]
    var showsLegend: Bool

    init(watching: Int, inPlans: Int, completed: Int, holdOn: Int, dropped: Int, showsLegend: Bool = true) {
        self.segments = [
            Segment(type: .watching, count: max(watching, 0)),
            Segment(type: .inPlans, count: max(inPlans, 0)),
            Segment(type: .completed, count: max(completed, 0)),
            Segment(type: .holdOn, count: max(holdOn, 0)),
            Segment(type: .dropped, count: max(dropped, 0)),
        ]
        self.showsLegend = showsLegend
    }

    private var total: Int { segments.reduce(0) { $0 + $1.count } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            bar
            if showsLegend {
                LazyVGrid(
                    columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)],
                    alignment: .leading,
                    spacing: 10
                ) {
                    ForEach(segments) { segment in
                        HStack(spacing: 8) {
                            Circle()
                                .fill(segment.type.chartColor)
                                .frame(width: 8, height: 8)
                            Text(segment.type.title)
                                .font(.system(size: 13))
                                .foregroundStyle(AnixColors.textSecondary)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text(AnixFormat.compact(segment.count))
                                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                                .foregroundStyle(AnixColors.textBody)
                        }
                    }
                }
            }
        }
    }

    private var bar: some View {
        GeometryReader { proxy in
            let visible = segments.filter { $0.count > 0 }
            let gaps = CGFloat(max(visible.count - 1, 0)) * 2
            let available = max(proxy.size.width - gaps, 0)
            HStack(spacing: 2) {
                if total == 0 {
                    Rectangle().fill(AnixColors.surface)
                } else {
                    ForEach(visible) { segment in
                        Rectangle()
                            .fill(segment.type.chartColor)
                            .frame(width: available * CGFloat(segment.count) / CGFloat(max(total, 1)))
                    }
                }
            }
        }
        .frame(height: 10)
        .clipShape(Capsule())
        .accessibilityElement()
        .accessibilityLabel("Распределение по спискам")
    }
}
