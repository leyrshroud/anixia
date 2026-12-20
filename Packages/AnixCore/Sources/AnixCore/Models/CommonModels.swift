import Foundation

public struct APIResponse: Decodable, Sendable {
    public let code: Int

    public init(code: Int = 0) {
        self.code = code
    }

    enum CodingKeys: String, CodingKey {
        case code
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.code = (try? container.decode(Int.self, forKey: .code)) ?? 0
    }
}

public struct PageableResponse<T: Decodable & Sendable>: Decodable, Sendable {
    public let code: Int
    public let content: [T]
    public let totalCount: Int
    public let totalPageCount: Int
    public let currentPage: Int

    public init(
        code: Int = 0,
        content: [T] = [],
        totalCount: Int = 0,
        totalPageCount: Int = 0,
        currentPage: Int = 0
    ) {
        self.code = code
        self.content = content
        self.totalCount = totalCount
        self.totalPageCount = totalPageCount
        self.currentPage = currentPage
    }

    enum CodingKeys: String, CodingKey {
        case code
        case content
        case totalCount = "total_count"
        case totalPageCount = "total_page_count"
        case currentPage = "current_page"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.code = (try? container.decode(Int.self, forKey: .code)) ?? 0
        self.content = (try? container.decode([T].self, forKey: .content)) ?? []
        self.totalCount = (try? container.decode(Int.self, forKey: .totalCount)) ?? self.content.count
        self.totalPageCount = (try? container.decode(Int.self, forKey: .totalPageCount)) ?? 1
        self.currentPage = (try? container.decode(Int.self, forKey: .currentPage)) ?? 0
    }

    public var hasMorePages: Bool {
        if totalPageCount > 0 {
            return currentPage + 1 < totalPageCount
        }
        return !content.isEmpty
    }
}

public enum BookmarkType: Int, CaseIterable, Codable, Sendable, Identifiable {
    case watching = 1
    case inPlans = 2
    case completed = 3
    case holdOn = 4
    case dropped = 5

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .watching: return "Смотрю"
        case .inPlans: return "В планах"
        case .completed: return "Просмотрено"
        case .holdOn: return "Отложено"
        case .dropped: return "Брошено"
        }
    }

    public var systemImage: String {
        switch self {
        case .watching: return "play.circle.fill"
        case .inPlans: return "clock.fill"
        case .completed: return "checkmark.circle.fill"
        case .holdOn: return "pause.circle.fill"
        case .dropped: return "xmark.circle.fill"
        }
    }
}

public enum BookmarkSortType: Int, CaseIterable, Codable, Sendable, Identifiable {
    case newToOldAddTime = 1
    case oldToNewAddTime = 2
    case newToOldYear = 3
    case oldToNewYear = 4
    case alphabetAToZ = 5
    case alphabetZToA = 6

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .newToOldAddTime: return "Недавно добавленные"
        case .oldToNewAddTime: return "Давно добавленные"
        case .newToOldYear: return "По году (новые)"
        case .oldToNewYear: return "По году (старые)"
        case .alphabetAToZ: return "По названию (А–Я)"
        case .alphabetZToA: return "По названию (Я–А)"
        }
    }
}

public enum ReleaseStatusKind: Int, CaseIterable, Codable, Sendable, Identifiable {
    case unknown = 0
    case finished = 1
    case airing = 2
    case announced = 3

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .unknown: return "Неизвестно"
        case .finished: return "Вышел"
        case .airing: return "Онгоинг"
        case .announced: return "Анонс"
        }
    }
}

public enum ReleaseCategoryKind: Int, CaseIterable, Codable, Sendable, Identifiable {
    case unknown = 0
    case series = 1
    case movie = 2
    case ova = 3
    case special = 6

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .unknown: return "Другое"
        case .series: return "Сериал"
        case .movie: return "Фильм"
        case .ova: return "OVA"
        case .special: return "Спешл"
        }
    }

    public static var filterableCases: [ReleaseCategoryKind] {
        [.series, .movie, .ova, .special]
    }
}

public enum FilterSort: Int, CaseIterable, Codable, Sendable, Identifiable {
    case dateUpdateDesc = 0
    case gradeDesc = 1
    case yearDesc = 2
    case popularDesc = 3
    case dateUpdateAsc = 4
    case gradeAsc = 5
    case yearAsc = 6
    case popularAsc = 7

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .dateUpdateDesc: return "По обновлению (новые)"
        case .gradeDesc: return "По оценке (высокие)"
        case .yearDesc: return "По году (новые)"
        case .popularDesc: return "По популярности"
        case .dateUpdateAsc: return "По обновлению (старые)"
        case .gradeAsc: return "По оценке (низкие)"
        case .yearAsc: return "По году (старые)"
        case .popularAsc: return "Менее популярные"
        }
    }
}

public enum FilterGenresMode: Int, CaseIterable, Codable, Sendable, Identifiable {
    case all = 0
    case any = 1
    case exclude = 2

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .all: return "Все выбранные"
        case .any: return "Любой из"
        case .exclude: return "Исключить"
        }
    }
}

public enum AgeRating: Int, CaseIterable, Codable, Sendable, Identifiable {
    case g = 1
    case pg = 2
    case pg13 = 3
    case r17 = 4
    case rPlus = 5

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .g: return "0+"
        case .pg: return "6+"
        case .pg13: return "12+"
        case .r17: return "16+"
        case .rPlus: return "18+"
        }
    }
}

public enum AnimeSeason: Int, CaseIterable, Codable, Sendable, Identifiable {
    case winter = 1
    case spring = 2
    case summer = 3
    case autumn = 4

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .winter: return "Зима"
        case .spring: return "Весна"
        case .summer: return "Лето"
        case .autumn: return "Осень"
        }
    }
}

public extension KeyedDecodingContainer {
    func decodeLossyInt(forKey key: Key, default defaultValue: Int = 0) -> Int {
        if let value = try? decode(Int.self, forKey: key) { return value }
        if let value = try? decode(Double.self, forKey: key), let int = Int.lossyExact(value) { return int }
        if let raw = try? decode(String.self, forKey: key), let value = Int(raw) { return value }
        return defaultValue
    }

    func decodeLossyOptionalInt(forKey key: Key) -> Int? {
        if let value = try? decode(Int.self, forKey: key) { return value }
        if let value = try? decode(Double.self, forKey: key), let int = Int.lossyExact(value) { return int }
        if let raw = try? decode(String.self, forKey: key) { return Int(raw) }
        return nil
    }

    func decodeLossyDouble(forKey key: Key, default defaultValue: Double = 0) -> Double {
        if let value = try? decode(Double.self, forKey: key) { return value }
        if let value = try? decode(Int.self, forKey: key) { return Double(value) }
        if let raw = try? decode(String.self, forKey: key), let value = Double(raw) { return value }
        return defaultValue
    }

    func decodeLossyString(forKey key: Key, default defaultValue: String = "") -> String {
        if let value = try? decode(String.self, forKey: key) { return value }
        if let value = try? decode(Int.self, forKey: key) { return String(value) }
        return defaultValue
    }

    func decodeLossyBool(forKey key: Key, default defaultValue: Bool = false) -> Bool {
        if let value = try? decode(Bool.self, forKey: key) { return value }
        if let value = try? decode(Int.self, forKey: key) { return value != 0 }
        return defaultValue
    }
}

extension Int {
    /// `Int(double)` traps on NaN, infinity or out-of-range values; this returns nil instead.
    static func lossyExact(_ value: Double) -> Int? {
        guard value.isFinite, value >= Double(Int.min), value < Double(Int.max) else { return nil }
        return Int(value)
    }
}
