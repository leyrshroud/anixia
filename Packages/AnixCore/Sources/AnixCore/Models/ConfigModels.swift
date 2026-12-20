import Foundation

// MARK: - Raw JSON

/// Any JSON value, kept as-is. `config/toggles` and `config/bulletins` send bulletins as a free-form
/// JSON array (Anixart reads it as a Jackson `JsonNode` and parses it field by field with `org.json`).
public enum JSONValue: Codable, Hashable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() {
            self = .null
        } else if let value = try? c.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? c.decode(Double.self) {
            self = .number(value)
        } else if let value = try? c.decode(String.self) {
            self = .string(value)
        } else if let value = try? c.decode([JSONValue].self) {
            self = .array(value)
        } else if let value = try? c.decode([String: JSONValue].self) {
            self = .object(value)
        } else {
            self = .null
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let value): try c.encode(value)
        case .number(let value): try c.encode(value)
        case .string(let value): try c.encode(value)
        case .array(let value): try c.encode(value)
        case .object(let value): try c.encode(value)
        }
    }

    public subscript(key: String) -> JSONValue? {
        if case .object(let dict) = self { return dict[key] }
        return nil
    }

    /// Stable text form (sorted keys) used to store the list and to notice changes.
    public var canonicalString: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(self) else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    public static func parse(_ text: String) -> JSONValue? {
        guard let data = text.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(JSONValue.self, from: data)
    }
}

// MARK: - Config responses

/// `GET config/toggles`: only the fields the app uses.
public struct ConfigTogglesResponse: Decodable, Sendable {
    public let snowfall: Bool
    public let bulletins: JSONValue?
    /// Domain of the picture servers, `anixmirai.com` today.
    public let staticDomain: String?

    enum CodingKeys: String, CodingKey {
        case snowfall
        case bulletins
        case staticDomain
    }

    public init(snowfall: Bool = false, bulletins: JSONValue? = nil, staticDomain: String? = nil) {
        self.snowfall = snowfall
        self.bulletins = bulletins
        self.staticDomain = staticDomain
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        snowfall = (try? c.decode(Bool.self, forKey: .snowfall)) ?? false
        bulletins = try? c.decode(JSONValue.self, forKey: .bulletins)
        staticDomain = try? c.decode(String.self, forKey: .staticDomain)
    }
}

/// `GET config/bulletins`: `{"bulletins": [...], "refresh_seconds": 60, "code": 0}`.
public struct ConfigBulletinsResponse: Decodable, Sendable {
    public let bulletins: JSONValue?
    public let refreshSeconds: Int?

    enum CodingKeys: String, CodingKey {
        case bulletins
        case refreshSeconds = "refresh_seconds"
    }

    public init(bulletins: JSONValue? = nil, refreshSeconds: Int? = nil) {
        self.bulletins = bulletins
        self.refreshSeconds = refreshSeconds
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        bulletins = try? c.decode(JSONValue.self, forKey: .bulletins)
        refreshSeconds = c.decodeLossyIntIfPresent(forKey: .refreshSeconds)
    }
}

private extension KeyedDecodingContainer {
    func decodeLossyIntIfPresent(forKey key: Key) -> Int? {
        if let value = try? decode(Int.self, forKey: key) { return value }
        if let value = try? decode(Double.self, forKey: key) { return Int(value) }
        if let value = try? decode(String.self, forKey: key) { return Int(value) }
        return nil
    }
}

// MARK: - Bulletin («Объявление» on the Home screen)

/// A server announcement card (`utils/domain/bulletin/Bulletin` in Anixart v11).
public struct Bulletin: Hashable, Identifiable, Sendable {
    public struct Icon: Hashable, Sendable {
        public let url: String
        /// Tint the picture with the accent colour (an icon) instead of showing it as a picture.
        public let tint: Bool
        /// A tinted icon on a round accent-coloured plate.
        public let badge: Bool
    }

    /// `type`: 1 info dialog, 2 toast, 3 release, 4 collection, 5 link, 6 hide the card, 7 app icon.
    public struct Action: Hashable, Sendable {
        public let type: Int
        public let value: String
    }

    public struct Button: Hashable, Sendable {
        public let text: String
        /// `filled`, `tonal` or `text`.
        public let style: String
        public let action: Action
        public let colorLight: String?
        public let colorDark: String?
        public let textColorLight: String?
        public let textColorDark: String?
    }

    public struct Stroke: Hashable, Sendable {
        public let width: Double
        public let color: String?
        public let colorEnd: String?
        public let angle: String?
        /// `solid`, `dashed` or `dotted`.
        public let style: String
        public let dash: Double
        public let gap: Double
    }

    /// Same fields as a profile showcase theme.
    public struct Theme: Hashable, Sendable {
        public let enabled: Bool
        public let gradientStartColor: String?
        public let gradientEndColor: String?
        public let gradientAngle: String?
        public let iconResName: String?
        public let iconUrl: String?
        public let iconColor: String?
        public let iconAlpha: Double?
        public let iconDensity: String?
        public let iconSize: String?
        public let animationEnabled: Bool
        public let animationSpeed: String?
        public let backgroundUrl: String?
        public let backgroundMode: String?
        public let backgroundAlpha: Double?
    }

