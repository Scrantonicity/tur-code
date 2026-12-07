import Testing
import Foundation
@testable import TurCore

private func item(_ title: String, day: Int, _ h1: Int, _ m1: Int, _ h2: Int, _ m2: Int, endDay: Int? = nil) -> WeekItem {
    WeekItem(kind: .event, title: title, laneID: nil, start: at(2026, 12, day, h1, m1), end: at(2026, 12, endDay ?? day, h2, m2))
}
private func layout(_ items: [WeekItem]) -> [WeekSlot] {
    WeekGrid.layout(items, weekStart: at(2026, 12, 6), firstHour: 8, lastHour: 20, calendar: jerusalem)   // Sunday 6.12 to Saturday 12.12
}

@Test func placesAnItemByDayAndHour() {
    let s = layout([item("a", day: 8, 10, 0, 11, 0)])
    #expect(s.count == 1)
    #expect(s[0].day == 2)
    #expect(abs(s[0].top - 2.0 / 12) < 0.0001)
    #expect(abs(s[0].height - 1.0 / 12) < 0.0001)
    #expect(s[0].column == 0 && s[0].columns == 1)
}

@Test func overlappingItemsShareTheWidth() {
    let s = layout([item("a", day: 8, 10, 0, 11, 0), item("b", day: 8, 10, 30, 11, 30), item("c", day: 8, 12, 0, 13, 0)])
    #expect(s.map(\.item.title) == ["a", "b", "c"])
    #expect(s[0].columns == 2 && s[1].columns == 2 && s[2].columns == 1)
    #expect(s[0].column == 0 && s[1].column == 1)
}

@Test func clipsToTheVisibleHoursAndTheStartDayAndDropsOtherWeeks() {
    let s = layout([item("early", day: 8, 6, 0, 9, 0), item("night", day: 8, 19, 0, 2, 0, endDay: 9),
                    item("gone", day: 8, 5, 0, 7, 0), item("other", day: 14, 10, 0, 11, 0)])
    #expect(s.map(\.item.title) == ["early", "night"])
    #expect(s[0].top == 0)
    #expect(abs(s[0].height - 1.0 / 12) < 0.0001)
    #expect(abs(s[1].top - 11.0 / 12) < 0.0001)
    #expect(abs(s[1].height - 1.0 / 12) < 0.0001)
}

private func ended(_ goal: String, lane: String, day: Int, _ h: Int, _ m: Int, minutes: Int) -> LogEntry {
    let start = at(2026, 12, day, h, m)
    let s = BlockSummary(blockID: goal, laneID: lane, startedAt: start, endedAt: start.addingTimeInterval(Double(minutes * 60)),
                         plannedMinutes: 25, focusedSeconds: minutes * 60, jumps: 0, fastReturns: 0, tickets: 0,
                         breaks: 0, urgents: 0, allowedApps: [], goal: goal, goalDone: true, endedBy: .user)
    return LogEntry(at: s.endedAt, event: .blockEnded(s))
}

@Test func theLogGivesTheBlocksThatWereDoneAndTheWeeksBricks() {
    let entries = [ended("תרגיל 3", lane: "study", day: 7, 10, 30, minutes: 50), LogEntry(at: at(2026, 12, 7, 12), event: .appOpened),
                   ended("שבוע שעבר", lane: "study", day: 5, 9, 0, minutes: 25), ended("קצר", lane: "p", day: 12, 23, 30, minutes: 9)]
    let done = WeekGrid.done(entries)
    #expect(done.map(\.title) == ["תרגיל 3", "שבוע שעבר", "קצר"])
    #expect(done[0] == WeekItem(kind: .done, title: "תרגיל 3", laneID: "study", start: at(2026, 12, 7, 10, 30), end: at(2026, 12, 7, 11, 20)))
    #expect(WeekGrid.bricks(entries, weekStart: at(2026, 12, 6), calendar: jerusalem) == 5)      // nine minutes are not a brick
    #expect(WeekGrid.bricks(entries, weekStart: at(2026, 11, 29), calendar: jerusalem) == 2)
}

