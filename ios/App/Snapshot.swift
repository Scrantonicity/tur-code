import Foundation
import TurCore

/// With TUR_SNAPSHOT set, tur draws the named screen from made-up data and touches no file, no Reminders and
/// no permission. CI takes its screenshots this way.
enum Snapshot {
    static let name = ProcessInfo.processInfo.environment["TUR_SNAPSHOT"]
    static var on: Bool { name != nil }

    static var config: Config {
        var config = Config()
        config.lanes = [Lane(id: "study", name: "לימודים"),
                        Lane(id: "project", name: "פרויקט", colorHex: Lane.swatches[1]),
                        Lane(id: "personal", name: "אישי", colorHex: Lane.swatches[2])]
        return config
    }

    /// What stands in the capture field in a snapshot. Outside snapshot mode the field starts empty.
    static var draft: String { on ? "לשאול על מועד ההגשה" : "" }

    /// The ticket of the `capture-printed` screen: the number after the six below.
    static var printed: PrintedTicket {
        PrintedTicket(number: 17, text: draft, list: config.capture.inboxList, at: Date(timeIntervalSince1970: 1_780_004_200))
    }

    /// Six open tickets, numbered 010 to 016.
    static var items: [Reminders.Item] {
        let config = Snapshot.config
        let made: [(Int, String, String)] = [
            (10, "לבדוק את התרגיל של שבוע 4", config.capture.inboxList),
            (11, "רעיון: עמוד פתיחה קצר יותר", config.capture.inboxList),
            (12, "לשאול על מועד ההגשה", "לימודים"),
            (14, "https://example.com/article", config.capture.watchList),
            (15, "לתקן את הכותרת בעמוד הראשי", "פרויקט"),
            (16, "לקבוע תור", "אישי"),
        ]
        let start = Date(timeIntervalSince1970: 1_780_000_000)
        return made.enumerated().map { index, ticket in
            let at = start.addingTimeInterval(Double(index) * 600)
            let context = TicketContext(number: ticket.0, at: at, source: .phone, lane: nil, headingTo: nil)
            return Reminders.Item(id: "snapshot-\(ticket.0)", title: ticket.1,
                                  notes: ContextLine.format(context, calendar: .current), created: at, list: ticket.2,
                                  url: LinkDetector.isBareLink(ticket.1) ? ticket.1 : nil)
        }
    }
}
