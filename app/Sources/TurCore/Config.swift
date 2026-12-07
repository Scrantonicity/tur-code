import Foundation

private extension KeyedDecodingContainer {
    func value<T: Decodable>(_ key: Key, _ fallback: @autoclosure () -> T) throws -> T {
        try decodeIfPresent(T.self, forKey: key) ?? fallback()
    }
}

public struct Lane: Codable, Equatable, Identifiable, Sendable {
    public static let swatches = ["#0E5B44", "#2B38D6", "#F0B400", "#B4532A", "#0E7C86", "#7A3E8E"]
    public static let stopwatch = 0
    public static let lengths = [10, 25, 50, 90]  // the block lengths on offer, in minutes; and a stopwatch
    public var id: String
    public var name: String
    public var colorHex: String
    public var blockedApps: [String]              // bundle identifiers
    public var blockMinutes: Int                  // 10, 25, 50, 90, or 0 for a stopwatch
    public var list: String                       // the Reminders list
    public var weeklyTargetHours: Double?
    public var phoneFocus: String?

    public init(id: String, name: String, colorHex: String = Lane.swatches[0], blockedApps: [String] = [],
                blockMinutes: Int = 25, list: String? = nil, weeklyTargetHours: Double? = nil, phoneFocus: String? = nil) {
        self.id = id
        self.name = name
        self.colorHex = colorHex
        self.blockedApps = blockedApps
        self.blockMinutes = blockMinutes
        self.list = list ?? name
        self.weeklyTargetHours = weeklyTargetHours
        self.phoneFocus = phoneFocus
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(String.self, forKey: .id),
                  name: try c.decode(String.self, forKey: .name),
                  colorHex: try c.value(.colorHex, Lane.swatches[0]),
                  blockedApps: try c.value(.blockedApps, []),
                  blockMinutes: try c.value(.blockMinutes, 25),
                  list: try c.decodeIfPresent(String.self, forKey: .list),
                  weeklyTargetHours: try c.decodeIfPresent(Double.self, forKey: .weeklyTargetHours),
                  phoneFocus: try c.decodeIfPresent(String.self, forKey: .phoneFocus))
    }
}

extension Lane {
    /// What a lane is called until the user gives it a name.
    public static func placeholder(_ n: Int) -> String { "תחום \(n)" }

    /// Never named: it is still called by a placeholder, and so is its list. Its Reminders list is not made yet, and
    /// takes the name the lane is given.
    public var unnamed: Bool {
        list == name && name.hasPrefix(Lane.placeholder(0).dropLast()) && Int(name.dropFirst(Lane.placeholder(0).count - 1)) != nil
    }
}

public struct UrgentExit: Codable, Equatable, Sendable {
    public var name: String
    public var reasons: [String]
    public var askAgainMinutes: Int

    public init(name: String, reasons: [String] = [], askAgainMinutes: Int = 10) {
        self.name = name
        self.reasons = reasons
        self.askAgainMinutes = askAgainMinutes
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(name: try c.decode(String.self, forKey: .name),
                  reasons: try c.value(.reasons, []),
                  askAgainMinutes: try c.value(.askAgainMinutes, 10))
    }
}

public struct Exits: Codable, Equatable, Sendable {
    public var pause: Bool
    public var allowApp: Bool
    public var holdSeconds: Int
    public var breakMinutes: Int
    public var urgent: UrgentExit?

    public init(pause: Bool = true, allowApp: Bool = true, holdSeconds: Int = 3, breakMinutes: Int = 10, urgent: UrgentExit? = nil) {
        self.pause = pause
        self.allowApp = allowApp
        self.holdSeconds = holdSeconds
        self.breakMinutes = breakMinutes
        self.urgent = urgent
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(pause: try c.value(.pause, true),
                  allowApp: try c.value(.allowApp, true),
                  holdSeconds: try c.value(.holdSeconds, 3),
                  breakMinutes: try c.value(.breakMinutes, 10),
                  urgent: try c.decodeIfPresent(UrgentExit.self, forKey: .urgent))
    }
}

public struct Capture: Codable, Equatable, Sendable {
    public var hotkey: String
    public var inboxList: String
    public var watchList: String
    public var ticketAnimation: Bool
    public var sentence: String

    public init(hotkey: String = "option+space", inboxList: String = "תיבה", watchList: String = "לצפייה",
                ticketAnimation: Bool = true, sentence: String = "אם משהו בוער באמצע: כותבים פתק, וחוזרים") {
        self.hotkey = hotkey
        self.inboxList = inboxList
        self.watchList = watchList
        self.ticketAnimation = ticketAnimation
        self.sentence = sentence
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Capture()
        self.init(hotkey: try c.value(.hotkey, d.hotkey),
                  inboxList: try c.value(.inboxList, d.inboxList),
                  watchList: try c.value(.watchList, d.watchList),
                  ticketAnimation: try c.value(.ticketAnimation, d.ticketAnimation),
                  sentence: try c.value(.sentence, d.sentence))
    }
}

public struct Look: Codable, Equatable, Sendable {
    public var turi: Bool
    public var sounds: Bool
    public var pill: Bool
    public var notifications: Bool            // the Mac's own notifications: a block at its planned end, a break about to end

    public init(turi: Bool = true, sounds: Bool = true, pill: Bool = true, notifications: Bool = true) {
        self.turi = turi
        self.sounds = sounds
        self.pill = pill
        self.notifications = notifications
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(turi: try c.value(.turi, true), sounds: try c.value(.sounds, true), pill: try c.value(.pill, true),
                  notifications: try c.value(.notifications, true))
    }
}