    public let id: Int64
    public let title: String?
    public let text: String?
    public let icon: Icon?
    public let accentLight: String?
    public let accentDark: String?
    public let titleColorLight: String?
    public let titleColorDark: String?
    public let textColorLight: String?
    public let textColorDark: String?
    /// `solid`, `outline` or `tonal`.
    public let surface: String
    public let surfaceDark: String?
    public let theme: Theme?
    public let themeDark: Theme?
    public let stroke: Stroke?
    public let strokeDark: Stroke?
    public let action: Action?
    public let buttons: [Button]
    public let isDismissible: Bool
    public let dismissHours: Int?
    /// Unix time, seconds.
    public let endsAt: Int64?

    /// Parses one card the way `Bulletin.Companion` does; `nil` without an id or without any text.
    public static func parse(_ json: JSONValue) -> Bulletin? {
        guard case .object(let o) = json else { return nil }
        let id = longValue(o["id"]) ?? 0
        let title = string(o, "title")
        let text = string(o, "text")
        guard id > 0, title != nil || text != nil else { return nil }

        var icon: Icon?
        if case .object(let i)? = o["icon"] {
            if let url = string(i, "url") {
                let tint = bool(i, "tint", default: true)
                let badge = tint ? bool(i, "badge", default: true) : false
                icon = Icon(url: url, tint: tint, badge: badge)
            }
        }

        let surfaceRaw = string(o, "surface")
        let surface = (surfaceRaw == "solid" || surfaceRaw == "outline") ? surfaceRaw! : "tonal"
        let surfaceDarkRaw = string(o, "surface_dark")
        let surfaceDark = ["tonal", "solid", "outline"].contains(surfaceDarkRaw ?? "") ? surfaceDarkRaw : nil

        var buttons: [Button] = []
        if case .array(let items)? = o["buttons"] {
            for item in items {
                guard case .object(let b) = item,
                      let text = string(b, "text"),
                      case .object(let a)? = b["action"],
                      let action = parseAction(a) else { continue }
                let styleRaw = string(b, "style")
                let style = (styleRaw == "tonal" || styleRaw == "text") ? styleRaw! : "filled"
                buttons.append(Button(
                    text: text,
                    style: style,
                    action: action,
                    colorLight: string(b, "color_light"),
                    colorDark: string(b, "color_dark"),
                    textColorLight: string(b, "text_color_light"),
                    textColorDark: string(b, "text_color_dark")
                ))
            }
        }

        let dismissHours = intValue(o["dismiss_hours"]) ?? 0
        let endsAt = longValue(o["ends_at"]) ?? 0

        return Bulletin(
            id: id,
            title: title,
            text: text,
            icon: icon,
            accentLight: string(o, "accent_light"),
            accentDark: string(o, "accent_dark"),
            titleColorLight: string(o, "title_color_light"),
            titleColorDark: string(o, "title_color_dark"),
            textColorLight: string(o, "text_color_light"),
            textColorDark: string(o, "text_color_dark"),
            surface: surface,
            surfaceDark: surfaceDark,
            theme: object(o, "theme").map(parseTheme),
            themeDark: object(o, "theme_dark").map(parseTheme),
            stroke: object(o, "stroke").map(parseStroke),
            strokeDark: object(o, "stroke_dark").map(parseStroke),
            action: object(o, "action").flatMap(parseAction),
            buttons: Array(buttons.prefix(2)),
            isDismissible: bool(o, "dismissible", default: true),
            dismissHours: dismissHours > 0 ? dismissHours : nil,
            endsAt: endsAt > 0 ? endsAt : nil
        )
    }

    /// Parses the stored/received array; invalid entries are skipped.
    public static func parseList(_ json: JSONValue?) -> [Bulletin] {
        guard case .array(let items)? = json else { return [] }
        return items.compactMap(parse)
    }

    // MARK: Parsing helpers (org.json semantics)

    private static func parseAction(_ a: [String: JSONValue]) -> Action? {
        let type = intValue(a["type"]) ?? 0
        guard (1...8).contains(type) else { return nil }
        return Action(type: type, value: string(a, "value") ?? "")
    }

    private static func parseStroke(_ s: [String: JSONValue]) -> Stroke {
        let styleRaw = string(s, "style")
        let style = (styleRaw == "dashed" || styleRaw == "dotted") ? styleRaw! : "solid"
        return Stroke(
            width: clamp(double(s, "width") ?? 0, 0, 12),
            color: string(s, "color"),
            colorEnd: string(s, "color_end"),
            angle: string(s, "angle"),
            style: style,
            dash: clamp(double(s, "dash") ?? 8, 0.5, 96),
            gap: clamp(double(s, "gap") ?? 4, 0.5, 96)
        )
    }

