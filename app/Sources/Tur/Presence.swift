import AppKit
import ServiceManagement
import TurCore
import UserNotifications

/// tur being there: one copy of it, opened with the Mac, awake only when the Mac is, and the start card once a morning.
@MainActor
enum Presence {
    /// The settings of the environment that make a run a developer tool: it draws or checks beside the copy in use.
    static let toolNames = ["TUR_SNAPSHOT", "TUR_PROBE", "TUR_CHECK", "TUR_PRESENCE"]
    static var isTool: Bool { toolNames.contains { ProcessInfo.processInfo.environment[$0] != nil } }

    /// Every other process with tur's identifier, and whether it is a developer tool's run.
    static func others() -> [(app: NSRunningApplication, tool: Bool)] {
        guard let id = Bundle.main.bundleIdentifier else { return [] }
        let own = ProcessInfo.processInfo.processIdentifier
        return NSRunningApplication.runningApplications(withBundleIdentifier: id).filter { $0.processIdentifier != own }
            .map { ($0, isTool($0.processIdentifier)) }
    }

    /// Another running copy of tur, if there is one. A developer tool's run is not a copy: it carries tur's identifier,
    /// and while one ran, a launch by hand found it, brought it "forward" and left with nothing on the screen.
    static func otherCopy() -> NSRunningApplication? { others().first { !$0.tool }?.app }

    /// Whether that process was started as a developer tool: its environment, as the system holds it, has one of the
    /// names. Nothing is written anywhere, so nothing is left behind by a tool that was killed.
    /// A process that cannot be read is taken as a real copy.
    static func isTool(_ pid: pid_t) -> Bool {
        var mib = [CTL_KERN, KERN_PROCARGS2, pid], size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 0 else { return false }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &bytes, &size, nil, 0) == 0 else { return false }
        // The arguments and then the environment, each ended by a zero byte: a setting starts right after one.
        let held = String(decoding: bytes.prefix(size), as: UTF8.self)
        return toolNames.contains { held.contains("\0" + $0 + "=") }
    }

    /// Adds tur to the Mac's login items, or takes it out. False when macOS refuses, as it may for an ad-hoc build.
    static func setOpenAtLogin(_ on: Bool) -> Bool {
        let service = SMAppService.mainApp
        if (service.status == .enabled) == on { return true }
        do {
            try on ? service.register() : service.unregister()
            return true
        } catch {
            Trace.log("login item: \(on ? "register" : "unregister") failed: \(error.localizedDescription)")
            return false
        }
    }

    /// Runs one of the user's own Shortcuts by name, with a word on its standard input. Nothing waits for it, and a
    /// Shortcut that is not there, or fails, changes nothing: the trace gets how it ended, never its name.
    static func runShortcut(_ name: String, input: String, why: String) {
        let process = Process(), stdin = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
        process.arguments = ["run", name]
        process.standardInput = stdin
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { done in
            let status = done.terminationStatus
            Task { @MainActor in Trace.log("quiet: the Shortcut for \(why) ended with \(status)") }
        }
        do {
            try process.run()
            try? stdin.fileHandleForWriting.write(contentsOf: Data(input.utf8))
            try? stdin.fileHandleForWriting.close()
        } catch {
            Trace.log("quiet: the Shortcut for \(why) could not be started: \(error.localizedDescription)")
        }
    }
}

extension AppModel {
    /// Quiet during a block: the user's Shortcut for a block's start runs when one starts, and the one for its end
    /// when the block ends, is closed by tur, or tur quits. Never for the first run's trial, never from the developer tools.
    func quiet(_ starting: Bool) {
        guard !dryRun, !trial, let name = config.quiet.shortcut(starting: starting) else { return }
        Presence.runShortcut(name, input: starting ? "on" : "off", why: starting ? "a block's start" : "a block's end")
    }

    /// The Mac's own notifications are asked for when a block ends: macOS shows its question the first time only, so
    /// that is the end of the first block, when tur first has something to say. Never from the developer tools.
    func askToNotify() {
        guard config.look.notifications, !dryRun, !trial, Bundle.main.bundleIdentifier != nil else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { granted, _ in
            Task { @MainActor in Trace.log("notifications: allowed=\(granted)") }
        }
    }

    /// One line from tur, as a notification of the Mac. Until the user has said yes, macOS drops it.
    func notify(_ line: String) {
        guard config.look.notifications, !dryRun, !trial, Bundle.main.bundleIdentifier != nil else { return }
        let content = UNMutableNotificationContent()
        content.title = line
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    static let loginItemLine = "macOS לא נתן להוסיף את טור לפריטי ההתחברות. אפשר להוסיף אותו ידנית: הגדרות המערכת, כללי, פריטי התחברות"

    /// The settings' switch, and launch. The developer tools never touch the login items.
    func applyOpenAtLogin() {
        if !dryRun { loginItemFailed = !Presence.setOpenAtLogin(config.openAtLogin) }
    }

    func watchSleep() {
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.sleeps() }
        }
        center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.woke() }
        }
    }

    /// The Mac goes to sleep: the block is counted up to this moment, and the clock stands until `woke`.
    /// Without this, a tick during the sleep or right after it would count the sleep as focus.
    func sleeps() {
        Trace.log("the Mac sleeps")
        tick()
        asleep = true
        saveState()
    }

    /// The Mac woke. A block asleep more than five minutes ended when the Mac slept, and its receipt opens;
    /// a shorter sleep is not counted as focus. A closed lid is not a quit: the block ends as one tur closed, with no leak.
    func woke(now: Date = Date()) {
        Trace.log("the Mac woke")
        asleep = false
        restoreBlock(now: now, by: .auto)
        morning(now: now)
    }

    /// At launch and at wake: the block as it is after the time tur, or the Mac, was away.
    func restoreBlock(now: Date, by: EndedBy = .quit) {
        guard var block = state.block else { return }
        if let summary = block.restore(now: now, by: by) { return finish(summary) }
        state.block = block
        saveState()
    }

    /// Once a day, at launch or at wake, with no block running and no receipt on screen: the start card opens by itself.
    /// With a receipt open it waits for the receipt to close.
    func morning(now: Date = Date()) {
        let d = Calendar.current.dateComponents([.year, .month, .day], from: now)
        let today = "\(d.year ?? 0)-\(d.month ?? 0)-\(d.day ?? 0)"
        guard state.lastMorning != today, state.block == nil, receipt == nil, !config.lanes.isEmpty else { return }
        state.lastMorning = today
        saveState()
        MenuBar.current?.open()
    }
}
