import Foundation

public enum TimeFormatting {
    public static let defaultTickOvershoot: TimeInterval = 0.005

    /// Converts a remaining time interval to whole countdown display seconds using ceiling semantics:
    /// `1500.0 -> 1500`, `1499.01 -> 1500`, `1499.0 -> 1499`, `0.01 -> 1`, `<= 0 -> 0`.
    public static func displaySeconds(from remaining: TimeInterval) -> Int {
        guard remaining.isFinite, remaining > 0 else { return 0 }
        return Int(ceil(remaining))
    }

    /// Formats whole seconds as zero-padded `MM:SS` (e.g., `25:00`, `04:59`, `90:00`).
    public static func format(seconds: Int) -> String {
        let clamped = max(0, seconds)
        let minutes = clamped / 60
        let secs = clamped % 60
        return String(format: "%02d:%02d", minutes, secs)
    }

    /// Formats a remaining time interval directly as `MM:SS`.
    public static func format(remaining: TimeInterval) -> String {
        format(seconds: displaySeconds(from: remaining))
    }

    /// Computes the exact delay until the next visible second boundary (or completion at `0`),
    /// adding a tiny self-correcting overshoot so the timer wakes cleanly just after the boundary.
    public static func nextTickDelay(
        remaining: TimeInterval,
        overshoot: TimeInterval = defaultTickOvershoot
    ) -> TimeInterval {
        guard remaining.isFinite, remaining > 0 else { return 0 }
        let displayed = displaySeconds(from: remaining)
        let nextBoundary = TimeInterval(displayed - 1)
        let exactDelay = max(0, remaining - nextBoundary)
        let safeOvershoot = min(max(0, overshoot), 0.05)
        return exactDelay + safeOvershoot
    }
}