/// Quiet during a block: two of the user's own Shortcuts, by name. tur runs the first when a block starts and the
/// second when it ends. The usual pair turns Do Not Disturb on and off; any Shortcut can stand there.
public struct Quiet: Codable, Equatable, Sendable {
    public static let startName = "טור שקט", endName = "טור סוף שקט"
    public var start: String
    public var end: String

    public init(start: String = Quiet.startName, end: String = Quiet.endName) {
        self.start = start
        self.end = end
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(start: try c.value(.start, Quiet.startName), end: try c.value(.end, Quiet.endName))
    }

    /// The Shortcut to run at a block's start or at its end. A name left empty runs nothing.
    public func shortcut(starting: Bool) -> String? {
        let name = (starting ? start : end).trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : name
    }
}

public enum ConfigIssue: Hashable, Sendable {
    case tooManyLanes, laneWithoutName, duplicateLaneName(String), badColor(lane: String), badBlockMinutes(lane: String)
    case badHold, badBreak, badAskAgain, unknownLaneInFiling, unreadable, newerVersion(Int)
}

public struct Config: Codable, Equatable, Sendable {
    public static let currentVersion = 1
    public var version: Int
    public var lanes: [Lane]
    public var exits: Exits
    public var capture: Capture
    public var look: Look
    public var quiet: Quiet
    public var learnedFiling: [String: String]    // bundle identifier -> lane id
    public var openAtLogin: Bool

    public init() {
        version = Config.currentVersion
        lanes = []
        exits = Exits()
        capture = Capture()
        look = Look()
        quiet = Quiet()
        learnedFiling = [:]
        openAtLogin = true
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.value(.version, Config.currentVersion)
        lanes = try c.value(.lanes, [])
        exits = try c.value(.exits, Exits())
        capture = try c.value(.capture, Capture())
        look = try c.value(.look, Look())
        quiet = try c.value(.quiet, Quiet())
        learnedFiling = try c.value(.learnedFiling, [:])
        openAtLogin = try c.value(.openAtLogin, true)
    }

    /// The settings with every bad value repaired, and what was repaired. Each issue appears once.
    public func validated() -> (Config, [ConfigIssue]) {
        var v = self
        var issues: [ConfigIssue] = []
        func report(_ issue: ConfigIssue) { if !issues.contains(issue) { issues.append(issue) } }

        // A lane with no name, or with the name of a lane before it, is given a placeholder and kept: dropped, it
        // took its list of apps with it, and the only lane took the whole setup.
        var names: Set<String> = []
        for i in v.lanes.indices {
            let name = v.lanes[i].name.trimmingCharacters(in: .whitespacesAndNewlines)
            if name.isEmpty { report(.laneWithoutName) } else if names.insert(name).inserted { continue } else { report(.duplicateLaneName(name)) }
            v.lanes[i].name = v.freeLaneName(from: i + 1)
            names.insert(v.lanes[i].name)
            if v.lanes[i].list.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { v.lanes[i].list = v.lanes[i].name }
        }
        if v.lanes.count > 6 {
            v.lanes = Array(v.lanes.prefix(6))
            report(.tooManyLanes)
        }
        for i in v.lanes.indices {
            let hex = v.lanes[i].colorHex
            if !(hex.count == 7 && hex.hasPrefix("#") && hex.dropFirst().allSatisfy { $0.isASCII && $0.isHexDigit }) {
                v.lanes[i].colorHex = Lane.swatches[0]
                report(.badColor(lane: v.lanes[i].name))
            }
            if !(Lane.lengths + [Lane.stopwatch]).contains(v.lanes[i].blockMinutes) {
                v.lanes[i].blockMinutes = 25
                report(.badBlockMinutes(lane: v.lanes[i].name))
            }
        }
        if ![0, 3, 10].contains(v.exits.holdSeconds) { v.exits.holdSeconds = 3; report(.badHold) }
        if ![5, 10, 15].contains(v.exits.breakMinutes) { v.exits.breakMinutes = 10; report(.badBreak) }
        if let urgent = v.exits.urgent, ![5, 10, 20].contains(urgent.askAgainMinutes) {
            v.exits.urgent?.askAgainMinutes = 10
            report(.badAskAgain)
        }
        let ids = Set(v.lanes.map(\.id))
        let known = v.learnedFiling.filter { ids.contains($0.value) }
        if known.count != v.learnedFiling.count { v.learnedFiling = known; report(.unknownLaneInFiling) }
        return (v, issues)
    }

    /// The first placeholder no lane is called by, counting from `from`.
    public func freeLaneName(from start: Int = 1) -> String {
        let taken = Set(lanes.map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines) })
        var n = max(start, 1)
        while taken.contains(Lane.placeholder(n)) { n += 1 }
        return Lane.placeholder(n)
    }

    /// A name typed for a lane in the settings. One that is empty, or that another lane has, is not taken, and the lane
    /// keeps the name it had; spaces around a name do not make it another name. `listToo`: the lane was never named,
    /// so its Reminders list is called what the lane is called. False when the name was not taken.
    @discardableResult
    public mutating func rename(lane id: String, to name: String, listToo: Bool) -> Bool {
        let wanted = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wanted.isEmpty, let i = lanes.firstIndex(where: { $0.id == id }),
              !lanes.contains(where: { $0.id != id && $0.name.trimmingCharacters(in: .whitespacesAndNewlines) == wanted }) else { return false }
        lanes[i].name = name
        if listToo { lanes[i].list = wanted }
        return true
    }
}
