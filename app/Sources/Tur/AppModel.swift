import AppKit
import SwiftUI
import TurCore

/// A ticket taken during the running block, for the receipt.
struct BlockTicket: Codable, Equatable, Identifiable {
    var number: Int
    var text: String
    var destination: Destination
    var fromBundleID: String?            // the app behind the shield, when the ticket came from the shield
    var id: Int { number }
}

/// An app let through the shield for the rest of the block, and what it was needed for.
struct AllowedApp: Codable, Equatable {
    var bundleID: String
    var name: String
    var reason: String
}

/// A saved field that a state.json may lack: it then starts empty. Every field of `SavedState` is this or an optional,
/// so an older file is never set aside for a field it does not have (`TUR_CHECK=1 Tur` checks it).
@propertyWrapper
struct OrEmpty<Value: Codable & Equatable & StartsEmpty>: Codable, Equatable {
    var wrappedValue: Value
    init(wrappedValue: Value) { self.wrappedValue = wrappedValue }
    init(from decoder: Decoder) throws { wrappedValue = try decoder.singleValueContainer().decode(Value.self) }
    func encode(to encoder: Encoder) throws {
        var value = encoder.singleValueContainer()
        try value.encode(wrappedValue)
    }
}
protocol StartsEmpty { init() }
extension Int: StartsEmpty {}
extension Array: StartsEmpty {}
extension KeyedDecodingContainer {
    func decode<V>(_ type: OrEmpty<V>.Type, forKey key: Key) throws -> OrEmpty<V> {
        try decodeIfPresent(type, forKey: key) ?? OrEmpty(wrappedValue: V())
    }
}

/// state.json.
struct SavedState: Codable, Equatable {
    var block: Block?
    @OrEmpty var tickets: [BlockTicket] = []
    @OrEmpty var lastNumber = 0
    var lastLaneID: String?
    var stops: [String: String]?         // per lane: the line written at the end of its last block, "where I stopped"
    var dailyBricks: Int?                // the user's own target for a day, in bricks of ten minutes; 6 when not set
    var showCalendar: Bool?              // the user asked to see today's calendar on the start card
    var allowed: [AllowedApp]?           // the apps let through in the running block, for the receipt
    var lastMorning: String?             // the day the start card last opened by itself
    var assistantOn: Bool?               // nil until the user answered the consent sheet with "להפעיל"
    var assistantModel: String?          // "haiku" when not set, or "sonnet"
    var assistantCap: Int?               // runs a day: 30 when not set
    var assistantRuns: [String: Int]?    // the day (yyyy-MM-dd) and the runs that answered on it
    var briefOnOpen: Bool?               // the brief on the first opening of the day: the one run without a click
    var seen: [String]?                  // tur's own things that were explained once already (`Seen`)
    var plan: DayPlan?                   // the assistant's plan; it is shown only on the day it was made for
    var planDone: [Int]?                 // the rows of the plan whose block has ended
    var brief: SavedBrief?               // the assistant's brief; it is shown only on the day it was written for
    var briefRan: String?                // the day the brief last ran by itself, on the first opening of the start card
    var notesFolder: String?             // the folder the user chose for the long notes; nil is the usual place (`notesRoot`)
    var pillOrigin: CGPoint?             // where the floating clock was dragged to; nil is the top corner
    var remindOnPhone: Bool?             // a planned ticket gets a time in Reminders; on when not set
    var planAlarms: [PlanAlarm]?         // the tickets the day's plan gave a time to, and what each had before
}

/// tur's own things. Each is explained in one line where it is first met, and not again after it was seen.
enum Seen: String {
    case ticket, wall, brick, receipt, hold

