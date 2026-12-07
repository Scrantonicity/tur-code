import Testing
import Foundation
@testable import TurCore

private func summary(breaks: Int = 0, urgents: Int = 0, by: EndedBy = .user, planned: Int = 25, focused: Int = 1500, goalDone: Bool = false,
                    allowed: [String] = []) -> BlockSummary {
    BlockSummary(blockID: "b1", laneID: "s", startedAt: at(2026, 12, 9, 10), endedAt: at(2026, 12, 9, 10, 30),
                 plannedMinutes: planned, focusedSeconds: focused, jumps: 2, fastReturns: 1, tickets: 1,
                 breaks: breaks, urgents: urgents, allowedApps: allowed, goal: "פרק 3", goalDone: goalDone, endedBy: by)
}

@Test func cleanBlockRules() {
    #expect(summary().isClean)
    #expect(!summary(breaks: 1).isClean)
    #expect(!summary(urgents: 1).isClean)
    #expect(!summary(by: .auto).isClean)
    #expect(!summary(by: .quit).isClean)
    #expect(!summary(focused: 600).isClean)
    #expect(summary(focused: 600, goalDone: true).isClean)
    #expect(summary(planned: 0, focused: 60).isClean)
    #expect(!summary(allowed: ["com.example.chat"]).isClean)
}

@Test func appendsAndReadsBack() throws {
    let url = tempDir().appendingPathComponent("tur/log.jsonl")
    let log = EventLog(url: url)
    let a = LogEntry(at: at(2026, 12, 9, 10), event: .blockStarted(blockID: "b1", laneID: "s", plannedMinutes: 25, goal: "פרק 3"))
    let b = LogEntry(at: at(2026, 12, 9, 10, 30), event: .blockEnded(summary()))
    try log.append(a)
    try log.append(b)
    let r = log.read()
    #expect(r.entries == [a, b])
    #expect(r.skipped == 0)
    #expect(mode(url) == 0o600)
}

@Test func aTornLineIsSkippedAndCounted() throws {
    let url = tempDir().appendingPathComponent("log.jsonl")
    let log = EventLog(url: url)
    let a = LogEntry(at: at(2026, 12, 9, 10), event: .appOpened)
    try log.append(a)
    let h = try FileHandle(forWritingTo: url)
    h.seekToEndOfFile()
    h.write(Data(#"{"at":7862"#.utf8))
    try h.close()
    #expect(log.read().entries == [a])
    #expect(log.read().skipped == 1)
    try log.append(a)
    #expect(log.read().entries == [a, a])
}

@Test func aMissingLogIsEmpty() {
    let r = EventLog(url: tempDir().appendingPathComponent("none.jsonl")).read()
    #expect(r.entries.isEmpty)
    #expect(r.skipped == 0)
}
