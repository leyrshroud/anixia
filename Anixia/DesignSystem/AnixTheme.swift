import SwiftUI
import UIKit
import AnixCore

// MARK: - Color(hex:)

extension Color {
    /// Creates a color from a hex string.
    /// - `#RGB`, `#RRGGBB` — opaque colors.
    /// - `#AARRGGBB` — alpha-first notation (`#E6252525`, `#1AFFFFFF`, …).
    init(hex: String, opacity: Double = 1) {
        var cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("#") {
            cleaned.removeFirst()
        }
        if cleaned.count == 3 {
            cleaned = cleaned.map { "\($0)\($0)" }.joined()
        }

        let value = UInt64(cleaned, radix: 16) ?? 0
        let a, r, g, b: Double
        if cleaned.count == 8 {
            a = Double((value >> 24) & 0xFF) / 255
            r = Double((value >> 16) & 0xFF) / 255
            g = Double((value >> 8) & 0xFF) / 255
            b = Double(value & 0xFF) / 255
        } else {
            a = 1
            r = Double((value >> 16) & 0xFF) / 255
            g = Double((value >> 8) & 0xFF) / 255
            b = Double(value & 0xFF) / 255
        }
        self.init(.sRGB, red: r, green: g, blue: b, opacity: a * opacity)
    }
}

// MARK: - Night palette

enum AnixColors {
    // Surfaces
    static let background = Color(hex: "#121212")
    static let surface = Color(hex: "#252525")
    static let surfaceAlpha = Color(hex: "#E6252525")
    static let surfaceBlock = Color(hex: "#0DFFFFFF")
    static let tile = Color(hex: "#1E1E1E")
    static let card = Color(hex: "#1C1C1E")
    static let composer = Color(hex: "#1A1A1A")
    static let floatingControl = Color(hex: "#591E1E1E")

    // Indicator (active tab pill, selected chips, FAB tint)
    static let indicator = Color(hex: "#494458")
    static let indicatorLabel = Color(hex: "#E8DEF7")
    static let inactive = Color(hex: "#9E9E9E")
    static let iconContainer = Color(hex: "#4A4458")

    // Lines
    static let border = Color(hex: "#1AFFFFFF")
    static let separator = Color(hex: "#26FFFFFF")
    static let chipBorder = Color(hex: "#33FFFFFF")

    // Text
    static let textPrimary = Color.white
    static let textBody = Color(hex: "#E0E0E0")
    static let textSecondary = Color(hex: "#9E9E9E")
    static let textSecondaryLight = Color(hex: "#BDBDBD")
    static let textTertiary = Color(hex: "#757575")

    // Watch strip
    static let watchButtonBg = Color(hex: "#EAEAEA")
    static let watchButtonFg = Color(hex: "#121212")
    static let watchStripBg = Color(hex: "#1AE0E0E0")

    // Accents
    static let favoriteGold = Color(hex: "#F2C46D")
    static let votePositive = Color(hex: "#70A873")
    static let voteNegative = Color(hex: "#C24F4E")
    static let badgeRed = Color(hex: "#F04E5C")
    static let spoilerBg = Color(hex: "#1E1D22")
    static let verifiedBlue = Color(hex: "#5B9BF8")
}

// MARK: - Metrics

enum AnixLayout {
    /// Bottom content inset so root screens scroll cleanly behind the floating dock.
    static let dockInset: CGFloat = 96
    static let horizontalPadding: CGFloat = 16
    static let posterAspectRatio: CGFloat = 2.0 / 3.0
    static let railCardWidth: CGFloat = 112

    /// iPad gets wider layouts; iPhone metrics stay as they are.
    static var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    /// Widest column for text-heavy screens (title page, profile, comments, settings…).
    /// Wider than any iPhone, so it only kicks in on iPad.
    static let readableWidth: CGFloat = 720

    /// Home / Bookmarks / Search grid. The column count follows the available width:
    /// a portrait iPhone (343–398pt of content) gets 3 columns,
    /// a landscape iPhone about 6, iPad as many ~150–200pt posters as fit.
    static var posterColumns: [GridItem] {
        if isPad {
            return [GridItem(.adaptive(minimum: 150, maximum: 200), spacing: 14, alignment: .top)]
        }
        return [GridItem(.adaptive(minimum: 105), spacing: 10, alignment: .top)]
    }

    /// Collection cards: 2 columns on a portrait iPhone, 4 in landscape,
    /// ~260–360pt cards on iPad.
    static var collectionColumns: [GridItem] {
        if isPad {
            return [GridItem(.adaptive(minimum: 260, maximum: 360), spacing: 12, alignment: .top)]
        }
        return [GridItem(.adaptive(minimum: 165), spacing: 12, alignment: .top)]
    }

    static var gridVerticalSpacing: CGFloat { isPad ? 20 : 14 }

    /// Floating dock and other bottom cards stay phone-sized and centered on iPad.
    static let floatingMaxWidth: CGFloat = 560
}

