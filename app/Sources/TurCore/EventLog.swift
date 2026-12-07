import Foundation

public enum LogEvent: Codable, Equatable, Sendable {
    case appOpened, appClosed
    case blockStarted(blockID: String, laneID: String, plannedMinutes: Int, goal: String)
    case jump(blockID: String, bundleID: String)
    case returned(blockID: String, afterSeconds: Int)
    case allowed(blockID: String, bundleID: String, reason: String)
    case paused(blockID: String), resumed(blockID: String)
    case breakStarted(blockID: String, minutes: Int), breakEnded(blockID: String)
    case urgentStarted(blockID: String, reason: String), urgentEnded(blockID: String)
    case blockEnded(BlockSummary)
    case ticket(number: Int, source: TicketSource, blockID: String?, destination: Destination)
    case ticketSettled(number: Int)                // filed out of the inbox, or crossed off
}

public struct LogEntry: Codable, Equatable, Sendable {
    public var at: Date
    public var event: LogEvent

    public init(at: Date, event: LogEvent) {
        self.at = at
        self.event = event
    }
}

public struct EventLog: Sendable {
    private let url: URL

    public init(url: URL) { self.url = url }

    public func append(_ entry: LogEntry) throws { try JSONLines.append(entry, to: url) }

    public func read() -> (entries: [LogEntry], skipped: Int) {
        let r = JSONLines.read(LogEntry.self, from: url)
        return (r.items, r.skipped)
    }
}
