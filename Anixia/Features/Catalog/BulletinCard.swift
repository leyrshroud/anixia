import SwiftUI
import UIKit
import AnixCore

// MARK: - Colours (`BulletinModel.Colors`)

/// An ARGB colour with Android `ColorUtils` maths (blend, luminance).
struct BulletinRGBA: Equatable {
    var a: Double
    var r: Double
    var g: Double
    var b: Double

    init(a: Double = 1, r: Double, g: Double, b: Double) {
        self.a = a; self.r = r; self.g = g; self.b = b
    }

    init(argb: UInt32) {
        a = Double((argb >> 24) & 0xFF) / 255
        r = Double((argb >> 16) & 0xFF) / 255
        g = Double((argb >> 8) & 0xFF) / 255
        b = Double(argb & 0xFF) / 255
    }

    /// `Color.parseColor("#" + value.removePrefix("#"))`: `RRGGBB` or `AARRGGBB`.
    static func parse(_ text: String?) -> BulletinRGBA? {
        guard var hex = text?.trimmingCharacters(in: .whitespacesAndNewlines), !hex.isEmpty else { return nil }
        if hex.hasPrefix("#") { hex.removeFirst() }
        guard hex.count == 6 || hex.count == 8, let value = UInt32(hex, radix: 16) else { return nil }
        return BulletinRGBA(argb: hex.count == 6 ? (0xFF00_0000 | value) : value)
    }

    /// Accent-like colours are always used fully opaque.
    static func parseOpaque(_ text: String?) -> BulletinRGBA? {
        parse(text)?.withAlpha(1)
    }

    func withAlpha(_ alpha: Double) -> BulletinRGBA {
        BulletinRGBA(a: alpha, r: r, g: g, b: b)
    }

    /// `ColorUtils.blendARGB(self, other, ratio)`.
    func blended(with other: BulletinRGBA, ratio: Double) -> BulletinRGBA {
        let inverse = 1 - ratio
        return BulletinRGBA(
            a: a * inverse + other.a * ratio,
            r: r * inverse + other.r * ratio,
            g: g * inverse + other.g * ratio,
            b: b * inverse + other.b * ratio
        )
    }

    /// `ColorUtils.calculateLuminance`.
    var luminance: Double {
        func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }

    /// Dark text on light fills, white text on dark ones.
    var readableText: BulletinRGBA {
        luminance > 0.5 ? BulletinRGBA(argb: 0xFF12_1212) : BulletinRGBA(argb: 0xFFFF_FFFF)
    }

    var color: Color {
        Color(.sRGB, red: r, green: g, blue: b, opacity: a)
    }
}

/// The eight colours a card is painted with. The app is always dark, so the `*_dark` fields win.
struct BulletinPalette {
    var surface: BulletinRGBA
    var border: BulletinRGBA?
    var title: BulletinRGBA
    var text: BulletinRGBA
    /// Icon tint, stroke and filled-button colour.
    var accent: BulletinRGBA
    /// Text on a filled button.
    var onButton: BulletinRGBA
    var iconPlate: BulletinRGBA
    /// Text colour when the card has no title.
    var lonelyText: BulletinRGBA

    // Dark theme of Anixart: colorAccent, primary / secondary text, screen and secondary backgrounds.
    static let defaultAccent = BulletinRGBA(argb: 0xFFE8_DEF7)
    static let primaryText = BulletinRGBA(argb: 0xFFFF_FFFF)
    static let secondaryText = BulletinRGBA(argb: 0xFF9E_9E9E)
    static let screenBackground = BulletinRGBA(argb: 0xFF12_1212)
    static let secondaryBackground = BulletinRGBA(argb: 0xFF25_2525)
    static let borderColor = BulletinRGBA(argb: 0x1AFF_FFFF)

    init(_ bulletin: Bulletin) {
        let accent = BulletinRGBA.parseOpaque(bulletin.accentDark)
            ?? BulletinRGBA.parseOpaque(bulletin.accentLight)
            ?? Self.defaultAccent
        let onAccent = accent.readableText

        switch bulletin.surfaceDark ?? bulletin.surface {
        case "solid":
            surface = accent
            border = nil
            title = onAccent
            text = accent.blended(with: onAccent, ratio: 0.82)
            self.accent = onAccent
            onButton = accent
            iconPlate = accent.blended(with: onAccent, ratio: 0.2)
            lonelyText = onAccent
        case "outline":
            let base = Self.secondaryBackground
            surface = base
            border = Self.borderColor
            title = Self.primaryText
            text = Self.secondaryText
            self.accent = accent
            onButton = onAccent
            iconPlate = base.blended(with: accent, ratio: 0.16)
            lonelyText = Self.primaryText
        default: // tonal
            let base = Self.screenBackground
            surface = base.blended(with: accent, ratio: 0.12)
            border = nil
            title = Self.primaryText
            text = Self.secondaryText
            self.accent = accent
            onButton = onAccent
            iconPlate = base.blended(with: accent, ratio: 0.22)
            lonelyText = Self.primaryText
        }

        let titleOverride = BulletinRGBA.parseOpaque(bulletin.titleColorDark)
        let textOverride = BulletinRGBA.parseOpaque(bulletin.textColorDark)
        if let titleOverride { title = titleOverride }
        if let textOverride {
            text = textOverride
            lonelyText = textOverride
        }
    }
}

