import Foundation

/// After logging on the watch, Undo replaces Log for ~5 s, then Log returns (DECISIONS AW2).
/// Pure time-based state: the view re-evaluates it with the current date.
public struct WatchUndoWindow: Sendable, Hashable {
    public static let duration: TimeInterval = 5

    /// The logged entry (its id is the HealthKit sync identifier, AW4).
    public let entryID: UUID
    public let loggedAt: Date

    public init(entryID: UUID, loggedAt: Date) {
        self.entryID = entryID
        self.loggedAt = loggedAt
    }

    public var expiresAt: Date { loggedAt.addingTimeInterval(Self.duration) }

    /// Undo is offered at `date`. A window dated in the future (clock moved back) is closed, so
    /// Undo can never get stuck on screen.
    public func isOpen(at date: Date) -> Bool {
        loggedAt <= date && date < expiresAt
    }

    /// Seconds of Undo left at `date`, 0 when closed.
    public func remaining(at date: Date) -> TimeInterval {
        isOpen(at: date) ? expiresAt.timeIntervalSince(date) : 0
    }

    /// What the big button shows at `date`.
    public static func button(for window: WatchUndoWindow?, at date: Date) -> WatchLogButton {
        guard let window, window.isOpen(at: date) else { return .log }
        return .undo(window.entryID)
    }
}

/// The watch's one big button (DECISIONS AW2).
public enum WatchLogButton: Sendable, Hashable {
    case log
    /// Undo the entry with this id (deletes its HealthKit sample).
    case undo(UUID)
}
