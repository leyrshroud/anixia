import Foundation

/// Remembers which bell notifications the phone already knows about, so each one is announced once.
public struct NotificationDigest: Codable, Equatable, Sendable {
    public let profileId: Int
    private var knownKeys: [String]
    private var newestTimestamp: Int

    /// The server may add a notification slightly out of order.
    private static let lateArrival = 3600
    private static let keyLimit = 300

    /// Everything already in the bell counts as known.
    public init(profileId: Int, known items: [AppNotificationItem]) {
        self.profileId = profileId
        self.knownKeys = []
        self.newestTimestamp = 0
        remember(items)
    }

    /// Unread notifications that appeared since the last call, oldest first.
    /// Older ones that merely moved up the list after a deletion are skipped.
    public mutating func takeNew(from items: [AppNotificationItem]) -> [AppNotificationItem] {
        let known = Set(knownKeys)
        let threshold = newestTimestamp - Self.lateArrival
        let fresh = items.filter { $0.isNew && $0.timestamp >= threshold && !known.contains(Self.key($0)) }
        remember(items)
        return fresh.sorted { $0.timestamp < $1.timestamp }
    }

    private mutating func remember(_ items: [AppNotificationItem]) {
        let known = Set(knownKeys)
        let added = items.map(Self.key).filter { !known.contains($0) }
        knownKeys = Array((added + knownKeys).prefix(Self.keyLimit))
        newestTimestamp = max(newestTimestamp, items.map(\.timestamp).max() ?? 0)
    }

    /// Ids are only unique within one kind of notification.
    private static func key(_ item: AppNotificationItem) -> String {
        "\(item.type):\(item.id)"
    }
}
