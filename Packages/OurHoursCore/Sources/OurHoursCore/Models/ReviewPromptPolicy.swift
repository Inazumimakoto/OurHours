import Foundation

public struct ReviewPromptState: Codable, Sendable, Equatable {
    public var lastPromptedAt: Date?
    public var lastPromptedVersion: String?
    public var promptCount: Int

    public init(
        lastPromptedAt: Date? = nil,
        lastPromptedVersion: String? = nil,
        promptCount: Int = 0
    ) {
        self.lastPromptedAt = lastPromptedAt
        self.lastPromptedVersion = lastPromptedVersion
        self.promptCount = max(0, promptCount)
    }
}

public enum ReviewPromptPolicy {
    public static let minimumIntervalDays = 90
    public static let maxLifetimePrompts = 3

    public static func shouldRequestReview(
        state: ReviewPromptState,
        currentVersion: String,
        completedMissionCount: Int,
        metDayCount: Int,
        completedWishCount: Int,
        now: Date = Date()
    ) -> Bool {
        if state.promptCount >= maxLifetimePrompts {
            return false
        }
        if let lastVersion = state.lastPromptedVersion, lastVersion == currentVersion {
            return false
        }
        if let lastPromptedAt = state.lastPromptedAt,
           now.timeIntervalSince(lastPromptedAt) < TimeInterval(minimumIntervalDays) * 86_400 {
            return false
        }
        return completedMissionCount >= 2 || metDayCount >= 3 || completedWishCount >= 1
    }

    public static func recordingPrompt(
        from state: ReviewPromptState,
        version: String,
        at now: Date = Date()
    ) -> ReviewPromptState {
        ReviewPromptState(
            lastPromptedAt: now,
            lastPromptedVersion: version,
            promptCount: state.promptCount + 1
        )
    }
}