    private static func parseTheme(_ t: [String: JSONValue]) -> Theme {
        Theme(
            enabled: bool(t, "theme_enabled", default: true),
            gradientStartColor: string(t, "theme_gradient_start_color"),
            gradientEndColor: string(t, "theme_gradient_end_color"),
            gradientAngle: string(t, "theme_gradient_angle"),
            iconResName: string(t, "theme_icon_res_name"),
            iconUrl: string(t, "theme_icon_url"),
            iconColor: string(t, "theme_icon_color"),
            iconAlpha: double(t, "theme_icon_alpha"),
            iconDensity: string(t, "theme_icon_density"),
            iconSize: string(t, "theme_icon_size"),
            animationEnabled: bool(t, "theme_animation_enabled", default: false),
            animationSpeed: string(t, "theme_animation_speed"),
            backgroundUrl: string(t, "theme_background_url"),
            backgroundMode: string(t, "theme_background_mode"),
            backgroundAlpha: double(t, "theme_background_alpha")
        )
    }

    private static func object(_ o: [String: JSONValue], _ key: String) -> [String: JSONValue]? {
        if case .object(let value)? = o[key] { return value }
        return nil
    }

    /// `optString`, trimmed; empty or `null` → `nil`.
    private static func string(_ o: [String: JSONValue], _ key: String) -> String? {
        let raw: String
        switch o[key] {
        case .string(let value)?: raw = value
        case .number(let value)?:
            raw = value == value.rounded() && abs(value) < 1e15 ? String(Int64(value)) : String(value)
        case .bool(let value)?: raw = value ? "true" : "false"
        default: return nil
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func double(_ o: [String: JSONValue], _ key: String) -> Double? {
        switch o[key] {
        case .number(let value)?: return value.isNaN ? nil : value
        case .string(let value)?: return Double(value.trimmingCharacters(in: .whitespaces))
        default: return nil
        }
    }

    private static func bool(_ o: [String: JSONValue], _ key: String, default fallback: Bool) -> Bool {
        switch o[key] {
        case .bool(let value)?: return value
        case .string(let value)?:
            switch value.lowercased() {
            case "true": return true
            case "false": return false
            default: return fallback
            }
        default: return fallback
        }
    }

    private static func longValue(_ value: JSONValue?) -> Int64? {
        switch value {
        case .number(let number)?: return number.isFinite ? Int64(number) : nil
        case .string(let text)?: return Int64(text.trimmingCharacters(in: .whitespaces))
            ?? Double(text.trimmingCharacters(in: .whitespaces)).map { Int64($0) }
        default: return nil
        }
    }

    private static func intValue(_ value: JSONValue?) -> Int? {
        longValue(value).map { Int(clamping: $0) }
    }

    private static func clamp(_ value: Double, _ low: Double, _ high: Double) -> Double {
        min(max(value, low), high)
    }
}

// MARK: - Showing and hiding (`utils/domain/bulletin/Bulletins`)

public enum BulletinSchedule {
    /// The one card to show: the first that has not ended and is not hidden right now.
    public static func active(
        _ bulletins: [Bulletin],
        dismissals: [Int64: Int64],
        nowMillis: Int64
    ) -> Bulletin? {
        let nowSeconds = nowMillis / 1000
        return bulletins.first { bulletin in
            let ended = bulletin.endsAt.map { nowSeconds >= $0 } ?? false
            let hidden = dismissals[bulletin.id].map { nowMillis < $0 } ?? false
            return !ended && !hidden
        }
    }

    /// Hides `bulletin` for `dismiss_hours` (forever without it); keeps the 50 newest ids.
    public static func dismiss(
        _ bulletin: Bulletin,
        in dismissals: [Int64: Int64],
        nowMillis: Int64
    ) -> [Int64: Int64] {
        let until: Int64 = bulletin.dismissHours.map { nowMillis + Int64($0) * 3_600_000 } ?? Int64.max
        var kept = dismissals.filter { $0.value > nowMillis }
        kept[bulletin.id] = until
        let newest = kept.sorted { $0.key > $1.key }.prefix(50)
        return Dictionary(uniqueKeysWithValues: newest.map { ($0.key, $0.value) })
    }

    /// `BULLETIN_DISMISSALS`: `id:untilMillis` pairs joined with `;`, newest id first.
    public static func encodeDismissals(_ dismissals: [Int64: Int64]) -> String {
        dismissals.sorted { $0.key > $1.key }
            .map { "\($0.key):\($0.value)" }
            .joined(separator: ";")
    }

    public static func decodeDismissals(_ text: String) -> [Int64: Int64] {
        var result: [Int64: Int64] = [:]
        for part in text.split(separator: ";") {
            let pieces = part.split(separator: ":", maxSplits: 1)
            guard pieces.count == 2, let id = Int64(pieces[0]), let until = Int64(pieces[1]) else { continue }
            result[id] = until
        }
        return result
    }
}
