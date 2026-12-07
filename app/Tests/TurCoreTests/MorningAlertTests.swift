import Testing
import Foundation
@testable import TurCore

@Test func theNextTimeTheClockShowsNine() {
    #expect(MorningAlert.next(after: at(2026, 12, 9, 22, 10), calendar: jerusalem) == at(2026, 12, 10, 9, 0))
    #expect(MorningAlert.next(after: at(2026, 12, 9, 7, 30), calendar: jerusalem) == at(2026, 12, 9, 9, 0))
    // At nine exactly, the alert is tomorrow's: a ticket never rings in the minute it was taken.
    #expect(MorningAlert.next(after: at(2026, 12, 9, 9, 0), calendar: jerusalem) == at(2026, 12, 10, 9, 0))
    #expect(MorningAlert.next(after: at(2026, 12, 9, 22, 10), hour: 7, calendar: jerusalem) == at(2026, 12, 10, 7, 0))
}