extension View {
    /// Keeps the content in a centered column no wider than `maxWidth`.
    /// On iPhone the screen is narrower than the column, so nothing changes.
    func anixReadableWidth(_ maxWidth: CGFloat = AnixLayout.readableWidth) -> some View {
        frame(maxWidth: maxWidth)
            .frame(maxWidth: .infinity)
    }
}

// MARK: - Bookmark status colors

extension BookmarkType {
    /// Overlapping status bubble on poster cards.
    var bubbleColor: Color {
        switch self {
        case .watching: return Color(hex: "#2D6E35")
        case .inPlans: return Color(hex: "#7E3E88")
        case .completed: return Color(hex: "#3E4D9E")
        case .holdOn: return Color(hex: "#E0A93A")
        case .dropped: return Color(hex: "#A83434")
        }
    }

    var bubbleTextColor: Color {
        self == .holdOn ? Color(hex: "#2B1F00") : .white
    }

    /// Tinted fill of the «В список» action tile.
    var tileFill: Color {
        switch self {
        case .watching: return Color(hex: "#3D70A873")
        case .inPlans: return Color(hex: "#3DA770AC")
        case .completed: return Color(hex: "#3D6974AD")
        case .holdOn: return Color(hex: "#3DDB9D39")
        case .dropped: return Color(hex: "#3DC24F4E")
        }
    }

    var tileIconColor: Color {
        switch self {
        case .watching: return Color(hex: "#A9D8AB")
        case .inPlans: return Color(hex: "#DDB3E0")
        case .completed: return Color(hex: "#B8C0EC")
        case .holdOn: return Color(hex: "#F2C46D")
        case .dropped: return Color(hex: "#F2A7A5")
        }
    }

    var tileLabelColor: Color {
        switch self {
        case .watching: return Color(hex: "#C9E8CA")
        case .inPlans: return Color(hex: "#EBCFEE")
        case .completed: return Color(hex: "#D3D9F6")
        case .holdOn: return Color(hex: "#F8DDA6")
        case .dropped: return Color(hex: "#F8CAC9")
        }
    }

    /// Solid legend / distribution bar color.
    var chartColor: Color {
        switch self {
        case .watching: return Color(hex: "#70A873")
        case .inPlans: return Color(hex: "#A770AC")
        case .completed: return Color(hex: "#6974AD")
        case .holdOn: return Color(hex: "#DB9D39")
        case .dropped: return Color(hex: "#C24F4E")
        }
    }
}

// MARK: - List icons

extension NotificationListStatus {
    private var bookmarkType: BookmarkType? { BookmarkType(rawValue: rawValue) }

    /// Same symbols and colors as on the release page.
    var systemImage: String { bookmarkType?.systemImage ?? "bookmark.fill" }
    var iconColor: Color { bookmarkType?.tileIconColor ?? AnixColors.favoriteGold }
}

/// Colored icon for system menus, which repaint ordinary symbols with the app tint.
@MainActor
enum MenuIcon {
    private static var cache: [String: UIImage] = [:]

    static func list(_ type: BookmarkType) -> Image {
        image(type.systemImage, color: UIColor(type.tileIconColor))
    }

    static func destructive(_ systemName: String) -> Image {
        image(systemName, color: .systemRed)
    }

    private static func image(_ systemName: String, color: UIColor) -> Image {
        let key = "\(systemName)|\(color)"
        let icon = cache[key] ?? draw(systemName, color: color)
        cache[key] = icon
        return Image(uiImage: icon).renderingMode(.original)
    }

    private static func draw(_ systemName: String, color: UIColor) -> UIImage {
        let configuration = UIImage.SymbolConfiguration(pointSize: 18, weight: .regular)
        guard let symbol = UIImage(systemName: systemName, withConfiguration: configuration)?
            .withTintColor(color, renderingMode: .alwaysOriginal) else { return UIImage() }
        let canvas = CGSize(width: 24, height: 24)
        return UIGraphicsImageRenderer(size: canvas).image { _ in
            symbol.draw(at: CGPoint(
                x: (canvas.width - symbol.size.width) / 2,
                y: (canvas.height - symbol.size.height) / 2
            ))
        }
        .withRenderingMode(.alwaysOriginal)
    }
}

// MARK: - Haptics

enum Haptics {
    @MainActor
    static func tap() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    @MainActor
    static func selection() {
        UISelectionFeedbackGenerator().selectionChanged()
    }

    @MainActor
    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    @MainActor
    static func error() {
        UINotificationFeedbackGenerator().notificationOccurred(.error)
    }
}

// MARK: - Formatting

enum AnixFormat {
    /// Formats seconds as `m:ss` or `h:mm:ss`.
    static func time(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%d:%02d", m, s)
    }

    /// Compact Russian counter: `987`, `2,5 тыс.`, `14 тыс.`, `1,2 млн`.
    static func compact(_ value: Int) -> String {
        if value >= 1_000_000 {
            return String(format: "%.1f млн", Double(value) / 1_000_000).replacingOccurrences(of: ".", with: ",")
        }
        if value >= 10_000 {
            return "\(value / 1000) тыс."
        }
        if value >= 1000 {
            return String(format: "%.1f тыс.", Double(value) / 1000).replacingOccurrences(of: ".", with: ",")
        }
        return "\(value)"
    }