    var line: String {
        switch self {
        case .ticket: "מה שכתבת נשמר כפתק עם מספר, ב-Reminders. אפשר לשכוח ממנו עכשיו: הוא מחכה בחלון \"מחכים\", ויופיע שוב בסוף הבלוק."
        case .wall, .brick: "לבנה היא עשר דקות של עבודה בתוך בלוק. כל לבנה נשארת בקיר של השבוע, גם אם מחר יהיה יום גרוע."
        case .receipt: "זה הסיכום של הבלוק: כמה זמן עבדת, מה נשמר בדרך, ואיפה ממשיכים בפעם הבאה."
        case .hold: "כפתור עם עיגול: לוחצים ומחזיקים עד שהעיגול מתמלא."
        }
    }
    static let lane = "תחום הוא דבר אחד שעובדים עליו, למשל לימודים. בכל רגע עובדים רק על תחום אחד, וכל השאר מחכה."
    static let shield = "אם באמצע בלוק עוברים לאפליקציה שסימנת, עולה המגן: מסך שחוסם אותה. כותבים בו מה רצית לעשות שם, וזה נשמר כפתק."
}

/// The shield on screen, and the app that waits behind it.
struct ShieldState: Equatable {
    var bundleID: String
    var appName: String
    var asWindow: Bool
    var since: Date
    var toast: String?
    var printed: BlockTicket?            // the ticket being printed, for the second it is on screen
    var notSaved = false                 // the last ticket typed here could not be saved anywhere: the field keeps it and says so
}

/// What `capture` did with the text.
enum Captured: Equatable { case number(Int), empty, notSaved }

/// The receipt on screen. `ended` is nil while the block is paused and still to be ended.
struct Receipt: Equatable {
    var ended: BlockSummary?
}

@MainActor
final class AppModel: ObservableObject {
    let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("tur")
    let ownID = Bundle.main.bundleIdentifier ?? "app.tur.mac"
    let configStore: ConfigStore
    let eventLog: EventLog
    let pending: PendingStore
    let reminders = Reminders()
    let watchdog = Watchdog()
    lazy var shieldUI = ShieldUI(model: self)
    lazy var windows = Windows(model: self)
    lazy var quickCapture = QuickCapture(model: self)
    lazy var pill = Pill(model: self)

    @Published var config = Config()
    @Published var state = SavedState()
    @Published var shield: ShieldState?
    @Published var receipt: Receipt?
    @Published var remindersDown = false
    static let notSavedLine = "הפתק לא נשמר. הוא עדיין כאן, ואפשר לנסות שוב"
    static let noteNotSavedLine = "ההערה לא נשמרה. מה שנכתב עדיין כאן"
    @Published var shieldText = ""                     // what is typed in the shield's field: a ticket, or the reason for letting the app through
    @Published var askReason = false                   // "זה חלק מהעבודה" was pressed with nothing typed: the field asks what for
    @Published var loginItemFailed = false             // macOS refused to add tur to the login items
    @Published var trial = false                       // the first run's trial block is running: not logged, not saved, no receipt
    @Published var items: [Reminders.Item] = []        // every open ticket in tur's lists, oldest first: the queue window
    @Published var waitingCaptures: [PendingCapture] = []   // the tickets in pending.jsonl while Reminders cannot be reached
    @Published var today = Today()
    @Published var events: [Reminders.Event] = []      // today's calendar, when the user switched it on
    @Published var claudePath = ClaudeCLI.find()       // the Claude Code program, when it is on this Mac
    var fakeEngine: (any AssistantEngine)?             // the developer tools: stands in for Claude
    var alarmCalls: [AlarmCall] = []                   // the developer tools: what would have been asked of Reminders
    var assistantOut = 0                               // runs that have not answered yet
    // What the idle popover has chosen.
    @Published var laneID = ""
    @Published var minutes = 25
    @Published var goal = ""
    @Published var locked = false                      // the promise for the next block: nothing is let through, ending early waits longest
    @Published var planRow: Int?                       // the row of the day's plan that the card has picked, when it has
    @Published var briefing = false                    // the brief is being written
    @Published var briefSaid: String?                  // why the brief could not be written, or that there was nothing to say

