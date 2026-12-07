import AppKit
import TurCore
import os

extension AppModel {
    /// Follows which app comes forward, and starts the watchdog.
    func watch() {
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                                          object: nil, queue: .main) { [weak self] note in
            guard let pid = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier else { return }
            MainActor.assumeIsolated {
                if let app = NSRunningApplication(processIdentifier: pid) { self?.activated(app) }
            }
        }
        watchdog.start()
    }

    /// An app came forward: TurCore decides whether it gets the shield.
    func activated(_ app: NSRunningApplication) {
        // tur itself is never an arrival: by its identifier, and by its process when it runs with none (a bare build).
        guard app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              let id = ShieldPolicy.arrival(app.bundleIdentifier, own: ownID) else { return }
        let lane = state.block.flatMap(lane(of:))
        let decision = policy.decide(activated: id, block: state.block, lane: lane, ownBundleID: ownID, now: Date())
        if state.block != nil { Trace.log("came forward: \(id) -> \(decision)") }
        switch decision {
        case .none:
            if lane?.blockedApps.contains(id) != true { returnTo = app }
            // An app that is not listed is in front, so the shield has nothing to cover. Left up, it would sit over
            // everything without the keyboard: the screen looks blocked and no key reaches it.
            if shield != nil { closeShield(returned: true, goBack: false) }
        case .shield:
            // The app is not hidden here. Hiding an app as it arrives makes macOS hand the front back to the app before
            // it, and that arrival read as a real switch to an app that is not listed: the shield left 13 to 40 ms after
            // it showed (and, before that rule existed, stayed up without the keyboard). The wall covers the app, and
            // the app is hidden when the user goes back (`closeShield`).
            showShield(over: app, id: id, asWindow: false)
        case .shieldAsWindow:
            showShield(over: app, id: id, asWindow: true)
        }
    }

    /// After a break or a pause: the app in front may be a listed one.
    func shieldFrontIfListed() {
        if let front = NSWorkspace.shared.frontmostApplication { activated(front) }
    }

    private func showShield(over app: NSRunningApplication, id: String, asWindow: Bool) {
        let now = Date()
        if shield == nil, var block = state.block {         // one jump per shield, however often the app comes back
            block.recordJump(bundleID: id, now: now)
            state.block = block
            log(.jump(blockID: block.id, bundleID: id))
            saveState()
        }
        shield = ShieldState(bundleID: id, appName: app.localizedName ?? id, asWindow: asWindow, since: shield?.since ?? now)
        watchdog.arm(true)
        shieldUI.show()
    }

    /// Takes the shield off the screen. `returned`: by Esc or by a ticket, which counts as a return to the block.
    func closeShield(returned: Bool = false, goBack back: Bool = true) {
        guard let closing = shield else { return shieldUI.hide() }      // a wall with no shield behind it must still come down
        Trace.log("shield closes; returned=\(returned)")
        if closing.printed != nil { markSeen(.ticket) }      // the first ticket was on screen with its line
        shield = nil
        shieldText = ""
        askReason = false
        shieldUI.hide()
        watchdog.arm(false)
        guard returned else { return }
        if var block = state.block {
            let now = Date()
            _ = block.recordReturn(now: now)
            state.block = block
            log(.returned(blockID: block.id, afterSeconds: Int(now.timeIntervalSince(closing.since))))
            saveState()
        }
        // Back to the block: the listed app goes out of view, so it cannot be read once the wall is gone. It is not
        // the app in front at this moment (tur or the app the user moved to is), so hiding it moves nothing forward.
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: closing.bundleID) { _ = app.hide() }
        if back { goBack() }
    }

    /// Enter in the shield's field.
    func shieldTicket(_ text: String) {
        Trace.log("action: Enter in the shield's field; letters=\(text.count)")
        guard shield?.toast == nil else { return }
        let captured = capture(text, source: .shield)
        shield?.notSaved = captured == .notSaved
        guard case .number(let number) = captured else { return }
        if config.look.sounds { NSSound(named: "Pop")?.play() }
        guard config.capture.ticketAnimation else { return closeShield(returned: true) }   // no printed ticket: straight back
        shield?.toast = "נשמר כפתק \(Self.padded(number))"
        shield?.printed = state.tickets.last { $0.number == number }
            ?? BlockTicket(number: number, text: text.trimmingCharacters(in: .whitespacesAndNewlines), destination: .inbox, fromBundleID: nil)
        guard !trial else { return }                  // the trial's first ticket stays until the user moves on
        let first = unseen(.ticket)                   // the first ticket stays long enough to read what a ticket is
        Task {
            try? await Task.sleep(for: .milliseconds(first ? 6000 : 900))
            if shield?.toast != nil { closeShield(returned: true) }
        }
    }
}

/// The app can never lock the Mac: while a shield is on screen, a thread asks the main thread every second
/// whether it is alive, and ends the process when five questions in a row stay unanswered.
final class Watchdog: Sendable {
    private struct State {
        var armed = false
        var asked = false       // a question is waiting for the main thread
        var missed = 0
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    func arm(_ on: Bool) {
        state.withLock {
            $0.armed = on
            $0.missed = 0
        }
    }

    func start() {
        let state = state
        let thread = Thread {
            while true {
                Thread.sleep(forTimeInterval: 1)
                let stuck = state.withLock { s -> Bool in
                    s.missed = s.asked && s.armed ? s.missed + 1 : 0
                    s.asked = true
                    return s.missed >= 5
                }
                if stuck { _exit(1) }               // state.json is at most ten seconds old; the block comes back at the next launch
                DispatchQueue.main.async { state.withLock { $0.asked = false } }
            }
        }
        thread.name = "tur.watchdog"
        thread.start()
    }
}
