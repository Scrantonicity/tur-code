import AppKit
import SwiftUI
import TurCore

// What leaving a block costs, on the screens (`Stakes` decides; D66).

extension AppModel {
    /// The day's leaks so far: the blocks that ended today, and what the running block has let out.
    var leaksNow: Int { today.leaks + (state.block.map { $0.allowedApps.count + $0.urgents } ?? 0) }

    /// Seconds an exit has to be held: 0 is a click, nil is not offered. Ending is early before the planned end only;
    /// a stopwatch has none. The first run's trial block costs nothing.
    func hold(_ exit: Exit) -> Int? {
        guard let block = state.block, !trial else { return 0 }
        if exit == .endEarly, block.plannedMinutes == 0 || block.focusedSeconds >= block.plannedMinutes * 60 { return 0 }
        return Stakes.hold(for: exit, leaksToday: leaksNow, locked: block.locked)
    }

    /// The lines under an exit while it is held: what it costs, and the streak when the day still owes it a clean block.
    /// Letting an app through does not stop the clock, so its price is the block's bricks, not the minutes of this one.
    func stakes(_ exit: Exit) -> [String] {
        guard let block = state.block else { return [] }
        var lines: [String] = []
        let lost = Stakes.lostMinutes(focusedSeconds: block.focusedSeconds)
        switch exit {
        case .endEarly:
            if lost > 0 { lines.append("עוד \(10 - lost) דקות והלבנה הבאה נבנית. אם מסיימים עכשיו, היא אובדת") }
        case .partOfWork: lines.append("הבלוק יירשם כבלוק שיצאת ממנו, והלבנים שלו יסומנו כחלולות")
        }
        if case .days(let days) = today.streak, days > 1, !today.cleanToday {
            lines.append("רצף של \(days) ימים. הוא נמשך אם יש היום בלוק אחד שלם")
        }
        return lines
    }

    /// The colour of the primary action: the running block's lane, or the lane picked on the start card.
    var accentHex: String {
        (state.block.flatMap(lane(of:)) ?? config.lanes.first { $0.id == laneID })?.colorHex ?? Lane.swatches[0]
    }

    /// Bricks of the running block are hollow from its first leak.
    var blockLeaked: Bool { state.block.map { !$0.allowedApps.isEmpty || $0.urgents > 0 } ?? false }

    /// Quitting in the middle of a block closes it, not clean. Its bricks stay on the wall, hollow.
    func endByQuit() {
        guard !trial, var block = state.block else { return }
        Trace.log("the block is closed by a quit; shield on screen=\(shield != nil)")
        let summary = block.end(by: .quit, goalDone: false, now: Date())
        log(.blockEnded(summary))
        planEnded(summary)
        quiet(false)                 // before the block is cleared: `quit` runs the Shortcut only for a block that is still there
        state.block = nil
        state.tickets = []
        state.allowed = nil
        saveState()
    }
}

extension AppDelegate {
    /// One question, once, before a quit that would close a block. With the shield up there is no question: tur can
    /// never hold the Mac, so ⌘Q there leaves at once, and the block is closed the same way.
    /// A quit that the system asks for (log out, restart, shut down) is never held up: the block is saved as it is.
    @objc func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if NSAppleEventManager.shared().currentAppleEvent?.eventID == kAEQuitApplication { return .terminateNow }
        guard let model = AppModel.current, model.state.block != nil, !model.trial, !model.dryRun else { return .terminateNow }
        if model.shield != nil || model.quitAnswered {
            model.endByQuit()
            return .terminateNow
        }
        model.windows.showQuitAsk()
        return .terminateCancel
    }
}

/// "יש בלוק פתוח": staying is the main button.
struct QuitAskView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("יש בלוק באמצע").font(Theme.headline(40))
            Text("אם יוצאים מטור עכשיו, הבלוק נסגר ונרשם כבלוק שיצאת ממנו.").font(Theme.body(15)).foregroundStyle(Theme.ink2)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 4)
            Spacer(minLength: 24)
            HStack(spacing: 8) {
                Button { model.windows.close("quit") } label: { Text("להישאר בבלוק").frame(minWidth: 136) }
                    .buttonStyle(TurButton(filled: true)).keyboardShortcut(.defaultAction)
                Button("לצאת בכל זאת") {
                    model.quitAnswered = true
                    NSApp.terminate(nil)
                }
                .buttonStyle(TurButton(quiet: true))
            }
        }
        .padding(.horizontal, 40).padding(.top, 4).padding(.bottom, 32)
        .frame(width: 480, height: 204, alignment: .topLeading)
    }
}

/// The promise on the start card: one switch.
struct LockRow: View {
    @Binding var isOn: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Label("לנעול את הבלוק הזה", systemImage: "lock").labelStyle(IconFirst()).font(Theme.body(14.5, bold: true))
                Text("אפליקציה חסומה לא נפתחת עד סוף הבלוק. לסיים לפני הזמן: בהחזקה של \(Stakes.hold(for: .endEarly, leaksToday: 0, locked: true) ?? 0) שניות.")
                    .font(Theme.body(12.5)).foregroundStyle(Theme.paperInk2).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Toggle("לנעול את הבלוק הזה", isOn: $isOn).labelsHidden().toggleStyle(TurSwitch())
        }
    }
}

/// Under the exits, while one is held: what it costs, and what the streak needs.
struct StakeLines: View {
    let lines: [String]
    let fg: Color
    let fg2: Color

    var body: some View {
        VStack(spacing: 12) {
            Rectangle().fill(fg.opacity(0.25)).frame(height: 1)
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                if let first = lines.first { Text(first).font(Theme.body(15, bold: true)) }
                Spacer(minLength: 0)
                if lines.count > 1 { Text(lines[1]).font(Theme.body(15)).foregroundStyle(fg2) }
            }
        }
        .foregroundStyle(fg)
        .accessibilityElement(children: .combine)
    }
}
