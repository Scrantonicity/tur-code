import Foundation

public enum ShieldDecision: Equatable, Sendable { case none, shield, shieldAsWindow }

public struct ShieldPolicy: Sendable {
    private var blockID: String?
    private var shieldedAt: [String: [Date]] = [:]     // bundle identifier -> recent shields, in this block
    private var returning: Set<String> = []            // apps that came forward three times within five seconds

    public init() {}

    /// The name an app that came forward is decided by: nil for tur itself, which is never an arrival. A process with
    /// no bundle identifier (a bare executable with a window: a build run from a terminal, some installers and games)
    /// is an app like any other that is not listed, under the empty name. Skipped, it left the shield up over it,
    /// on every screen and without the keyboard.
    public static func arrival(_ bundleID: String?, own: String) -> String? { bundleID == own ? nil : bundleID ?? "" }

    public mutating func decide(activated bundleID: String, block: Block?, lane: Lane?, ownBundleID: String, now: Date) -> ShieldDecision {
        guard let block, let lane, bundleID != ownBundleID,
              lane.blockedApps.contains(bundleID), !block.allowedApps.contains(bundleID) else { return .none }
        switch block.phase {
        case .onBreak, .urgent: return .none
        case .running, .paused: break
        }
        if block.id != blockID {
            blockID = block.id
            shieldedAt = [:]
            returning = []
        }
        if returning.contains(bundleID) { return .shieldAsWindow }
        let recent = (shieldedAt[bundleID] ?? []).filter { (0...5).contains(now.timeIntervalSince($0)) } + [now]
        shieldedAt[bundleID] = recent
        guard recent.count >= 3 else { return .shield }
        returning.insert(bundleID)
        return .shieldAsWindow
    }
}