    /// Russian plural chooser: (1 серия, 2 серии, 5 серий).
    static func plural(_ n: Int, _ one: String, _ few: String, _ many: String) -> String {
        let mod10 = abs(n) % 10
        let mod100 = abs(n) % 100
        if mod10 == 1 && mod100 != 11 { return one }
        if (2...4).contains(mod10) && !(12...14).contains(mod100) { return few }
        return many
    }

    /// `4,0` style grade with a decimal comma.
    static func grade(_ value: Double) -> String {
        String(format: "%.1f", value).replacingOccurrences(of: ".", with: ",")
    }

    private static let monthsShort = [
        "янв.", "фев.", "мар.", "апр.", "мая", "июн.",
        "июл.", "авг.", "сен.", "окт.", "ноя.", "дек.",
    ]

    /// Relative Russian date: `только что`, `5 мин. назад`, `2 ч. назад`, `вчера`, `15 дек.`, `15 дек. 2024`.
    static func relativeDate(_ timestamp: Int) -> String {
        guard timestamp > 0 else { return "" }
        let date = Date(timeIntervalSince1970: TimeInterval(timestamp))
        let delta = Date().timeIntervalSince(date)
        if delta < 60 { return "только что" }
        if delta < 3600 { return "\(Int(delta / 60)) мин. назад" }
        if delta < 86_400 { return "\(Int(delta / 3600)) ч. назад" }

        let calendar = Calendar.current
        if calendar.isDateInYesterday(date) { return "вчера" }
        let parts = calendar.dateComponents([.day, .month, .year], from: date)
        let day = parts.day ?? 1
        let month = monthsShort[max(0, min(11, (parts.month ?? 1) - 1))]
        let currentYear = calendar.component(.year, from: Date())
        if parts.year == currentYear {
            return "\(day) \(month)"
        }
        return "\(day) \(month) \(parts.year ?? currentYear)"
    }

    /// `12 ч. 30 мин.` style duration from minutes.
    static func watchTime(minutes: Int) -> String {
        guard minutes > 0 else { return "0 мин." }
        let days = minutes / 1440
        let hours = (minutes % 1440) / 60
        let mins = minutes % 60
        if days > 0 { return "\(days) дн. \(hours) ч." }
        if hours > 0 { return "\(hours) ч. \(mins) мин." }
        return "\(mins) мин."
    }
}

// MARK: - Release presentation helpers

extension Release {
    /// Release card subtitle: `12 эп · 4.7`, `11 из 12 эп · 4.6`,
    /// `11 из ? эп`, `осень 2027 г.`, `скоро`. Never a star icon.
    var posterCardSubtitle: String {
        let statusKind = status?.kind ?? ReleaseStatusKind(rawValue: statusId) ?? .unknown
        if statusKind == .announced {
            let seasonName = seasonDisplayName?.lowercased()
            if let seasonName, !year.isEmpty { return "\(seasonName) \(year) г." }
            if !year.isEmpty { return "\(year) г." }
            return "скоро"
        }

        var base = ""
        if let total = episodesTotal, total > 0 {
            base = episodesReleased > 0 && episodesReleased < total
                ? "\(episodesReleased) из \(total) эп"
                : "\(total) эп"
        } else if statusKind == .airing {
            base = "\(episodesReleased) из ? эп"
        } else if episodesReleased > 0 {
            base = "\(episodesReleased) эп"
        } else if !year.isEmpty {
            base = "\(year) г."
        }

        guard grade > 0 else { return base.isEmpty ? "скоро" : base }
        let gradeText = String(format: "%.1f", grade)
        return base.isEmpty ? gradeText : "\(base) · \(gradeText)"
    }

    /// Lowercase status for the release facts row: `выходит`, `вышел`, `анонс`.
    var statusFactText: String {
        switch status?.kind ?? ReleaseStatusKind(rawValue: statusId) ?? .unknown {
        case .airing: return "выходит"
        case .finished: return "вышел"
        case .announced: return "анонс"
        case .unknown: return ""
        }
    }

    /// The single best poster for blurred ambient backgrounds.
    var ambientImage: String { image }
}

// MARK: - Shared view helpers

extension View {
    /// Standard `#252525` rounded card with a hairline rim.
    func anixCard(radius: CGFloat = 16, fill: Color = AnixColors.surface) -> some View {
        self
            .background(fill, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(AnixColors.border, lineWidth: 1)
            )
    }

    /// Floating translucent dark surface (dock, FAB, tabs bar): `#E6252525` over a dark blur.
    func anixFloatingSurface<S: Shape>(_ shape: S) -> some View {
        self
            .background(
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(AnixColors.surfaceAlpha)
                }
                .environment(\.colorScheme, .dark)
            )
            .overlay(shape.stroke(AnixColors.border, lineWidth: 1))
            .shadow(color: .black.opacity(0.45), radius: 10, x: 0, y: 4)
    }
}