    var policy = ShieldPolicy()
    var returnTo: NSRunningApplication?      // where to go back to when the shield closes
    var chain: Task<Void, Never>?            // work on Reminders, one piece at a time
    var syncQueued = false
    var openNotes: [String?] = []            // notes of the open reminders in tur's lists, as of the last sync
    var numberedFromPhone: Set<String> = []  // reminders from the iPhone that already got a number in this run
    var renumbered: Set<String> = []         // reminders whose repeated number was changed in this run
    var asleep = false                       // between the Mac's sleep and its wake: the clock stands
    private var readOnly = false
    private var ticks = 0
    static weak var current: AppModel?       // for the app's delegate, which asks before a quit closes a block
    var quitAnswered = false                 // "לצאת בכל זאת" was pressed

    init() {
        configStore = ConfigStore(directory: dir)
        eventLog = EventLog(url: dir.appendingPathComponent("log.jsonl"))
        pending = PendingStore(url: dir.appendingPathComponent("pending.jsonl"))
        AppModel.current = self
    }

    // MARK: Launch and quit

    func launch() {
        let tool = ProcessInfo.processInfo.environment["TUR_SNAPSHOT"] != nil || ProcessInfo.processInfo.environment["TUR_PROBE"] != nil
        dryRun = tool                               // before anything is logged, saved or synced
        signal(SIGPIPE, SIG_IGN)                    // a write to a program that has left must fail, not end tur
        if !tool {
            Trace.start(in: dir)
            ClaudeCLI.sweep()
        }
        loadConfig()
        state = loadState()
        log(.appOpened)
        if let lane = config.lanes.first(where: { $0.id == state.lastLaneID }) ?? config.lanes.first { pick(lane) }
        restoreBlock(now: Date())
        if state.block != nil { quiet(true) }       // a block that goes on after tur was closed: quiet again
        saveState()
        if let front = NSWorkspace.shared.frontmostApplication, front.bundleIdentifier != ownID { returnTo = front }

        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        RunLoop.main.add(timer, forMode: .common)
        watchReminders()
        watch()
        watchSleep()
        applyOpenAtLogin()
        // The snapshot tool takes no key: a ticket typed into its line would get a number and be written nowhere.
        if ProcessInfo.processInfo.environment["TUR_SNAPSHOT"] == nil {
            Hotkey.onPress = { [weak self] in self?.quickCapture.toggle() }
            Hotkey.register()
        }
        pill.watch()

        // The developer tools draw the first run themselves. A window opened here would come up on the screen in use.
        if config.lanes.isEmpty { if !tool { windows.showFirstRun() } } else { Task { await setUpReminders() } }
        if !tool { morning() }
        if let out = ProcessInfo.processInfo.environment["TUR_SNAPSHOT"] { Snapshots.run(self, to: URL(fileURLWithPath: out)) }
        if let out = ProcessInfo.processInfo.environment["TUR_PROBE"] { Snapshots.probe(self, to: URL(fileURLWithPath: out)) }
    }

    func quit() {
        ClaudeCLI.stopAll()                         // a run that is still out ends with tur, and leaves no folder behind
        windows.saveNotes()                         // a note typed in the last second is written
        if var block = state.block {
            _ = block.tick(now: Date())
            state.block = block
            quiet(false)
        }
        log(.appClosed)
        saveState()
    }

    // MARK: Settings

    /// Reads config.json again, so an edit made by hand is seen and never overwritten by a later save.
    func loadConfig() {
        let loaded = configStore.load(now: Date())
        config = loaded.config
        readOnly = loaded.readOnly
        if !config.lanes.contains(where: { $0.id == laneID }), let first = config.lanes.first { pick(first) }
    }

    var dryRun = false                        // the snapshot tool: nothing is written

    func saveConfig() {
        if !readOnly, !dryRun { try? configStore.save(config) }
    }

    /// After a lane was removed in the settings: the popover must not point at it.
    func loadAfterLaneChange() {
        if !config.lanes.contains(where: { $0.id == laneID }), let first = config.lanes.first { pick(first) }
    }

    func lane(of block: Block) -> Lane? { config.lanes.first { $0.id == block.laneID } }

    func pick(_ lane: Lane) {
        laneID = lane.id
        minutes = lane.blockMinutes
    }

    /// The first run's lanes, as soon as they are chosen: leaving at a later step loses nothing.
    func setLanes(_ lanes: [Lane]) {
        config.lanes = lanes
        saveConfig()
        if let first = lanes.first { pick(first) }
    }

