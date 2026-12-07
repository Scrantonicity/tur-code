import Foundation

/// Days in a row with a clean block. One missed day a week is forgiven, and the count never shows zero.
public enum Streak: Equatable, Sendable { case none, back, days(Int) }

public enum Measures {
    /// A block counts from ten focused minutes: the length of one brick.
    public static let countedSeconds = 600

    public static func streak(asOf date: Date, entries: [LogEntry], calendar: Calendar) -> Streak {
        var clean: Set<Date> = []
        for entry in entries {
            if case .blockEnded(let s) = entry.event, s.isClean, s.focusedSeconds >= countedSeconds {
                clean.insert(calendar.startOfDay(for: s.startedAt))
            }
        }
        guard !clean.isEmpty else { return .none }
        func before(_ day: Date) -> Date { calendar.date(byAdding: .day, value: -1, to: day) ?? day }
        let today = calendar.startOfDay(for: date)
        var day = clean.contains(today) ? today : before(today)
        var count = 0
        var forgiven: Date?
        while true {
            if clean.contains(day) {
                count += 1
            } else if clean.contains(before(day)),
                      forgiven.map({ (calendar.dateComponents([.day], from: day, to: $0).day ?? 0) >= 7 }) ?? true {
                forgiven = day
            } else {
                break
            }
            day = before(day)
        }
        return count == 0 ? .back : .days(count)
    }

    /// Finished things on this day: goals ticked in blocks that started on it, and tickets filed or crossed off on it.
    /// A ticket that was filed and then crossed off is one thing.
    public static func closedToday(asOf date: Date, entries: [LogEntry], calendar: Calendar) -> Int {
        var goals = 0
        var tickets: Set<Int> = []
        for entry in entries {
            switch entry.event {
            case .blockEnded(let s): if s.goalDone, calendar.isDate(s.startedAt, inSameDayAs: date) { goals += 1 }
            case .ticketSettled(let number): if calendar.isDate(entry.at, inSameDayAs: date) { tickets.insert(number) }
            default: break
            }
        }
        return goals + tickets.count
    }

    /// The lane's last block that ended, for planned against actual.
    public static func lastBlock(laneID: String, entries: [LogEntry]) -> BlockSummary? {
        for entry in entries.reversed() {
            if case .blockEnded(let s) = entry.event, s.laneID == laneID { return s }
        }
        return nil
    }
}
