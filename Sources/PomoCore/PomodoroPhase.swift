import Foundation

public enum PomodoroPhase: String, Codable, Equatable, Hashable, CaseIterable, Sendable {
    case focus
    case shortBreak
    case longBreak

    public var title: String {
        switch self {
        case .focus:
            return "Focus"
        case .shortBreak:
            return "Short Break"
        case .longBreak:
            return "Long Break"
        }
    }

    public var shortTitle: String {
        switch self {
        case .focus:
            return "Focus"
        case .shortBreak:
            return "Short"
        case .longBreak:
            return "Long"
        }
    }

    public var isBreak: Bool {
        self != .focus
    }

    /// The next phase when manually cycling via Skip: Focus -> Short Break -> Long Break -> Focus.
    public var nextSkipPhase: PomodoroPhase {
        switch self {
        case .focus:
            return .shortBreak
        case .shortBreak:
            return .longBreak
        case .longBreak:
            return .focus
        }
    }

    public var completionTitle: String {
        switch self {
        case .focus:
            return "Focus Complete"
        case .shortBreak:
            return "Short Break Over"
        case .longBreak:
            return "Long Break Over"
        }
    }

    public func completionBody(nextPhase: PomodoroPhase) -> String {
        switch nextPhase {
        case .shortBreak:
            return "Time for a short break."
        case .longBreak:
            return "Great work. Time for a long break."
        case .focus:
            return "Ready for your next focus session."
        }
    }
}
