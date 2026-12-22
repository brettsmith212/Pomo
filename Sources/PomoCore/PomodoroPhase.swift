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

    public var isBreak: Bool {
        self != .focus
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
