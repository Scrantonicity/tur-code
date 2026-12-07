import Foundation

public struct PendingCapture: Codable, Equatable, Sendable {
    public var id: String
    public var text: String
    public var url: String?
    public var context: TicketContext
    public var destination: Destination
    public var due: Date?             // the day the ticket is for, when it was given one as it was taken

    public init(id: String, text: String, url: String?, context: TicketContext, destination: Destination, due: Date? = nil) {
        self.id = id
        self.text = text
        self.url = url
        self.context = context
        self.destination = destination
        self.due = due
    }
}

/// Where a new capture is kept before it is given a number. A capture never gets a number while it lives only in memory.
public enum CaptureHome: Equatable, Sendable {
    case pending        // written to pending.jsonl; Reminders follows
    case reminders      // pending.jsonl could not be written, and Reminders took it at once
    case nowhere        // neither: no number, and the field keeps the text

    /// `saveToReminders` is asked only when the pending write failed and Reminders is granted.
    public static func decide(pendingWritten: Bool, remindersGranted: Bool, saveToReminders: () -> Bool) -> CaptureHome {
        if pendingWritten { return .pending }
        return remindersGranted && saveToReminders() ? .reminders : .nowhere
    }
}

public struct PendingStore: Sendable {
    private let url: URL

    public init(url: URL) { self.url = url }

    public func add(_ capture: PendingCapture) throws { try JSONLines.append(capture, to: url) }

    /// Drops the line whose `id` matches, and no other: a line this version cannot read is a capture all the same.
    public func remove(id: String) throws {
        struct Line: Decodable { var id: String }
        try JSONLines.removeLines(from: url) { (try? JSONDecoder().decode(Line.self, from: $0))?.id == id }
    }

    public func all() -> [PendingCapture] { JSONLines.read(PendingCapture.self, from: url).items }
}
