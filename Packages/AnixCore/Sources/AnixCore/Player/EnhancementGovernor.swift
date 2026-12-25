import Foundation

/// Picks the strongest tier the device can sustain, judging by the GPU time of real frames.
public struct EnhancementGovernor: Sendable {
    /// Slower than this many budgets is too much for the middle tier as well: go straight to the lightest one.
    static let hopelessFactor = 3.0
    /// The first frames are slow because the GPU is still raising its clock.
    static let warmUpFrames = 4
    static let calibrationFrames = 12
    static let watchFrames = 72

    /// `nil` when even the lightest tier is too heavy.
    public private(set) var tier: EnhancementTier?
    private var samples: [TimeInterval] = []
    private var framesToIgnore = EnhancementGovernor.warmUpFrames
    private var isCalibrated = false

    public init(startingAt tier: EnhancementTier = .medium) {
        self.tier = tier
    }

    /// Seconds of GPU time a frame may take. Follows the frame rate of the video: the GPU lowers its
    /// clock under a light load, so a fixed limit would punish devices that keep up easily.
    public static func budget(frameDuration: TimeInterval, rate: Double) -> TimeInterval {
        min(max(frameDuration / max(rate, 1) * 0.6, 0.010), 0.025)
    }

    /// Returns `true` when the tier has changed.
    @discardableResult
    public mutating func record(_ cost: TimeInterval, budget: TimeInterval) -> Bool {
        guard let tier, cost.isFinite, cost > 0 else { return false }
        if framesToIgnore > 0 {
            framesToIgnore -= 1
            return false
        }
        samples.append(cost)
        guard samples.count >= (isCalibrated ? Self.watchFrames : Self.calibrationFrames) else { return false }
        let median = samples.sorted()[samples.count / 2]
        samples.removeAll(keepingCapacity: true)
        guard median > budget else {
            isCalibrated = true
            return false
        }
        move(to: tier == .medium && median > budget * Self.hopelessFactor ? .lite : tier.next)
        return true
    }

    /// For an overheated device. The lightest tier stays: it costs next to nothing.
    @discardableResult
    public mutating func coolDown() -> Bool {
        guard let next = tier?.next else { return false }
        move(to: next)
        return true
    }

    private mutating func move(to next: EnhancementTier?) {
        tier = next
        samples.removeAll(keepingCapacity: true)
        framesToIgnore = Self.warmUpFrames
        isCalibrated = false
    }
}
