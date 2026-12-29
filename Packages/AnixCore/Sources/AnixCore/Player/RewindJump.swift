import Foundation

/// The jump offered over an opening or an ending that has no marks. The place and the length are
/// guessed from the length of the episode, the same way as in the original app.
public enum RewindJump {
    private static let minute: TimeInterval = 60

    /// Where the ending of an unmarked episode probably starts.
    public static func endingStart(duration: TimeInterval) -> TimeInterval {
        max(duration - (duration < 40 * minute ? 4 : 10) * minute, duration * 2 / 3)
    }

    /// - Parameter setting: `PlayerSettings.rewindSeconds`.
    /// - Returns: seconds to jump, `nil` when there is nothing to offer at this moment.
    public static func seconds(
        at time: TimeInterval,
        duration: TimeInterval,
        marks: SkipMarks?,
        isChinese: Bool,
        setting: Int
    ) -> Int? {
        guard setting != 0, duration >= 7 * minute, time >= 0 else { return nil }
        let isShortChinese = isChinese && duration < 40 * minute

        let isEnding: Bool
        if time < min((isShortChinese ? 4 : 6) * minute, duration / 3) {
            isEnding = false
        } else if time >= endingStart(duration: duration), time < duration - minute {
            isEnding = true
        } else {
            return nil
        }
        guard (isEnding ? marks?.ending : marks?.opening) == nil else { return nil }

        if setting > 0 { return setting }
        if duration < 18 * minute { return isEnding ? 85 : 55 }
        if isShortChinese { return 95 }
        return isEnding && duration >= 40 * minute ? 150 : 85
    }
}

/// When to ask for the links of the next episode, so that it opens without waiting.
public enum NextEpisodePreparation {
    /// Links expire, so older ones are requested again.
    public static let linksLifetime: TimeInterval = 30 * 60

    /// A minute before the ending, but not in the first half of the episode.
    public static func isDue(at time: TimeInterval, duration: TimeInterval, marks: SkipMarks?) -> Bool {
        guard duration > 0 else { return false }
        let ending = marks?.ending?.start ?? RewindJump.endingStart(duration: duration)
        return time >= max(min(ending, duration) - 60, duration / 2)
    }
}
