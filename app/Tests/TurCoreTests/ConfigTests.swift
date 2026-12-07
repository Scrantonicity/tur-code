import Testing
import Foundation
@testable import TurCore

@Test func defaultsWorkUntouched() {
    let c = Config()
    #expect(c.version == 1)
    #expect(c.lanes.isEmpty)
    #expect(c.exits == Exits(pause: true, allowApp: true, holdSeconds: 3, breakMinutes: 10, urgent: nil))
    #expect(c.capture.hotkey == "option+space")
    #expect(c.capture.inboxList == "תיבה")
    #expect(c.capture.watchList == "לצפייה")
    #expect(c.capture.sentence == "אם משהו בוער באמצע: כותבים פתק, וחוזרים")
    #expect(c.capture.ticketAnimation)
    #expect(c.look == Look(turi: true, sounds: true, pill: true))
    #expect(c.openAtLogin)
    #expect(Lane.swatches == ["#0E5B44", "#2B38D6", "#F0B400", "#B4532A", "#0E7C86", "#7A3E8E"])
}

@Test func missingKeysDecodeToDefaults() throws {
    let json = #"{"version":1,"lanes":[{"id":"a","name":"עבודה"}],"somethingNew":true}"#
    let c = try JSONDecoder().decode(Config.self, from: Data(json.utf8))
    #expect(c.lanes == [Lane(id: "a", name: "עבודה", colorHex: "#0E5B44", blockedApps: [], blockMinutes: 25, list: "עבודה", weeklyTargetHours: nil, phoneFocus: nil)])
    #expect(c.exits.holdSeconds == 3)
    #expect(c.learnedFiling.isEmpty)
}

@Test func validationRepairsAndReports() {
    var c = Config()
    c.lanes = (1...7).map { Lane(id: "l\($0)", name: "תור \($0)") }
    c.lanes[1].name = "תור 1"
    c.lanes[2].name = "  "
    c.lanes[3].colorHex = "green"
    c.lanes[4].blockMinutes = 40
    c.exits.holdSeconds = 45
    c.exits.breakMinutes = 12
    c.exits.urgent = UrgentExit(name: "דחוף", reasons: ["א"], askAgainMinutes: 7)
    c.learnedFiling = ["com.example.app": "l1", "com.example.gone": "nope"]
    let (v, issues) = c.validated()
    // A lane with no name, or with another's, is given a name and kept (it was dropped: final review, I3).
    #expect(v.lanes.map(\.id) == ["l1", "l2", "l3", "l4", "l5", "l6"])
    #expect(v.lanes.map(\.name) == ["תור 1", "תחום 2", "תחום 3", "תור 4", "תור 5", "תור 6"])
    #expect(v.lanes[3].colorHex == "#0E5B44")
    #expect(v.lanes[4].blockMinutes == 25)
    #expect(v.exits.holdSeconds == 3)
    #expect(v.exits.breakMinutes == 10)
    #expect(v.exits.urgent?.askAgainMinutes == 10)
    #expect(v.learnedFiling == ["com.example.app": "l1"])
    #expect(Set(issues) == [.duplicateLaneName("תור 1"), .laneWithoutName, .tooManyLanes, .badColor(lane: "תור 4"), .badBlockMinutes(lane: "תור 5"), .badHold, .badBreak, .badAskAgain, .unknownLaneInFiling])
}

// Final review, I3: a lane whose name was cleared, or made the same as another's, disappeared with its list of apps;
// with one lane only, the first run opened again.
@Test func aLaneWithNoNameOrARepeatedOneIsRepairedAndNeverDropped() {
    var c = Config()
    c.lanes = [Lane(id: "a", name: "לימודים", blockedApps: ["com.example.chat"]), Lane(id: "b", name: "", blockedApps: ["com.example.video"], list: "עבודה")]
    #expect(c.validated().0.lanes == [c.lanes[0], Lane(id: "b", name: "תחום 2", blockedApps: ["com.example.video"], list: "עבודה")])
    c.lanes[1].name = " לימודים "
    #expect(c.validated().0.lanes.map(\.name) == ["לימודים", "תחום 2"])
    #expect(c.validated().0.lanes[1].blockedApps == ["com.example.video"])
    // The name it would get is another lane's: the next one that is free. That lane keeps its own.
    c.lanes.append(Lane(id: "d", name: "תחום 2"))
    #expect(c.validated().0.lanes.map(\.name) == ["לימודים", "תחום 3", "תחום 2"])
    // The only lane, its name cleared, and no list of its own in the file: it stays, with a list.
    c.lanes = [Lane(id: "a", name: " ", blockedApps: ["com.example.chat"], list: "")]
    let (only, issues) = c.validated()
    #expect(only.lanes == [Lane(id: "a", name: "תחום 1", blockedApps: ["com.example.chat"], list: "תחום 1")])
    #expect(issues == [.laneWithoutName])
}

