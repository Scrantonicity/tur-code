import Testing
import Foundation
@testable import TurCore

private func ended(_ id: String, day: Int, minutes: Int = 25, clean: Bool = true) -> LogEntry {
    let start = at(2026, 12, day, 10)
    let s = BlockSummary(blockID: id, laneID: "s", startedAt: start, endedAt: start.addingTimeInterval(Double(minutes * 60)),
                         plannedMinutes: 25, focusedSeconds: minutes * 60, jumps: 0, fastReturns: 0, tickets: 0,
                         breaks: clean ? 0 : 1, urgents: 0, allowedApps: [], goal: "", goalDone: true, endedBy: .user)
    return LogEntry(at: s.endedAt, event: .blockEnded(s))
}

@Test func theStreakForgivesOneDayAWeekAndNeverShowsZero() {
    func streak(_ days: [Int], asOf: Date) -> Streak {
        Measures.streak(asOf: asOf, entries: days.enumerated().map { ended("b\($0.offset)", day: $0.element) }, calendar: jerusalem)
    }
    #expect(streak([1, 2, 3], asOf: at(2026, 12, 3, 20)) == .days(3))
    #expect(streak([1, 2, 3], asOf: at(2026, 12, 4, 8)) == .days(3))
    #expect(streak([1, 2, 3], asOf: at(2026, 12, 5, 8)) == .days(3))
    #expect(streak([1, 3], asOf: at(2026, 12, 3, 20)) == .days(2))
    #expect(streak([1, 4], asOf: at(2026, 12, 4, 20)) == .days(1))
    #expect(streak([1, 3, 5], asOf: at(2026, 12, 5, 20)) == .days(2))
    #expect(streak([1], asOf: at(2026, 12, 6, 20)) == .back)
    #expect(streak([], asOf: at(2026, 12, 6, 20)) == .none)
}

@Test func aBlockUnderTenMinutesOrWithABreakDoesNotCount() {
    let short = Measures.streak(asOf: at(2026, 12, 3, 20), entries: [ended("a", day: 3, minutes: 5)], calendar: jerusalem)
    let broken = Measures.streak(asOf: at(2026, 12, 3, 20), entries: [ended("b", day: 3, clean: false)], calendar: jerusalem)
    #expect(short == .none)
    #expect(broken == .none)
}

@Test func countsWhatWasClosedToday() {
    let entries = [                                                // the helper's blocks have the goal ticked
        ended("old", day: 8), ended("a", day: 9),
        LogEntry(at: at(2026, 12, 9, 12), event: .ticketSettled(number: 3)),
        LogEntry(at: at(2026, 12, 9, 13), event: .ticketSettled(number: 4)),
        LogEntry(at: at(2026, 12, 8, 13), event: .ticketSettled(number: 1)),
    ]
    #expect(Measures.closedToday(asOf: at(2026, 12, 9, 20), entries: entries, calendar: jerusalem) == 3)
    #expect(Measures.lastBlock(laneID: "s", entries: entries)?.blockID == "a")
    #expect(Measures.lastBlock(laneID: "none", entries: entries) == nil)
}
