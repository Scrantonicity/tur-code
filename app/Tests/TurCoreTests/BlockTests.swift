import Testing
import Foundation
@testable import TurCore

private func started(planned: Int = 25) -> Block {
    Block.start(id: "b1", laneID: "s", plannedMinutes: planned, goal: "פרק 3", now: at(2026, 12, 9, 10))
}

@Test func focusedTimeExcludesPauseBreakAndUrgent() {
    var b = started()
    b.pause(now: at(2026, 12, 9, 10, 5))
    b.resume(now: at(2026, 12, 9, 10, 8))
    b.startBreak(minutes: 10, now: at(2026, 12, 9, 10, 10))
    #expect(b.phase == .onBreak(until: at(2026, 12, 9, 10, 20)))
    #expect(b.tick(now: at(2026, 12, 9, 10, 18)) == .none)
    #expect(b.tick(now: at(2026, 12, 9, 10, 19)) == .breakEndsSoon)
    #expect(b.tick(now: at(2026, 12, 9, 10, 19, 30)) == .none)
    #expect(b.tick(now: at(2026, 12, 9, 10, 21)) == .breakEnded)
    #expect(b.phase == .running)
    b.startUrgent(reason: "דחוף", now: at(2026, 12, 9, 10, 25))
    b.endUrgent(now: at(2026, 12, 9, 10, 40))
    let s = b.end(by: .user, goalDone: false, now: at(2026, 12, 9, 10, 45))
    #expect(s.focusedSeconds == 16 * 60)               // the clock starts again at the tick that ended the break
    #expect(s.breaks == 1)
    #expect(s.urgents == 1)
    #expect(!s.isClean)
}

@Test func thePlannedEndIsAnnouncedOnceAndOvertimeCounts() {
    var b = started()
    #expect(b.tick(now: at(2026, 12, 9, 10, 24)) == .none)
    #expect(b.remainingSeconds == 60)
    #expect(b.tick(now: at(2026, 12, 9, 10, 25)) == .plannedEnd)
    #expect(b.tick(now: at(2026, 12, 9, 10, 26)) == .none)
    #expect(b.remainingSeconds == -60)
    let s = b.end(by: .user, goalDone: false, now: at(2026, 12, 9, 10, 30))
    #expect(s.isClean)
    #expect(s.focusedSeconds == 30 * 60)
}

@Test func closesByItselfAtTwiceThePlannedLengthAndAStopwatchAtFourHours() {
    var b = started()
    b.pause(now: at(2026, 12, 9, 10, 10))          // paused under a receipt that was left open: the pause does not run out
    #expect(b.tick(now: at(2026, 12, 9, 10, 49), holdPause: true) == .none)
    guard case .autoClosed(let s) = b.tick(now: at(2026, 12, 9, 10, 50), holdPause: true) else { Issue.record("not closed"); return }
    #expect(s.endedBy == .auto)
    #expect(s.focusedSeconds == 600)
    #expect(!s.isClean)
    var w = started(planned: 0)
    #expect(w.remainingSeconds == nil)
    #expect(w.tick(now: at(2026, 12, 9, 13, 59)) == .none)
    guard case .autoClosed = w.tick(now: at(2026, 12, 9, 14, 0)) else { Issue.record("not closed"); return }
}

@Test func jumpsFastReturnsTicketsAndAllowedApps() {
    var b = started()
    b.recordJump(bundleID: "com.example.chat", now: at(2026, 12, 9, 10, 1, 0))
    let fast = b.recordReturn(now: at(2026, 12, 9, 10, 1, 15))
    #expect(fast)
    b.recordJump(bundleID: "com.example.chat", now: at(2026, 12, 9, 10, 2, 0))
    let slow = b.recordReturn(now: at(2026, 12, 9, 10, 2, 16))
    #expect(!slow)
    b.recordTicket()
    b.allow(bundleID: "com.example.editor")
    b.allow(bundleID: "com.example.editor")
    let s = b.end(by: .user, goalDone: true, now: at(2026, 12, 9, 10, 5))
    #expect(s.jumps == 2)
    #expect(s.fastReturns == 1)
    #expect(s.tickets == 1)
    #expect(s.allowedApps == ["com.example.editor"])
    #expect(!s.isClean)
}

@Test func aClockSetBackwardsNeverSubtractsTime() {
    var b = started()
    _ = b.tick(now: at(2026, 12, 9, 10, 10))
    _ = b.tick(now: at(2026, 12, 9, 10, 5))
    #expect(b.focusedSeconds == 600)
    _ = b.tick(now: at(2026, 12, 9, 10, 7))
    #expect(b.focusedSeconds == 720)
}

@Test func restoringAfterTurWasClosed() {
    var b = started()
    _ = b.tick(now: at(2026, 12, 9, 10, 10))
    var short = b
    #expect(short.restore(now: at(2026, 12, 9, 10, 14)) == nil)
    #expect(short.focusedSeconds == 600)
    _ = short.tick(now: at(2026, 12, 9, 10, 15))
    #expect(short.focusedSeconds == 660)
    var long = b
    let s = long.restore(now: at(2026, 12, 9, 10, 16))
    #expect(s?.endedBy == .quit)
    #expect(s?.endedAt == at(2026, 12, 9, 10, 10))
    #expect(s?.focusedSeconds == 600)
}

