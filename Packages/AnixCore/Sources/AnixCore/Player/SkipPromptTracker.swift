import Foundation

/// Decides which skip button is on screen. A new segment shows its button on its own for the first
/// seconds of playback; after that it is visible only together with the player controls.
public struct SkipPromptTracker: Equatable, Sendable {
    public static let soloDuration: TimeInterval = 5

    public private(set) var segment: SkipSegment?
    private var shownFor: TimeInterval = 0

    public init() {}

    public var showsWithoutControls: Bool {
        segment != nil && shownFor < Self.soloDuration
    }

    /// - Parameter played: how long the video has been playing since the previous update.
    public mutating func update(segment newSegment: SkipSegment?, played: TimeInterval) {
        if newSegment != segment {
            segment = newSegment
            shownFor = 0
        } else if segment != nil {
            shownFor += max(0, played)
        }
    }

    public mutating func reset() {
        self = SkipPromptTracker()
    }
}