    /// The first run's trial: a stopwatch on the first lane that starts by itself. The shield comes up when the user
    /// goes to an app they ticked. It is not a block of the day: nothing of it is logged except its tickets, which are real.
    func startTrial() {
        guard state.block == nil, let lane = config.lanes.first(where: { $0.id == laneID }) else { return }
        trial = true
        state.block = Block.start(id: "trial", laneID: lane.id, plannedMinutes: Lane.stopwatch, goal: "", now: Date())
        state.tickets = []
        state.allowed = nil
    }

    /// The trial ends with no receipt. `sentence`: the user's own line for the shield, when they wrote one.
    func endTrial(sentence: String? = nil, reopen: Bool = true) {
        guard trial else { return }
        if let line = sentence?.trimmingCharacters(in: .whitespacesAndNewlines), !line.isEmpty {
            config.capture.sentence = line
            saveConfig()
        }
        closeShield()
        trial = false
        state.block = nil
        state.tickets = []
        state.allowed = nil
        saveState()
        if reopen { windows.showFirstRun() }
    }

    func unseen(_ thing: Seen) -> Bool { !(state.seen ?? []).contains(thing.rawValue) }

    func markSeen(_ thing: Seen) {
        guard unseen(thing) else { return }
        state.seen = (state.seen ?? []) + [thing.rawValue]
        saveState()
    }

    /// Asks for Reminders once (the system shows its prompt only while the answer is open), then makes the missing lists.
    func setUpReminders() async {
        guard !dryRun else { return }               // the tools never ask macOS for anything: no prompt can open from them
        // A lane that was never named has no list yet: made now, the list would keep the placeholder for good.
        if await reminders.requestAccess() { reminders.ensure(lists: turLists.filter { list in !config.lanes.contains { $0.unnamed && $0.list == list } }) }
        sync()
    }

    // MARK: The block

    func startBlock() {
        Trace.log("action: start a block; front=\(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?") returnTo=\(returnTo?.bundleIdentifier ?? "nil")")
        guard state.block == nil, let lane = config.lanes.first(where: { $0.id == laneID }) else { return }
        let block = Block.start(id: UUID().uuidString, laneID: lane.id, plannedMinutes: minutes,
                                goal: goal.trimmingCharacters(in: .whitespacesAndNewlines), now: Date(), locked: locked)
        refreshToday()                                   // the day's leaks, as they stand when this block starts
        state.block = block
        state.tickets = []
        state.allowed = nil
        state.lastLaneID = lane.id
        goal = ""
        locked = false                                   // a promise is made for one block
        markSeen(.wall)                                  // the start card was in front, with the wall and its line
        log(.blockStarted(blockID: block.id, laneID: lane.id, plannedMinutes: block.plannedMinutes, goal: block.goal))
        for app in NSWorkspace.shared.runningApplications where lane.blockedApps.contains(app.bundleIdentifier ?? "") { app.hide() }
        if let back = returnTo, lane.blockedApps.contains(back.bundleIdentifier ?? "") { returnTo = nil }
        saveState()
        quiet(true)
        goBack()
    }

    /// What the popover says about today and this week, read from the log.
    struct Today: Equatable {
        var blocks = 0
        var focusedSeconds = 0
        var daysThisWeek = 0
        var bricksByDay = [Int](repeating: 0, count: 7)     // this week, from its first day
        var hollowByDay = [Int](repeating: 0, count: 7)     // of those, the bricks of blocks that had a leak
        var todayIndex = 0
        var streak = Streak.none
        var closed = 0                                      // goals ticked and tickets settled today
        var last: [String: BlockSummary] = [:]              // per lane: its last block, for planned against actual
        var leaks = 0                                       // the day's leaks (`Stakes`)
        var split = false                                   // two leaks or more, and the latest block was not a clean one
        var mood = Mood.calm                                // what Turi shows for the day (`Stakes.mood`)
        var cleanToday = false                              // a clean block of ten minutes or more today: the streak has its day
        var bricksToday: Int { bricksByDay[todayIndex] }
        var hollowToday: Int { hollowByDay[todayIndex] }
    }

