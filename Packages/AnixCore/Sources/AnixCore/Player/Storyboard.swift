import Foundation

/// Preview frames of an episode, packed into sheets of `columns` × `rows` pictures.
public struct Storyboard: Decodable, Equatable, Sendable {
    public struct Frame: Equatable, Sendable {
        public let sheet: Int
        public let column: Int
        public let row: Int
    }

    /// Address of a sheet with `{index}` in place of its number.
    public let url: String
    public let firstIndex: Int
    public let indexDigits: Int
    public let intervalMs: Int
    public let columns: Int
    public let rows: Int

    enum CodingKeys: String, CodingKey {
        case url, columns, rows
        case firstIndex = "first_index"
        case indexDigits = "index_digits"
        case intervalMs = "interval_ms"
    }

    public init(url: String, firstIndex: Int, indexDigits: Int, intervalMs: Int, columns: Int, rows: Int) {
        self.url = url
        self.firstIndex = firstIndex
        self.indexDigits = indexDigits
        self.intervalMs = intervalMs
        self.columns = columns
        self.rows = rows
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        url = c.decodeLossyString(forKey: .url)
        firstIndex = c.decodeLossyInt(forKey: .firstIndex)
        indexDigits = c.decodeLossyInt(forKey: .indexDigits)
        intervalMs = c.decodeLossyInt(forKey: .intervalMs)
        columns = c.decodeLossyInt(forKey: .columns)
        rows = c.decodeLossyInt(forKey: .rows)
    }

    public var hasFrames: Bool {
        url.contains("{index}") && (0...20).contains(indexDigits) && intervalMs > 0 && columns > 0 && rows > 0
    }

    public func frame(at time: TimeInterval, duration: TimeInterval) -> Frame? {
        guard hasFrames, time.isFinite, duration.isFinite else { return nil }
        let interval = Double(intervalMs) / 1000
        var index = Int(min(max(time, 0) / interval, 1_000_000))
        if duration > 0 {
            // The last frame is taken in the middle of its interval.
            index = min(index, Int(min(max(duration - interval / 2, 0) / interval, 1_000_000)))
        }
        let (sheet, place) = index.quotientAndRemainder(dividingBy: columns * rows)
        return Frame(sheet: sheet, column: place % columns, row: place / columns)
    }

    public func sheetURL(_ sheet: Int) -> URL? {
        let number = String(firstIndex + sheet)
        let padded = String(repeating: "0", count: max(indexDigits - number.count, 0)) + number
        return URL(string: url.replacingOccurrences(of: "{index}", with: padded))
    }
}

struct StoryboardResponse: Decodable, Sendable {
    let storyboard: Storyboard?

    enum CodingKeys: String, CodingKey { case storyboard }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let value = try? c.decodeIfPresent(Storyboard.self, forKey: .storyboard)
        storyboard = value.flatMap { $0.hasFrames ? $0 : nil }
    }
}
