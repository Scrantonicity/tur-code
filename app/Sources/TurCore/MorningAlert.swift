import Foundation

/// When an inbox ticket comes back by itself: the next time the clock shows the morning hour (D70).
/// One batch at a fixed hour, not an alert per ticket.
public enum MorningAlert {
    public static func next(after: Date, hour: Int = 9, calendar: Calendar) -> Date {
        calendar.nextDate(after: after, matching: DateComponents(hour: hour, minute: 0, second: 0), matchingPolicy: .nextTime)
            ?? after.addingTimeInterval(24 * 3600)
    }
}
