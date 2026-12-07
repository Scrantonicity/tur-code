import Foundation

public enum BlockPhase: Codable, Equatable, Sendable { case running, paused, onBreak(until: Date), urgent(since: Date) }
public enum BlockAction: Equatable, Sendable { case none, breakEndsSoon, breakEnded, pauseEnded, plannedEnd, autoClosed(BlockSummary) }

public struct Block: Codable, Equatable, Sendable {
    public private(set) var id: String, laneID: String, startedAt: Date, plannedMinutes: Int, goal: String
    public private(set) var phase: BlockPhase
    public private(set) var focusedSeconds: Int
    public private(set) var allowedApps: [String]
    public private(set) var lastAliveAt: Date

    private var fraction = 0.0                     // focused time below a whole second, carried to the next call
    public private(set) var jumps = 0, fastReturns = 0, tickets = 0, breaks = 0, urgents = 0
    private var lastJumpAt: Date?
    private var saidBreakEndsSoon = false, saidPlannedEnd = false
    // Optional, so a block saved before they existed still opens.
    private var lockedFlag: Bool?
    private var pausedAt: Date?

    /// A pause is not a way through: it ends by itself.
    public static let pauseSeconds = 300

    /// The promise made at the start: no app is let through, and ending early waits longest.
    public var locked: Bool { lockedFlag ?? false }

    /// A break opens the listed apps, so a locked block has none: its promise is that no listed app opens until the end.
    public var offersBreak: Bool { !locked }

    /// Seconds until the pause ends by itself; nil when the block is not paused.
    public func pauseEndsIn(now: Date) -> Int? {
        guard phase == .paused else { return nil }
        return max(0, Self.pauseSeconds - Int(now.timeIntervalSince(pausedAt ?? now)))
    }

    /// nil for a stopwatch; negative in overtime.
    public var remainingSeconds: Int? { plannedMinutes == 0 ? nil : plannedMinutes * 60 - focusedSeconds }

    public static func start(id: String, laneID: String, plannedMinutes: Int, goal: String, now: Date, locked: Bool = false) -> Block {
        var block = Block(id: id, laneID: laneID, startedAt: now, plannedMinutes: plannedMinutes, goal: goal,
                          phase: .running, focusedSeconds: 0, allowedApps: [], lastAliveAt: now)
        if locked { block.lockedFlag = true }
        return block
    }

    /// `holdPause`: the receipt is open over a paused block, so the pause does not run out under it.
    public mutating func tick(now: Date, holdPause: Bool = false) -> BlockAction {
        advance(to: now)
        // tur closes a block at twice its planned length, a stopwatch at four hours, by the wall clock.
        let limit = plannedMinutes == 0 ? 4 * 3600 : plannedMinutes * 120
        if now.timeIntervalSince(startedAt) >= Double(limit) { return .autoClosed(end(by: .auto, goalDone: false, now: now)) }
        if case .onBreak(let until) = phase {
            if now >= until {
                phase = .running                   // nothing is added for the time past its end, as for a pause: a Mac that slept must not count
                return .breakEnded
            }
            if !saidBreakEndsSoon, until.timeIntervalSince(now) <= 60 {
                saidBreakEndsSoon = true
                return .breakEndsSoon
            }
        }
        if phase == .paused {
            let since = holdPause ? now : pausedAt ?? now
            pausedAt = since
            // Nothing is added for the time past its end: a tick comes every second, and a Mac that slept must not count.
            if now >= since.addingTimeInterval(Double(Self.pauseSeconds)) {
                phase = .running
                pausedAt = nil
                return .pauseEnded
            }
        }
        if !saidPlannedEnd, let remaining = remainingSeconds, remaining <= 0 {
            saidPlannedEnd = true
            return .plannedEnd
        }
        return .none
    }

    public mutating func pause(now: Date) {
        advance(to: now)
        if phase == .running {
            phase = .paused
            pausedAt = now
        }
    }

    public mutating func resume(now: Date) {
        advance(to: now)
        if phase == .paused {
            phase = .running
            pausedAt = nil
        }
    }

    public mutating func startBreak(minutes: Int, now: Date) {
        guard offersBreak else { return }
        advance(to: now)
        phase = .onBreak(until: now.addingTimeInterval(Double(minutes * 60)))
        breaks += 1
        saidBreakEndsSoon = false
    }

    public mutating func endBreak(now: Date) {
        advance(to: now)
        if case .onBreak = phase { phase = .running }
    }

    public mutating func startUrgent(reason: String, now: Date) {
        advance(to: now)
        phase = .urgent(since: now)
        urgents += 1
    }

    public mutating func endUrgent(now: Date) {
        advance(to: now)
        if case .urgent = phase { phase = .running }
    }

    public mutating func allow(bundleID: String) {
        if !allowedApps.contains(bundleID) { allowedApps.append(bundleID) }
    }

    public mutating func recordJump(bundleID: String, now: Date) {
        advance(to: now)
        jumps += 1
        lastJumpAt = now
    }

    /// True when it was a fast return: 15 seconds or less after the jump.
    public mutating func recordReturn(now: Date) -> Bool {
        advance(to: now)
        guard let jump = lastJumpAt else { return false }
        lastJumpAt = nil
        guard (0...15).contains(now.timeIntervalSince(jump)) else { return false }
        fastReturns += 1
        return true
    }

    public mutating func recordTicket() { tickets += 1 }

    public mutating func end(by: EndedBy, goalDone: Bool, now: Date) -> BlockSummary {
        advance(to: now)
        return summary(by: by, goalDone: goalDone, endedAt: now)
    }

    /// A summary when the block ended while tur was away: more than five minutes since the last moment alive.
    /// `by`: tur was closed (a quit, and a leak), or the Mac slept (`.auto`: nobody left the block).
    public mutating func restore(now: Date, by: EndedBy = .quit) -> BlockSummary? {
        if now.timeIntervalSince(lastAliveAt) > 300 { return summary(by: by, goalDone: false, endedAt: lastAliveAt) }
        lastAliveAt = now                          // the gap is not counted as focus
        return nil
    }

    /// Adds the time since the last call when running, never a negative amount, and records `now`.
    private mutating func advance(to now: Date) {
        if phase == .running { addFocus(now.timeIntervalSince(lastAliveAt)) }
        lastAliveAt = now
    }

    private mutating func addFocus(_ seconds: TimeInterval) {
        guard seconds > 0 else { return }
        let total = fraction + seconds
        focusedSeconds += Int(total)
        fraction = total - total.rounded(.down)
    }

    private func summary(by: EndedBy, goalDone: Bool, endedAt: Date) -> BlockSummary {
        BlockSummary(blockID: id, laneID: laneID, startedAt: startedAt, endedAt: endedAt, plannedMinutes: plannedMinutes,
                     focusedSeconds: focusedSeconds, jumps: jumps, fastReturns: fastReturns, tickets: tickets,
                     breaks: breaks, urgents: urgents, allowedApps: allowedApps, goal: goal, goalDone: goalDone, endedBy: by)
    }
}