// Final review, I6: the Mac was closed for more than five minutes in a block. tur was not closed and the user did not
// leave, so the block ends as one tur closed: not "tur was closed in the middle of the block", and not a leak.
@Test func aSleepOfMoreThanFiveMinutesEndsTheBlockWithoutALeak() {
    var asleep = started()
    _ = asleep.tick(now: at(2026, 12, 9, 10, 10))
    var closed = asleep
    let woke = asleep.restore(now: at(2026, 12, 9, 10, 16), by: .auto)
    #expect(woke?.endedBy == .auto)
    #expect(woke?.endedAt == at(2026, 12, 9, 10, 10))
    #expect(woke?.focusedSeconds == 600)
    #expect(woke.map(Stakes.leaks(in:)) == 0)
    // tur itself was closed for that long, and opened again: that is still a quit, and a leak.
    #expect(closed.restore(now: at(2026, 12, 9, 10, 16)).map(Stakes.leaks(in:)) == 1)
}

// Final review, Minor 20: a break that ended while the Mac slept counted the sleep as focus.
@Test func aBreakThatEndsWhileTheMacSleepsAddsNoFocus() {
    var b = started()
    b.startBreak(minutes: 10, now: at(2026, 12, 9, 10, 5))        // until 10:15
    #expect(b.tick(now: at(2026, 12, 9, 10, 13)) == .none)        // the Mac sleeps here, and wakes at 10:17
    #expect(b.restore(now: at(2026, 12, 9, 10, 17)) == nil)
    #expect(b.tick(now: at(2026, 12, 9, 10, 17, 1)) == .breakEnded)
    #expect(b.focusedSeconds == 5 * 60)
    #expect(b.tick(now: at(2026, 12, 9, 10, 18, 1)) == .none)
    #expect(b.focusedSeconds == 6 * 60)
}

@Test func aPauseEndsByItselfAfterFiveMinutes() {
    var b = started()
    b.pause(now: at(2026, 12, 9, 10, 5))
    #expect(b.pauseEndsIn(now: at(2026, 12, 9, 10, 6)) == 240)
    #expect(b.tick(now: at(2026, 12, 9, 10, 9, 59)) == .none)
    #expect(b.phase == .paused)
    #expect(b.tick(now: at(2026, 12, 9, 10, 10, 30)) == .pauseEnded)
    #expect(b.phase == .running)
    #expect(b.pauseEndsIn(now: at(2026, 12, 9, 10, 11)) == nil)
    #expect(b.focusedSeconds == 5 * 60)                // the clock starts again at the tick that ended the pause
    #expect(b.tick(now: at(2026, 12, 9, 10, 11)) == .none)
    #expect(b.focusedSeconds == 5 * 60 + 30)

    // While the receipt is open the pause is held, and its five minutes start when it is let go.
    b.pause(now: at(2026, 12, 9, 10, 12))
    #expect(b.tick(now: at(2026, 12, 9, 10, 30), holdPause: true) == .none)
    #expect(b.phase == .paused)
    #expect(b.tick(now: at(2026, 12, 9, 10, 34, 59)) == .none)
    #expect(b.tick(now: at(2026, 12, 9, 10, 35)) == .pauseEnded)

    // A pause the user ends leaves nothing behind.
    b.pause(now: at(2026, 12, 9, 10, 40))
    b.resume(now: at(2026, 12, 9, 10, 41))
    b.pause(now: at(2026, 12, 9, 10, 50))
    #expect(b.pauseEndsIn(now: at(2026, 12, 9, 10, 50)) == 300)
}

@Test func aLockedBlockKeepsItsPromiseAndAnOlderFileStillOpens() throws {
    #expect(!started().locked)
    let locked = Block.start(id: "b2", laneID: "s", plannedMinutes: 25, goal: "", now: at(2026, 12, 9, 10), locked: true)
    #expect(locked.locked)
    #expect(try JSONDecoder().decode(Block.self, from: JSONEncoder().encode(locked)).locked)

    // Final review, I8: a break opens the listed apps for ten minutes, and the promise was that none opens until the
    // end of the block. A locked block offers no break, and takes none.
    #expect(started().offersBreak && !locked.offersBreak)
    var kept = locked
    kept.startBreak(minutes: 10, now: at(2026, 12, 9, 10, 5))
    #expect(kept.phase == .running && kept.breaks == 0)
    #expect(kept.tick(now: at(2026, 12, 9, 10, 6)) == .none)
    #expect(kept.focusedSeconds == 6 * 60)

    // A block saved before there was a lock or a pause that runs out: neither field is in the file.
    var old = started()
    old.pause(now: at(2026, 12, 9, 10, 5))
    var fields = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as? [String: Any])
    fields["lockedFlag"] = nil
    fields["pausedAt"] = nil
    var read = try JSONDecoder().decode(Block.self, from: JSONSerialization.data(withJSONObject: fields))
    #expect(!read.locked)
    #expect(read.phase == .paused)
    #expect(read.tick(now: at(2026, 12, 9, 10, 20)) == .none)      // its five minutes start now
    #expect(read.tick(now: at(2026, 12, 9, 10, 25)) == .pauseEnded)
}