// Final review, I3 and I4: the name's field in the settings. A name that is empty or taken is never given to the lane;
// and a lane that was never named gives its Reminders list the name it gets, not "תחום 3" for good.
@Test func aTypedNameIsTakenOnlyWhenItCanBeTheLanesAndTheListOfANewLaneFollowsIt() {
    var c = Config()
    c.lanes = [Lane(id: "a", name: "לימודים"), Lane(id: "b", name: "עבודה")]
    func rename(_ id: String, to name: String, listToo: Bool) -> Bool { c.rename(lane: id, to: name, listToo: listToo) }
    #expect(!rename("b", to: "", listToo: false))
    #expect(!rename("b", to: "  ", listToo: false))
    #expect(!rename("b", to: "לימודים", listToo: false))
    #expect(!rename("b", to: " לימודים ", listToo: false))          // spaces around a name do not make it another name
    #expect(!rename("nobody", to: "כושר", listToo: false))
    #expect(c.lanes.map(\.name) == ["לימודים", "עבודה"])
    #expect(rename("b", to: "עבודה", listToo: false))                // its own name
    #expect(rename("b", to: "פרויקט", listToo: false))
    #expect(c.lanes[1] == Lane(id: "b", name: "פרויקט", list: "עבודה"))      // a lane that has a list keeps it

    // "להוסיף תחום": the new lane is called by the first free placeholder, and was never named.
    #expect(c.freeLaneName(from: 3) == "תחום 3")
    c.lanes.append(Lane(id: "n", name: c.freeLaneName(from: 3)))
    #expect(c.freeLaneName(from: 3) == "תחום 4" && c.freeLaneName() == "תחום 1")
    #expect(c.lanes[2].unnamed && !c.lanes[0].unnamed && !c.lanes[1].unnamed)
    // The name is typed a letter at a time; the list is called what the lane is called, without spaces around it.
    for typed in ["כ", "כו", "כוש", "כושר", "כושר "] { #expect(rename("n", to: typed, listToo: true)) }
    #expect(c.lanes[2].name == "כושר " && c.lanes[2].list == "כושר")
    #expect(!c.lanes[2].unnamed)
    #expect(!Lane(id: "x", name: "תחום 3", list: "ספורט").unnamed)            // called by a placeholder, but its list is its own
}

@Test func keepsTheFirstSixLanes() {
    var c = Config()
    c.lanes = (1...8).map { Lane(id: "l\($0)", name: "תור \($0)") }
    let (v, issues) = c.validated()
    #expect(v.lanes.map(\.id) == ["l1", "l2", "l3", "l4", "l5", "l6"])
    #expect(issues == [.tooManyLanes])
}

@Test func aTenMinuteBlockIsAllowed() {
    var c = Config()
    c.lanes = [Lane(id: "a", name: "לימודים", blockMinutes: 10)]
    let (v, issues) = c.validated()
    #expect(v.lanes[0].blockMinutes == 10)
    #expect(issues.isEmpty)
}

@Test func quietRunsTheUsersShortcutsByName() throws {
    // Untouched, the two names are the ones the Shortcut files are built with.
    #expect(Config().quiet.shortcut(starting: true) == "טור שקט")
    #expect(Config().quiet.shortcut(starting: false) == "טור סוף שקט")
    // Settings saved before the field existed get the same pair; a name the user typed is kept, without its spaces.
    let older = try JSONDecoder().decode(Config.self, from: Data(#"{"version":1}"#.utf8))
    #expect(older.quiet == Quiet())
    let own = try JSONDecoder().decode(Config.self, from: Data(#"{"quiet":{"start":"  עבודה עמוקה "}}"#.utf8))
    #expect(own.quiet.shortcut(starting: true) == "עבודה עמוקה")
    #expect(own.quiet.shortcut(starting: false) == "טור סוף שקט")
    // A name left empty runs nothing.
    #expect(Quiet(start: " ", end: "").shortcut(starting: true) == nil)
    #expect(Quiet(start: " ", end: "").shortcut(starting: false) == nil)
}
