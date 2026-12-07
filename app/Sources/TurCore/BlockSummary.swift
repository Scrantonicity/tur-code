import Foundation

public enum EndedBy: String, Codable, Sendable { case user, auto, quit }

public struct BlockSummary: Codable, Equatable, Sendable {
    public var blockID: String
    public var laneID: String
    public var startedAt: Date
    public var endedAt: Date
    public var plannedMinutes: Int                 // 0 for a stopwatch
    public var focusedSeconds: Int
    public var jumps: Int
    public var fastReturns: Int
    public var tickets: Int
    public var breaks: Int
    public var urgents: Int
    public var allowedApps: [String]
    public var goal: String
    public var goalDone: Bool
    public var endedBy: EndedBy

    public init(blockID: String, laneID: String, startedAt: Date, endedAt: Date, plannedMinutes: Int, focusedSeconds: Int,
                jumps: Int, fastReturns: Int, tickets: Int, breaks: Int, urgents: Int, allowedApps: [String],
                goal: String, goalDone: Bool, endedBy: EndedBy) {
        self.blockID = blockID
        self.laneID = laneID
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.plannedMinutes = plannedMinutes
        self.focusedSeconds = focusedSeconds
        self.jumps = jumps
        self.fastReturns = fastReturns
        self.tickets = tickets
        self.breaks = breaks
        self.urgents = urgents
        self.allowedApps = allowedApps
        self.goal = goal
        self.goalDone = goalDone
        self.endedBy = endedBy
    }

    /// No break, no urgent exit, no app let through, ended by the user, and: a stopwatch, or the planned length reached,
    /// or the goal ticked.
    public var isClean: Bool {
        breaks == 0 && urgents == 0 && allowedApps.isEmpty && endedBy == .user
            && (plannedMinutes == 0 || focusedSeconds >= plannedMinutes * 60 || goalDone)
    }
}
