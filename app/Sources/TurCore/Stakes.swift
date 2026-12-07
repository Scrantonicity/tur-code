import Foundation

/// A way out of a running block that has a price.
public enum Exit: Equatable, Sendable { case partOfWork, endEarly }

/// How the day looks: calm, split after two leaks, party once the latest block held.
public enum Mood: Equatable, Sendable { case calm, split, party }

/// What leaving a block costs: a leak is counted, the next exit waits longer, and the bricks of that block are hollow.
public enum Stakes {
    /// Each app let through, each urgent exit, an end by the user before the planned end with the goal not ticked,
    /// and a quit.
    public static func leaks(in s: BlockSummary) -> Int {
        let early = s.endedBy == .user && s.plannedMinutes > 0 && s.focusedSeconds < s.plannedMinutes * 60 && !s.goalDone
        return s.allowedApps.count + s.urgents + (early ? 1 : 0) + (s.endedBy == .quit ? 1 : 0)
    }

    public static func solidBricks(_ summary: BlockSummary) -> Bool { leaks(in: summary) == 0 }

    public static func leaksToday(asOf date: Date, entries: [LogEntry], calendar: Calendar) -> Int {
        today(date, entries, calendar).reduce(0) { $0 + leaks(in: $1) }
    }

    /// Seconds the exit has to be held, nil when it is not offered. `leaksToday` is the count before this exit.
    /// A hold is a deliberate press, never a wait: a hold of a minute was met in use and could not be borne (D81).
    /// The price of leaving is what is counted and shown (a leak, hollow bricks), not time spent pressing.
    public static func hold(for exit: Exit, leaksToday: Int, locked: Bool) -> Int? {
        switch exit {
        case .partOfWork: return locked ? nil : leaksToday > 0 ? 3 : 0
        case .endEarly: return locked ? 5 : 3
        }
    }

    /// Minutes already put into the brick in progress, which leaving now does not count.
    public static func lostMinutes(focusedSeconds: Int) -> Int {
        max(focusedSeconds, 0) % Measures.countedSeconds / 60
    }

    public static func mood(asOf date: Date, entries: [LogEntry], calendar: Calendar) -> Mood {
        let blocks = today(date, entries, calendar)
        if let last = blocks.last, solidBricks(last) { return .party }
        return blocks.reduce(0) { $0 + leaks(in: $1) } >= 2 ? .split : .calm
    }

    /// The blocks that started on this day, in the order of the log.
    private static func today(_ date: Date, _ entries: [LogEntry], _ calendar: Calendar) -> [BlockSummary] {
        entries.compactMap {
            if case .blockEnded(let s) = $0.event, calendar.isDate(s.startedAt, inSameDayAs: date) { return s }
            return nil
        }
    }
}
