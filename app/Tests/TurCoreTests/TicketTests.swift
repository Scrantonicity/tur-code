import Testing
import Foundation
@testable import TurCore

@Test func formatsTheContextLine() {
    let c = TicketContext(number: 14, at: at(2026, 12, 9, 10, 47), source: .shield, lane: "לימודים", headingTo: "VS Code")
    #expect(ContextLine.format(c, calendar: jerusalem) == "טור #014 · 9.12 10:47 · מגן · לימודים · בדרך ל-VS Code")
    let phone = TicketContext(number: 1000, at: at(2026, 12, 9, 8, 5), source: .phone, lane: nil, headingTo: nil)
    #expect(ContextLine.format(phone, calendar: jerusalem) == "טור #1000 · 9.12 08:05 · טלפון")
    let key = TicketContext(number: 2, at: at(2026, 12, 9, 10, 47), source: .hotkey, lane: "עבודה", headingTo: nil)
    #expect(ContextLine.format(key, calendar: jerusalem) == "טור #002 · 9.12 10:47 · מקש · עבודה")
}

@Test func readsTheNumberFromTheLastMatchingLine() {
    #expect(ContextLine.number(in: "לקנות חלב\nטור #014 · 9.12 10:47 · מקש") == 14)
    #expect(ContextLine.number(in: "טור #003 · 1.12 09:00 · מקש\nהערה שלי\nטור #021 · 9.12 10:47 · מגן") == 21)
    #expect(ContextLine.number(in: "טור #021 · 9.12 10:47 · מגן\nהערה שנוספה בטלפון") == 21)
    #expect(ContextLine.number(in: "סתם הערה") == nil)
    #expect(ContextLine.number(in: "טור #abc") == nil)
    #expect(ContextLine.number(in: nil) == nil)
}

@Test func theNextNumberIsOnePastTheHighestSeen() {
    #expect(ContextLine.nextNumber(existingNotes: [], lastLogged: 0) == 1)
    #expect(ContextLine.nextNumber(existingNotes: ["טור #007 · 1.12 09:00 · מקש", nil, "x"], lastLogged: 3) == 8)
    #expect(ContextLine.nextNumber(existingNotes: ["טור #007 · 1.12 09:00 · מקש"], lastLogged: 12) == 13)
}

@Test func appendsTheLineAndKeepsTheUsersNotes() {
    let line = "טור #002 · 9.12 10:47 · מקש"
    #expect(ContextLine.appending(line, to: nil) == line)
    #expect(ContextLine.appending(line, to: "") == line)
    #expect(ContextLine.appending(line, to: "הערה") == "הערה\n" + line)
    #expect(ContextLine.line(in: "הערה\n" + line) == line)
}

@Test func aTicketAlreadyInRemindersIsRecognised() {
    let c = TicketContext(number: 14, at: at(2026, 12, 9, 10, 47), source: .hotkey, lane: nil, headingTo: nil)
    #expect(ContextLine.isSaved(c, in: ["x\nטור #014 · 9.12 10:47 · מקש"], calendar: jerusalem))
    #expect(!ContextLine.isSaved(c, in: ["טור #014 · 9.12 10:48 · מקש", nil], calendar: jerusalem))
}

@Test func detectsABareLink() {
    #expect(LinkDetector.isBareLink("https://example.com/watch?v=1"))
    #expect(LinkDetector.isBareLink("  https://example.com/a \n"))
    #expect(!LinkDetector.isBareLink("לראות את זה https://example.com/a"))
    #expect(!LinkDetector.isBareLink("example"))
    #expect(!LinkDetector.isBareLink(""))
}

@Test func findsRepeatsAndRenumbersOnlyTursLine() {
    let notes: [String?] = ["טור #014 · 9.12 10:47 · מקש", nil, "למה\nטור #014 · 9.12 10:52 · טלפון · לימודים", "טור #015 · 9.12 11:00 · מקש"]
    #expect(ContextLine.repeats(in: notes) == [2])
    #expect(ContextLine.renumbered("למה\nטור #014 · 9.12 10:52 · טלפון · לימודים", to: 16) == "למה\nטור #016 · 9.12 10:52 · טלפון · לימודים")
    #expect(ContextLine.renumbered("בלי שורה של טור", to: 16) == "בלי שורה של טור")
}

@Test func aBlocksTicketIsFoundByNumberAndTitleAndByNumberAloneWhenItWasRenamed() {
    let open: [(number: Int?, title: String)] = [(12, "כרטיסים חמישי"), (nil, "בלי מספר"), (14, "לסכם את הרצאה 6"), (15, "לשאול על שאלה 3")]
    // As it was taken: the number and the title together.
    #expect(TicketMatch.index(number: 14, title: "לסכם את הרצאה 6", in: open) == 2)
    // A sort renamed it in the middle of the block: its number still finds it.
    #expect(TicketMatch.index(number: 12, title: "להזמין כרטיסים לסרט ביום חמישי", in: open) == 0)
    // After a renumbering two tickets carry the number: the title decides.
    let twice: [(number: Int?, title: String)] = [(14, "אחר"), (14, "לסכם את הרצאה 6")]
    #expect(TicketMatch.index(number: 14, title: "לסכם את הרצאה 6", in: twice) == 1)
    // Renamed, and two carry the number: it cannot be told which, so none is touched.
    #expect(TicketMatch.index(number: 14, title: "שם חדש", in: twice) == nil)
    // Not there: crossed off meanwhile, or never reached Reminders.
    #expect(TicketMatch.index(number: 99, title: "אין פתק כזה", in: open) == nil)
    #expect(TicketMatch.index(number: 14, title: "לסכם את הרצאה 6", in: []) == nil)
}

// Final review, I5: the iPhone and the Mac gave the same number, and at the next sync the later ticket, the one this
// block took, got a new one. Filed from the receipt by its old number, it was the phone's ticket that moved.
@Test func afterARenumberingABlocksTicketIsFoundByItsTitleNotByTheNumberAnotherTicketNowHas() {
    let open: [(number: Int?, title: String)] = [(12, "לקנות כרטיס לרכבת"), (16, "חלב")]
    #expect(TicketMatch.index(number: 12, title: "חלב", in: open) == 1)
    // The title on one open ticket finds it whatever number it has now.
    #expect(TicketMatch.index(number: 99, title: "חלב", in: open) == 1)
    // Two open tickets have the title and neither has the number: it cannot be told which, so none is touched,
    // and the number alone does not decide while the title is there.
    let twice: [(number: Int?, title: String)] = [(12, "לקנות כרטיס לרכבת"), (16, "חלב"), (nil, "חלב")]
    #expect(TicketMatch.index(number: 12, title: "חלב", in: twice) == nil)
    // The number and the title together still come first.
    #expect(TicketMatch.index(number: 16, title: "חלב", in: twice) == 1)
}