    var dailyBricks: Int { state.dailyBricks ?? 6 }

    /// "להראות את היומן": asked for at the moment it is wanted, once.
    func turnCalendarOn() {
        guard !dryRun else { return }               // the tools never ask macOS for anything
        Task {
            state.showCalendar = await reminders.requestCalendar()
            saveState()
            refreshEvents()
        }
    }

    func refreshEvents() {
        events = state.showCalendar == true ? reminders.eventsToday() : []
    }

    /// Tickets for today or earlier, oldest first.
    var dueToday: [Reminders.Item] {
        let endOfToday = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date())) ?? Date()
        return items.filter { ($0.due ?? .distantFuture) < endOfToday }
    }

    func refreshToday() {
        refreshEvents()
        let calendar = Calendar.current
        let now = Date()
        var result = Today()
        var days: Set<Date> = []
        let entries = eventLog.read().entries
        let week = calendar.dateInterval(of: .weekOfYear, for: now)
        result.todayIndex = week.map { calendar.dateComponents([.day], from: $0.start, to: calendar.startOfDay(for: now)).day ?? 0 } ?? 0
        result.streak = Measures.streak(asOf: now, entries: entries, calendar: calendar)
        result.closed = Measures.closedToday(asOf: now, entries: entries, calendar: calendar)
        result.leaks = Stakes.leaksToday(asOf: now, entries: entries, calendar: calendar)
        result.mood = Stakes.mood(asOf: now, entries: entries, calendar: calendar)
        result.split = result.mood == .split
        for lane in config.lanes { result.last[lane.id] = Measures.lastBlock(laneID: lane.id, entries: entries) }
        for entry in entries {
            if case .blockEnded(let s) = entry.event, let week, week.contains(s.startedAt) {     // every brick is on the wall, short blocks too
                let day = calendar.dateComponents([.day], from: week.start, to: calendar.startOfDay(for: s.startedAt)).day ?? 0
                if result.bricksByDay.indices.contains(day) {
                    result.bricksByDay[day] += s.focusedSeconds / 600
                    if !Stakes.solidBricks(s) { result.hollowByDay[day] += s.focusedSeconds / 600 }
                }
            }
            guard case .blockEnded(let s) = entry.event, s.focusedSeconds >= 600 else { continue }   // a block counts from ten minutes
            if calendar.isDate(s.startedAt, inSameDayAs: now) {
                if s.isClean { result.cleanToday = true }
                result.blocks += 1
                result.focusedSeconds += s.focusedSeconds
            }
            if calendar.isDate(s.startedAt, equalTo: now, toGranularity: .weekOfYear) { days.insert(calendar.startOfDay(for: s.startedAt)) }
        }
        result.daysThisWeek = days.count
        today = result
    }

    /// The user's own urgent exit: everything opens at once and the clock stops.
    func startUrgent() {
        guard let name = config.exits.urgent?.name, var block = state.block else { return }
        block.startUrgent(reason: name, now: Date())
        state.block = block
        log(.urgentStarted(blockID: block.id, reason: name))
        saveState()
        if let waiting = shield {
            closeShield()
            activate(bundleID: waiting.bundleID)
        }
    }

    func endUrgent() {
        guard var block = state.block, case .urgent = block.phase else { return }
        block.endUrgent(now: Date())
        state.block = block
        log(.urgentEnded(blockID: block.id))
        saveState()
        shieldFrontIfListed()
    }

    func tick() {
        guard !asleep, var block = state.block else { return }
        let action = block.tick(now: Date(), holdPause: receipt != nil)
        state.block = block
        switch action {
        case .none: break
        case .pauseEnded:                           // a pause is not a way through: after five minutes the block runs again
            if config.look.sounds { NSSound(named: "Glass")?.play() }
            log(.resumed(blockID: block.id))
            shieldFrontIfListed()
        case .breakEndsSoon:                        // a minute before the break ends, and when it does: out loud
            if config.look.sounds { NSSound(named: "Glass")?.play() }
            notify("ההפסקה נגמרת בעוד דקה")
        case .breakEnded:
            if config.look.sounds { NSSound(named: "Glass")?.play() }
            notify("ההפסקה נגמרה. חוזרים ל\(lane(of: block)?.name ?? "בלוק")")
            log(.breakEnded(blockID: block.id))
            shieldFrontIfListed()
        case .plannedEnd:
            if config.look.sounds { NSSound(named: "Glass")?.play() }
            notify("הבלוק של \(lane(of: block)?.name ?? "") הגיע לסוף הזמן")
        case .autoClosed(let summary):
            finish(summary)
        }
        ticks += 1
        if action != .none || ticks % 10 == 0 { saveState() }
    }

    func togglePause() {
        Trace.log("action: pause or resume")
        guard config.exits.pause, var block = state.block else { return }
        if block.phase == .running {
            block.pause(now: Date())
            log(.paused(blockID: block.id))
        } else if block.phase == .paused {
            block.resume(now: Date())
            log(.resumed(blockID: block.id))
        } else {
            return
        }
        state.block = block
        saveState()
        if block.phase == .running { shieldFrontIfListed() }
    }

    func startBreak() {
        Trace.log("action: break")
        guard var block = state.block, block.offersBreak else { return }
        markSeen(.hold)                                  // the break is the one exit that is always held: it was held, so it is understood
        let minutes = config.exits.breakMinutes
        block.startBreak(minutes: minutes, now: Date())
        state.block = block
        log(.breakStarted(blockID: block.id, minutes: minutes))
        saveState()
        if let waiting = shield {
            closeShield()
            activate(bundleID: waiting.bundleID)
        }
    }

    /// "לחזור עכשיו": the break ends before its time.
    func endBreak() {
        guard var block = state.block, case .onBreak = block.phase else { return }
        block.endBreak(now: Date())
        state.block = block
        log(.breakEnded(blockID: block.id))
        saveState()
        shieldFrontIfListed()
    }

    /// "זה חלק מהעבודה": only with a reason. Without one the field asks for it and nothing opens.
    func allowWaitingApp(reason raw: String) {
        let reason = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        Trace.log("action: part of the work; reason letters=\(reason.count)")
        guard config.exits.allowApp, var block = state.block, let waiting = shield, hold(.partOfWork) != nil else { return }
        guard !reason.isEmpty else {
            askReason = true
            return
        }
        block.allow(bundleID: waiting.bundleID)
        state.block = block
        state.allowed = (state.allowed ?? []).filter { $0.bundleID != waiting.bundleID }
            + [AllowedApp(bundleID: waiting.bundleID, name: waiting.appName, reason: reason)]
        log(.allowed(blockID: block.id, bundleID: waiting.bundleID, reason: reason))
        saveState()
        closeShield()
        activate(bundleID: waiting.bundleID)
    }

    /// "לסיים את הבלוק": pauses the block and opens the receipt.
    func askToEnd() {
        Trace.log("action: end the block")
        if trial { return endTrial() }
        guard var block = state.block else { return }
        if block.phase == .running {
            block.pause(now: Date())
            state.block = block
            log(.paused(blockID: block.id))
        }
        closeShield()
        receipt = Receipt(ended: nil)
        saveState()
        windows.showReceipt()
    }

    /// The block ended without the user: closed by tur, or ended while tur was closed.
    func finish(_ summary: BlockSummary) {
        if trial { return endTrial() }
        log(.blockEnded(summary))
        planEnded(summary)
        state.block = nil
        quiet(false)
        askToNotify()
        closeShield()
        receipt = Receipt(ended: summary)
        saveState()
        windows.showReceipt()
    }

    /// What the receipt shows: the summary as it is, or as it will be when the paused block ends now.
    func receiptSummary(goalDone: Bool) -> BlockSummary? {
        if let ended = receipt?.ended { return ended }
        var block = state.block
        return block?.end(by: .user, goalDone: goalDone, now: Date())
    }

    /// The receipt's last button. `stop` is the line for next time; an empty one clears what was there.
    /// The receipt of a block tur closed itself has no such field, so the lane keeps the line it had.
    func closeReceipt(goalDone: Bool, stop: String = "") {
        let line = stop.trimmingCharacters(in: .whitespacesAndNewlines)
        if (receiptSummary(goalDone: goalDone)?.focusedSeconds ?? 0) >= 600 { markSeen(.brick) }
        if let laneID = state.block?.laneID ?? receipt?.ended?.laneID, receipt?.ended == nil || !line.isEmpty {
            var stops = state.stops ?? [:]
            stops[laneID] = line.isEmpty ? nil : line
            state.stops = stops
        }
        if receipt?.ended == nil, var block = state.block {
            let summary = block.end(by: .user, goalDone: goalDone, now: Date())
            log(.blockEnded(summary))
            planEnded(summary)
            state.block = nil
            quiet(false)
            askToNotify()
        }
        state.tickets = []
        receipt = nil
        saveState()
        windows.close("receipt")
    }

    /// The receipt's window was closed. A paused block stays paused.
    func receiptDismissed() {
        if receipt?.ended != nil { state.tickets = [] }
        receipt = nil
        markSeen(.receipt)
        saveState()
        // The start card waited for the receipt of a block that ended in the night. After the window has closed:
        // opened while it closes, the popover is taken down with it.
        Task { morning() }
    }

    // MARK: The clock, as text

    func clock(_ block: Block) -> String {
        func text(_ seconds: Int) -> String { String(format: "%02d:%02d", seconds / 60, seconds % 60) }
        if case .onBreak(let until) = block.phase { return text(max(0, Int(until.timeIntervalSinceNow.rounded()))) }
        guard let left = block.remainingSeconds else { return text(block.focusedSeconds) }
        return left >= 0 ? text(left) : "+" + text(-left)
    }

    /// "מושהה" or "הפסקה", or nothing while the block runs.
    func phaseWord(_ block: Block) -> String? {
        switch block.phase {
        case .paused: "מושהה"
        case .onBreak: "הפסקה"
        case .urgent: config.exits.urgent?.name ?? "דחוף"
        case .running: nil
        }
    }

    // MARK: Files

    func log(_ event: LogEvent) {
        if dryRun { return }
        if trial, case .ticket = event {} else if trial { return }      // of a trial, only its tickets are real
        try? eventLog.append(LogEntry(at: Date(), event: event))
    }

    private var saveFailing = false
    private var stateURL: URL { dir.appendingPathComponent("state.json") }

    /// A state.json that cannot be read is moved aside as state.json.bad-<time>, never written over.
    /// The developer tools write nothing, so they leave it where it is.
    private func loadState() -> SavedState {
        SafeFile.read(SavedState.self, from: stateURL, now: Date(), keepAside: !dryRun) ?? SavedState()
    }

    /// A failed save is written to the trace once, not at every tick, and again only after a save went through.
    /// The user is not told: the block runs on in memory, and the next save tries again.
    func saveState() {
        guard !dryRun, !trial else { return }        // a trial is never on disk: quitting in the middle leaves no block behind
        do {
            try SafeFile.write(state, to: stateURL)
            saveFailing = false
        } catch {
            if !saveFailing { Trace.log("state.json could not be saved: \(error)") }
            saveFailing = true
        }
    }

    // MARK: Other apps

    /// Brings tur forward so that its window can take the keyboard.
    func comeForward() {
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Back to where the user was; with nowhere to return, Finder comes forward. tur never hides itself here: hidden,
    /// it left the choice of the next app to macOS, and a listed one brought the shield straight back.
    /// A listed app is never chosen.
    func goBack() {
        let listed = state.block.flatMap(lane(of:))?.blockedApps ?? []
        let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first
        let back = [returnTo, finder].compactMap { $0 }.first { !$0.isTerminated && !listed.contains($0.bundleIdentifier ?? "") }
        Trace.log("go back to \(back?.bundleIdentifier ?? "nowhere")")
        back?.activate()
    }

    func activate(bundleID: String) {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else { return }
        app.unhide()
        app.activate()
    }
}
