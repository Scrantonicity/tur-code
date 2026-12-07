import Testing
import Foundation
@testable import TurCore

private func block(_ id: String, hour: Int, minutes: Int = 25, allowed: [String] = [], urgents: Int = 0, by: EndedBy = .user, goalDone: Bool = false, day: Int = 9) -> LogEntry {
    let start = at(2026, 12, day, hour)
    let s = BlockSummary(blockID: id, laneID: "s", startedAt: start, endedAt: start.addingTimeInterval(Double(minutes * 60)), plannedMinutes: 25,
                         focusedSeconds: minutes * 60, jumps: 0, fastReturns: 0, tickets: 0, breaks: 0, urgents: urgents,
                         allowedApps: allowed, goal: "", goalDone: goalDone, endedBy: by)
    return LogEntry(at: s.endedAt, event: .blockEnded(s))
}
private func summary(_ e: LogEntry) -> BlockSummary { if case .blockEnded(let s) = e.event { return s }; fatalError() }

@Test func countsLeaks() {
    #expect(Stakes.leaks(in: summary(block("clean", hour: 9))) == 0)
    #expect(Stakes.leaks(in: summary(block("two apps", hour: 9, allowed: ["com.example.a", "com.example.b"]))) == 2)
    #expect(Stakes.leaks(in: summary(block("early", hour: 9, minutes: 8))) == 1)
    #expect(Stakes.leaks(in: summary(block("early but done", hour: 9, minutes: 8, goalDone: true))) == 0)
    #expect(Stakes.leaks(in: summary(block("quit", hour: 9, by: .quit))) == 1)
    #expect(Stakes.leaks(in: summary(block("urgent", hour: 9, urgents: 1))) == 1)
    #expect(Stakes.solidBricks(summary(block("clean", hour: 9))))
    #expect(!Stakes.solidBricks(summary(block("early", hour: 9, minutes: 8))))
    let entries = [block("yesterday", hour: 9, allowed: ["com.example.a"], day: 8), block("a", hour: 9, allowed: ["com.example.a"]), block("b", hour: 11, minutes: 8)]
    #expect(Stakes.leaksToday(asOf: at(2026, 12, 9, 20), entries: entries, calendar: jerusalem) == 2)
}

@Test func theWaitGrowsWithTheDaysLeaksAndALockedBlockIsStricter() {
    #expect(Stakes.hold(for: .partOfWork, leaksToday: 0, locked: false) == 0)
    #expect(Stakes.hold(for: .partOfWork, leaksToday: 1, locked: false) == 3)
    #expect(Stakes.hold(for: .partOfWork, leaksToday: 9, locked: false) == 3)       // it does not grow with the day
    #expect(Stakes.hold(for: .partOfWork, leaksToday: 0, locked: true) == nil)
    #expect(Stakes.hold(for: .endEarly, leaksToday: 0, locked: false) == 3)
    #expect(Stakes.hold(for: .endEarly, leaksToday: 9, locked: false) == 3)
    #expect(Stakes.hold(for: .endEarly, leaksToday: 0, locked: true) == 5)
    // No exit is ever held longer than a few seconds.
    for leaks in 0...12 { for locked in [false, true] { for exit in [Exit.partOfWork, .endEarly] {
        #expect((Stakes.hold(for: exit, leaksToday: leaks, locked: locked) ?? 0) <= 5)
    } } }
    #expect(Stakes.lostMinutes(focusedSeconds: 7 * 60 + 30) == 7)
    #expect(Stakes.lostMinutes(focusedSeconds: 20 * 60) == 0)
}

@Test func turiMirrorsTodayAndOneCleanBlockRepairsIt() {
    func mood(_ entries: [LogEntry]) -> Mood { Stakes.mood(asOf: at(2026, 12, 9, 20), entries: entries, calendar: jerusalem) }
    #expect(mood([]) == .calm)
    #expect(mood([block("y", hour: 9, allowed: ["com.example.a", "com.example.b"], day: 8)]) == .calm)
    #expect(mood([block("a", hour: 9, allowed: ["com.example.a"])]) == .calm)
    #expect(mood([block("a", hour: 9, allowed: ["com.example.a"]), block("b", hour: 11, minutes: 8)]) == .split)
    #expect(mood([block("a", hour: 9, allowed: ["com.example.a"]), block("b", hour: 11, minutes: 8), block("c", hour: 14)]) == .party)
    #expect(mood([block("c", hour: 14)]) == .party)
}