// MARK: - Card (`item_bulletin.xml`)

/// An announcement on «Главная»: icon, title, text with links, up to two buttons, close or chevron.
struct BulletinCard: View {
    let bulletin: Bulletin
    let onAction: (Bulletin.Action) -> Void
    let onDismiss: () -> Void

    @StateObject private var iconLoader = RemoteImageLoader()

    private var palette: BulletinPalette { BulletinPalette(bulletin) }
    private var hasTitle: Bool { bulletin.title != nil }
    /// One-line look: centred row, no buttons.
    private var isCompact: Bool { (!hasTitle || bulletin.text == nil) && bulletin.buttons.isEmpty }
    private var showsChevron: Bool { bulletin.action != nil && !bulletin.isDismissible && bulletin.buttons.isEmpty }
    private var stroke: Bulletin.Stroke? {
        guard let stroke = bulletin.strokeDark ?? bulletin.stroke, stroke.width > 0 else { return nil }
        return stroke
    }
    private var theme: Bulletin.Theme? { bulletin.themeDark ?? bulletin.theme }

    private let corner: CGFloat = 16

    var body: some View {
        let palette = self.palette
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)

        HStack(alignment: isCompact ? .center : .top, spacing: 0) {
            if let icon = bulletin.icon {
                iconView(icon, palette: palette)
                    .padding(.trailing, 12)
            }

            VStack(alignment: .leading, spacing: 0) {
                if let title = bulletin.title {
                    Text(title)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(palette.title.color)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let text = bulletin.text {
                    Text(attributedText(text, palette: palette))
                        .lineLimit(6)
                        .fixedSize(horizontal: false, vertical: true)
                        .tint(palette.accent.color)
                        .padding(.top, hasTitle ? 2 : 0)
                }
                if !bulletin.buttons.isEmpty {
                    buttonsRow(palette: palette)
                        .padding(.top, 10)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if bulletin.isDismissible {
                Button {
                    Haptics.tap()
                    onDismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.text.color)
                        .frame(width: 32, height: 32)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Закрыть")
                .padding(.leading, 4)
                .padding(.trailing, -8)
                .padding(.top, isCompact ? 0 : -8)
            }

            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(palette.text.color)
                    .frame(width: 20, height: 20)
                    .padding(.leading, 4)
                    .padding(.trailing, -4)
                    .frame(maxHeight: .infinity, alignment: .center)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, isCompact && bulletin.icon == nil ? 12 : 14)
        .background {
            ZStack {
                palette.surface.color
                if let theme, theme.enabled {
                    ProfileThemeBackground(
                        spec: ShowcaseThemeSpec(bulletinTheme: theme),
                        baseColor: palette.surface.color
                    )
                }
            }
            .clipShape(shape)
        }
        .overlay { strokeOverlay(shape: shape, palette: palette) }
        .contentShape(shape)
        .onTapGesture {
            guard let action = bulletin.action else { return }
            Haptics.tap()
            onAction(action)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(bulletin.action != nil ? .isButton : [])
        .padding(.horizontal, AnixLayout.horizontalPadding)
        .padding(.vertical, 8)
        .onAppear { loadIcon() }
        .onChange(of: bulletin.icon?.url) { _ in loadIcon() }
    }

    private func loadIcon() {
        if let url = bulletin.icon?.url { iconLoader.load(urlString: url) }
    }

    // MARK: Icon

    @ViewBuilder
    private func iconView(_ icon: Bulletin.Icon, palette: BulletinPalette) -> some View {
        let frame: CGFloat = icon.tint && !icon.badge ? 24 : 40
        let imageSize: CGFloat = !icon.tint ? 40 : (icon.badge ? 20 : 24)
        ZStack {
            if icon.badge {
                Circle().fill(palette.iconPlate.color)
            }
            if let image = iconLoader.image {
                if icon.tint {
                    Image(uiImage: image)
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .foregroundStyle(palette.accent.color)
                        .frame(width: imageSize, height: imageSize)
                } else {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: imageSize, height: imageSize)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
        }
        .frame(width: frame, height: frame)
        .accessibilityHidden(true)
    }

    // MARK: Text

    private func attributedText(_ html: String, palette: BulletinPalette) -> AttributedString {
        let color = hasTitle ? palette.text.color : palette.lonelyText.color
        var result = FeedHTML.attributedString(
            from: html,
            fontSize: hasTitle ? 13 : 14,
            textColor: color,
            linkColor: palette.accent.color
        )
        // `Linkify.addLinks(WEB_URLS | EMAIL_ADDRESSES)`: bare addresses become links too.
        let plain = String(result.characters)
        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
            let ns = plain as NSString
            for match in detector.matches(in: plain, range: NSRange(location: 0, length: ns.length)) {
                guard let url = match.url, let range = Range(match.range, in: plain) else { continue }
                let characters = result.characters
                let offset = plain.distance(from: plain.startIndex, to: range.lowerBound)
                let length = plain.distance(from: range.lowerBound, to: range.upperBound)
                let lower = characters.index(characters.startIndex, offsetBy: offset)
                let upper = characters.index(lower, offsetBy: length)
                if result[lower..<upper].link == nil {
                    result[lower..<upper].link = url
                    result[lower..<upper].foregroundColor = palette.accent.color
                }
            }
        }
        return result
    }

    // MARK: Buttons

    private func buttonsRow(palette: BulletinPalette) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(bulletin.buttons.enumerated()), id: \.offset) { index, button in
                let look = buttonLook(button, isFirst: index == 0, palette: palette)
                Button {
                    Haptics.tap()
                    onAction(button.action)
                } label: {
                    Text(button.text)
                        .font(.system(size: 14, weight: .medium))
                        .lineLimit(1)
                        .foregroundStyle(look.text.color)
                        .padding(.horizontal, look.fill == nil ? 12 : 16)
                        .frame(height: 36)
                        .background {
                            if let fill = look.fill {
                                RoundedRectangle(cornerRadius: 18, style: .continuous).fill(fill.color)
                            }
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                .buttonStyle(BulletinButtonStyle())
                .padding(.leading, look.leading)
            }
        }
    }

    private struct ButtonLook {
        var text: BulletinRGBA
        var fill: BulletinRGBA?
        var leading: CGFloat
    }

    /// `BulletinModel.bind`: the first button follows `style`; the second is coloured or plain text.
    private func buttonLook(_ button: Bulletin.Button, isFirst: Bool, palette: BulletinPalette) -> ButtonLook {
        let fill = BulletinRGBA.parseOpaque(button.colorDark)
        let textColor = BulletinRGBA.parseOpaque(button.textColorDark)
        guard isFirst else {
            let text = textColor ?? fill?.readableText ?? palette.text
            return ButtonLook(text: text, fill: fill, leading: fill != nil ? 8 : 4)
        }
        if let fill {
            return ButtonLook(text: textColor ?? fill.readableText, fill: fill, leading: 0)
        }
        switch button.style {
        case "tonal":
            return ButtonLook(text: textColor ?? palette.accent, fill: palette.accent.withAlpha(45.0 / 255), leading: 0)
        case "text":
            return ButtonLook(text: textColor ?? palette.accent, fill: nil, leading: -12)
        default:
            return ButtonLook(text: textColor ?? palette.onButton, fill: palette.accent, leading: 0)
        }
    }

    // MARK: Stroke (`BulletinStrokeDrawable`)

    @ViewBuilder
    private func strokeOverlay(shape: RoundedRectangle, palette: BulletinPalette) -> some View {
        if let stroke {
            let start = BulletinRGBA.parse(stroke.color) ?? palette.accent
            let end = BulletinRGBA.parse(stroke.colorEnd)
            let width = CGFloat(stroke.width)
            let style: StrokeStyle = {
                switch stroke.style {
                case "dashed":
                    return StrokeStyle(lineWidth: width, lineCap: .butt, dash: [CGFloat(stroke.dash), CGFloat(stroke.gap)])
                case "dotted":
                    return StrokeStyle(lineWidth: width, lineCap: .round, dash: [0.01, CGFloat(stroke.gap) + width])
                default:
                    return StrokeStyle(lineWidth: width)
                }
            }()
            let points = Self.gradientPoints(stroke.angle)
            shape.inset(by: width / 2)
                .stroke(
                    LinearGradient(colors: [start.color, (end ?? start).color], startPoint: points.0, endPoint: points.1),
                    style: style
                )
                .allowsHitTesting(false)
        } else if let border = palette.border {
            shape.strokeBorder(border.color, lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    private static func gradientPoints(_ angle: String?) -> (UnitPoint, UnitPoint) {
        switch angle?.lowercased() {
        case "diagonal_tr_bl": return (.topTrailing, .bottomLeading)
        case "diagonal_tl_br": return (.topLeading, .bottomTrailing)
        case "bottom_to_top": return (.bottom, .top)
        case "top_to_bottom": return (.top, .bottom)
        default: return (.leading, .trailing)
        }
    }
}

private struct BulletinButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
