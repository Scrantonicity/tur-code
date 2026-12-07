import Testing
import Foundation
@testable import TurCore

private let lane = Lane(id: "s", name: "לימודים", blockedApps: ["com.example.chat", "com.example.video"])
private func running() -> Block { Block.start(id: "b1", laneID: "s", plannedMinutes: 25, goal: "", now: at(2026, 12, 9, 10)) }

@Test func shieldsOnlyListedAppsDuringABlock() {
    var p = ShieldPolicy()
    let t = at(2026, 12, 9, 10, 1)
    #expect(p.decide(activated: "com.example.chat", block: running(), lane: lane, ownBundleID: "app.tur", now: t) == .shield)
    #expect(p.decide(activated: "com.example.notes", block: running(), lane: lane, ownBundleID: "app.tur", now: t) == .none)
    #expect(p.decide(activated: "app.tur", block: running(), lane: lane, ownBundleID: "app.tur", now: t) == .none)
    #expect(p.decide(activated: "com.example.chat", block: nil, lane: nil, ownBundleID: "app.tur", now: t) == .none)
}

@Test func exitsOpenTheShieldAndAPauseDoesNot() {
    var p = ShieldPolicy()
    let t = at(2026, 12, 9, 10, 5)
    var allowed = running()
    allowed.allow(bundleID: "com.example.chat")
    #expect(p.decide(activated: "com.example.chat", block: allowed, lane: lane, ownBundleID: "app.tur", now: t) == .none)
    var onBreak = running()
    onBreak.startBreak(minutes: 10, now: at(2026, 12, 9, 10, 2))
    #expect(p.decide(activated: "com.example.chat", block: onBreak, lane: lane, ownBundleID: "app.tur", now: t) == .none)
    var urgent = running()
    urgent.startUrgent(reason: "דחוף", now: at(2026, 12, 9, 10, 2))
    #expect(p.decide(activated: "com.example.chat", block: urgent, lane: lane, ownBundleID: "app.tur", now: t) == .none)
    var paused = running()
    paused.pause(now: at(2026, 12, 9, 10, 2))
    #expect(p.decide(activated: "com.example.video", block: paused, lane: lane, ownBundleID: "app.tur", now: t) == .shield)
}

@Test func anAppThatKeepsComingBackGetsAWindow() {
    var p = ShieldPolicy()
    let b = running()
    func chat(_ second: Int) -> ShieldDecision {
        p.decide(activated: "com.example.chat", block: b, lane: lane, ownBundleID: "app.tur", now: at(2026, 12, 9, 10, 1, second))
    }
    #expect(chat(0) == .shield)
    #expect(chat(2) == .shield)
    #expect(chat(4) == .shieldAsWindow)
    #expect(chat(30) == .shieldAsWindow)
    #expect(p.decide(activated: "com.example.video", block: b, lane: lane, ownBundleID: "app.tur", now: at(2026, 12, 9, 10, 1, 31)) == .shield)
}

@Test func aSlowReturnIsNotALoop() {
    var p = ShieldPolicy()
    let b = running()
    for second in [0, 3, 6, 9] {
        #expect(p.decide(activated: "com.example.chat", block: b, lane: lane, ownBundleID: "app.tur", now: at(2026, 12, 9, 10, 1, second)) == .shield)
    }
}

// Final review, I1: an app with no bundle identifier came forward and was skipped, so the rule that takes the shield
// down when an app that is not listed arrives never ran.
@Test func anAppWithNoIdentifierIsAnArrivalLikeAnyOtherThatIsNotListed() {
    #expect(ShieldPolicy.arrival(nil, own: "app.tur") == "")
    #expect(ShieldPolicy.arrival("com.example.chat", own: "app.tur") == "com.example.chat")
    #expect(ShieldPolicy.arrival("app.tur", own: "app.tur") == nil)        // tur itself is never an arrival
    var p = ShieldPolicy()
    #expect(p.decide(activated: "", block: running(), lane: lane, ownBundleID: "app.tur", now: at(2026, 12, 9, 10, 1)) == .none)
}
