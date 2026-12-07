import Foundation
import TurCore

extension Reminders {
    /// Writes one capture to Reminders, as the app and the share sheet both do. False when Reminders is refused or fails.
    /// An inbox ticket comes back by itself: Reminders alerts at the next 09:00, on every device (D70, D85).
    /// A ticket filed to a lane or to the watch list waits unannounced.
    func write(_ capture: PendingCapture, config: Config, now: Date = Date()) -> Bool {
        guard granted else { return false }
        let line = ContextLine.format(capture.context, calendar: .current)
        let list = Filing.listName(for: capture.destination, config: config)
        let alarm = capture.destination == .inbox ? MorningAlert.next(after: now, calendar: .current) : nil
        return (try? add(title: capture.text, url: capture.url, notes: line, list: list, due: capture.due, alarm: alarm)) != nil
    }
}