@Test func onlyThePlansRowsStillAheadAreDrawn() {
    let plan = DayPlan(date: "2026-12-09", blocks: [
        PlannedBlock(start: "09:30", minutes: 25, lane: "לימודים", goal: "נעשה", ticket: nil),
        PlannedBlock(start: "11:00", minutes: 50, lane: "לימודים", goal: "עבר", ticket: nil),
        PlannedBlock(start: "12:00", minutes: 25, lane: "לימודים", goal: "באמצע", ticket: nil),
        PlannedBlock(start: "14:30", minutes: 25, lane: "תחום שנמחק", goal: "אין תחום", ticket: nil),
        PlannedBlock(start: "16:00", minutes: 10, lane: "פרויקט", goal: "אחר כך", ticket: nil)], firstStep: "", note: "")
    let items = WeekGrid.planned(plan, done: [0], now: at(2026, 12, 9, 12, 15), laneIDs: ["לימודים": "study", "פרויקט": "p"], calendar: jerusalem)
    #expect(items == [WeekItem(kind: .planned, title: "באמצע", laneID: "study", start: at(2026, 12, 9, 12), end: at(2026, 12, 9, 12, 25)),
                      WeekItem(kind: .planned, title: "אחר כך", laneID: "p", start: at(2026, 12, 9, 16), end: at(2026, 12, 9, 16, 10))])
    #expect(WeekGrid.planned(DayPlan(date: "היום", blocks: plan.blocks, firstStep: "", note: ""), done: [], now: at(2026, 12, 9), laneIDs: [:], calendar: jerusalem).isEmpty)
}

// Twelve visible hours, and a piece is drawn at least as high as twenty minutes.
private func readable(_ items: [WeekItem]) -> [WeekSlot] {
    WeekGrid.layout(items, weekStart: at(2026, 12, 6), firstHour: 8, lastHour: 20, calendar: jerusalem, minHeight: 1.0 / 36)
}
private func block(_ goal: String, lane: String, _ h: Int, _ m: Int, minutes: Int, kind: WeekItem.Kind = .done) -> WeekItem {
    WeekItem(kind: kind, title: goal, laneID: lane, start: at(2026, 12, 8, h, m), end: at(2026, 12, 8, h, m).addingTimeInterval(Double(minutes * 60)))
}

@Test func aShortBlockIsDrawnAsHighAsALineOfText() {
    let s = readable([block("קצר", lane: "study", 10, 0, minutes: 3), block("רגיל", lane: "study", 14, 0, minutes: 50)])
    #expect(s.count == 2)
    #expect(abs(s[0].top - 2.0 / 12) < 0.0001 && abs(s[0].height - 1.0 / 36) < 0.0001)
    #expect(s[0].count == 1 && s[0].minutes == 3)
    #expect(abs(s[1].height - 50.0 / 720) < 0.0001)                    // a block that is high enough keeps its own height
    // At the end of the hours the piece moves up, and stays whole inside them.
    let late = readable([block("מאוחר", lane: "study", 19, 55, minutes: 20)])
    #expect(abs(late[0].top + late[0].height - 1) < 0.0001 && abs(late[0].height - 1.0 / 36) < 0.0001)
    #expect(late[0].minutes == 20)                                     // its own length, not what the hours left of it
}

@Test func blocksOfOneLaneThatWouldTouchAreOnePiece() {
    let s = readable([block("א", lane: "study", 10, 0, minutes: 3), block("ב", lane: "study", 10, 5, minutes: 12), block("א", lane: "study", 10, 18, minutes: 19),
                      block("אחר כך", lane: "study", 11, 30, minutes: 25)])
    #expect(s.count == 2)
    #expect(s[0].count == 3 && s[0].minutes == 34)
    #expect(s[0].item.start == at(2026, 12, 8, 10) && s[0].item.end == at(2026, 12, 8, 10, 37))
    #expect(s[0].item.title == "א · ב")
    #expect(abs(s[0].height - 37.0 / 720) < 0.0001)
    #expect(s[0].columns == 1 && s[1].count == 1 && s[1].columns == 1)
}

@Test func differentThingsThatWouldTouchStandSideBySide() {
    let event = WeekItem(kind: .event, title: "פגישה", laneID: nil, start: at(2026, 12, 8, 10, 10), end: at(2026, 12, 8, 10, 40))
    let s = readable([block("לימודים", lane: "study", 10, 0, minutes: 3), block("פרויקט", lane: "p", 10, 5, minutes: 3), event,
                      block("מתוכנן", lane: "study", 10, 12, minutes: 25, kind: .planned)])
    #expect(s.map(\.item.title) == ["לימודים", "פרויקט", "פגישה", "מתוכנן"])     // another lane, an event and a planned block: none joins
    #expect(s.allSatisfy { $0.columns == 4 && $0.count == 1 })
    #expect(s.map(\.column) == [0, 1, 2, 3])
    // Twenty minutes apart or more: each has its own line and the full width.
    let apart = readable([block("א", lane: "study", 10, 0, minutes: 3), block("ב", lane: "p", 10, 20, minutes: 3)])
    #expect(apart.allSatisfy { $0.columns == 1 })
}
