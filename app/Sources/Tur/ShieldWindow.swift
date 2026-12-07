import AppKit
import SwiftUI
import TurCore

/// A window that can take the keyboard without a title bar, and hands its keys to `onKey` first.
/// It takes no system key: only key presses that reach this window.
final class ShieldWindow: NSWindow {
    var onKey: ((NSEvent) -> Bool)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        onKey?(event) == true || super.performKeyEquivalent(with: event)
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown {
            let special = [53: "Esc", 36: "Return", 48: "Tab"][Int(event.keyCode)] ?? (event.modifierFlags.contains(.command) ? "cmd+\(event.keyCode)" : "a letter")
            Trace.log("shield key: \(special); window key=\(isKeyWindow)")
        } else if event.type == .leftMouseDown {
            Trace.log("shield click at \(Int(event.locationInWindow.x)),\(Int(event.locationInWindow.y)); window key=\(isKeyWindow)")
        }
        if event.type == .keyDown, onKey?(event) == true { return }
        super.sendEvent(event)
    }
}

/// The shield's windows: one per screen in the lane's colour, or one ordinary window for an app that keeps returning.
@MainActor
final class ShieldUI {
    private unowned let model: AppModel
    private var windows: [ShieldWindow] = []
    private var front: ShieldWindow?            // the window with the content: the one that takes the keyboard
    private var asWindow = false

    init(model: AppModel) {
        self.model = model
        // A screen was plugged in, taken away or resized: the walls were cut for the screens as they were.
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.model.shield != nil else { return }
                Trace.log("screens changed while the shield is up: its windows are rebuilt")
                self.hide()
                self.show()
            }
        }
    }

    func show() {
        guard let shield = model.shield, let block = model.state.block, let lane = model.lane(of: block),
              let main = NSScreen.main ?? NSScreen.screens.first else { return }
        if windows.isEmpty || asWindow != shield.asWindow {
            hide()
            asWindow = shield.asWindow
            let wall = NSColor(Color(hex: lane.colorHex))
            if shield.asWindow {
                windows = [window(WindowFit.fit(size: NSSize(width: 1040, height: 640), in: main.visibleFrame), style: [.titled], wall: wall, content: true)]
            } else {
                windows = NSScreen.screens.map { screen in
                    let w = window(screen.frame, style: [.borderless], wall: wall, content: screen == main)
                    w.level = .statusBar
                    w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
                    return w
                }
            }
        }
        Trace.log("shield shows over \(shield.bundleID); windows=\(windows.count) asWindow=\(shield.asWindow)")
        windows.forEach { $0.orderFrontRegardless() }
        model.comeForward()
        front?.makeKeyAndOrderFront(nil)
    }

    func hide() {
        windows.forEach { $0.orderOut(nil) }
        windows = []
        front = nil
    }

    private func window(_ frame: NSRect, style: NSWindow.StyleMask, wall: NSColor, content: Bool) -> ShieldWindow {
        let w = ShieldWindow(contentRect: frame, styleMask: style, backing: .buffered, defer: false)
        w.setFrame(frame, display: false)
        w.isReleasedWhenClosed = false
        w.backgroundColor = wall
        w.title = "טור"
        w.appearance = NSAppearance(named: .aqua)
        // Every wall takes the keys: a click on a second screen's wall makes it the key window, and Esc must still work there.
        w.onKey = { [unowned model] event in
            let command = event.modifierFlags.contains(.command)
            switch (event.keyCode, command) {                 // key codes, so a Hebrew layout changes nothing
            case (53, false): model.closeShield(returned: true)   // Esc
            // An exit that has to be held has no key: a key press cannot be held for it.
            case (37, true):                                        // ⌘L
                if model.hold(.partOfWork) == 0 || model.shieldText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    model.allowWaitingApp(reason: model.shieldText)
                }
            case (35, true): model.togglePause()                   // ⌘P
            case (14, true): if model.hold(.endEarly) == 0 { model.askToEnd() }   // ⌘E
            default: return false
            }
            return true
        }
        guard content else { return w }
        let host = NSHostingView(rootView: ShieldView().modifier(Accented()).environmentObject(model))
        host.sizingOptions = []                 // the screen sizes the shield; left on, SwiftUI's ideal size resized the window to 2480 high
        w.contentView = host
        w.setFrame(frame, display: false)
        front = w
        return w
    }
}

/// The shield: whose turn it is, one field that takes a number and goes back, one plain way back and the quiet ones.
/// Beside them the block's state: the clock on the board, the goal, the day's bricks.
struct ShieldView: View {
    @EnvironmentObject var model: AppModel
    @State private var sentence = ""               // the trial block: the user's own line, as it will stand on this screen
    @State private var holding: Exit?              // the exit that is being held
    @State private var fieldWidth: CGFloat = 420   // the ticket field's own width, read from the screen: its height follows the text
    var preview: Exit? = nil                       // the developer tools: drawn as it is in the middle of that hold

    var body: some View {
        if let shield = model.shield, let block = model.state.block, let lane = model.lane(of: block) {
            GeometryReader { screen in
                let k = min(1.1, max(0.55, screen.size.width / 1470))      // the mockup is drawn 1470 wide
                let fg = Theme.onWall(lane.colorHex), fg2 = Theme.onWall2(lane.colorHex)
                HStack(alignment: .center, spacing: 104 * k) {
                    words(shield, block, lane, k: k, fg: fg, fg2: fg2).frame(maxWidth: .infinity, alignment: .leading)
                    art(shield, block, lane, k: k, fg: fg, fg2: fg2).frame(width: 400 * k)
                        .animation(.spring(duration: 0.45, bounce: 0.35), value: shield.printed)
                }
                .padding(.horizontal, 128 * k).padding(.top, 72 * k).padding(.bottom, 48 * k)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .top) {
                    HStack(spacing: 8) {
                        if let glyph = TuriView.image("glyph") {
                            Image(nsImage: glyph).renderingMode(.template).resizable().aspectRatio(contentMode: .fit).frame(height: 23)
                        }
                        Text("טור").font(Theme.headline(24))
                        Spacer()
                        if model.trial { Text("בלוק ניסיון · צעד 4 מתוך 5").font(Theme.body(14)).foregroundStyle(fg2) }
                    }
                    .padding(.horizontal, 128 * k).padding(.top, 40 * k)
                }
                .foregroundStyle(fg)
                .background(Color(hex: lane.colorHex))
            }
            .environment(\.layoutDirection, .rightToLeft)
            .environment(\.colorScheme, .light)
            .onAppear { sentence = model.config.capture.sentence }
        }
    }

    private func appTag(_ shield: ShieldState, fg: Color) -> some View {
        HStack(spacing: 6) {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: shield.bundleID) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 16, height: 16)
            }
            Text(shield.appName).font(.system(size: 14, weight: .medium))
        }
        .padding(.horizontal, 10).frame(height: 28)
        .background(fg.opacity(0.14), in: RoundedRectangle(cornerRadius: 6))
        .environment(\.layoutDirection, .leftToRight)
    }

    /// The headline in two lines that sit close, as Karantina is drawn. The second line shrinks before it is cut.
    private func headline(_ first: String, _ second: String? = nil, k: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: -22 * k) {
            Text(first)
            if let second { Text(second) }
        }
        .font(Theme.headline(116 * k)).lineLimit(1).minimumScaleFactor(0.5)
        .accessibilityElement().accessibilityLabel(first + " " + (second ?? "")).accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private func words(_ shield: ShieldState, _ block: Block, _ lane: Lane, k: CGFloat, fg: Color, fg2: Color) -> some View {
        let after = model.trial && shield.printed != nil       // the first run: the moment after the first ticket
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(after ? "מאחורי המסך הזה מחכה" : "חסום עד סוף הבלוק:").font(Theme.body(16)).foregroundStyle(fg2)
                appTag(shield, fg: fg)
                if block.locked {
                    Label("בלוק נעול", systemImage: "lock.fill").labelStyle(IconFirst(gap: 6)).font(Theme.medium(14))
                        .padding(.horizontal, 10).frame(height: 28)
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(fg.opacity(0.55), lineWidth: 1.2))
                }
            }
            Group {
                if after {
                    headline("זה כל הרעיון:", "כותבים, וחוזרים", k: k)
                } else if let ticket = shield.printed {
                    headline("הפתק נשמר", "מספר \(AppModel.padded(ticket.number))", k: k)
                } else {
                    headline("עכשיו התור", "של \(lane.name)", k: k)
                }
            }
            .padding(.top, 16 * k)

            if shield.printed != nil, model.unseen(.ticket) {
                Explain(model.reminders.granted ? Seen.ticket.line : Seen.ticket.line.replacingOccurrences(of: ", ב-Reminders", with: ""), on: fg)
                    .frame(maxWidth: 560).padding(.top, 20 * k)
            } else {
                Text(shield.printed == nil ? model.config.capture.sentence : "הוא מחכה ברשימה, ויופיע שוב בסוף הבלוק. חוזרים לעבודה")
                    .font(Theme.body(19 * max(k, 0.8))).foregroundStyle(fg2).padding(.top, 20 * k)
            }

            if after {
                Text("המשפט שיופיע כאן בכל פעם, במילים שלך").font(Theme.headline(32)).padding(.top, 40 * k).padding(.bottom, 12)
                RTLTextField(placeholder: Capture().sentence, text: $sentence, size: 19, autofocus: true) { model.endTrial(sentence: sentence) }
                    .padding(.horizontal, 24).modifier(FieldBox(height: 72 * max(k, 0.8), radius: 14, ring: true))
                HStack(spacing: 8) {
                    Button("לסיים את הניסיון ולהמשיך") { model.endTrial(sentence: sentence) }.buttonStyle(TurButton(fg: Theme.paper, filled: true))
                    Button("לנסות שוב") { model.closeShield(returned: true) }.buttonStyle(ExitButton(fg: fg, main: true))
                }
                .padding(.top, 20 * k)
            } else if shield.printed == nil {
                // The field grows with what is typed: a long thought goes on to the next line, up to about eight lines.
                let size = 19 * max(k, 0.8)
                let one = RTLTextField.height(of: "", size: size, width: 400)
                let tall = RTLTextField.height(of: model.shieldText, size: size, width: max(fieldWidth, 120))
                let many = tall > one * 1.5
                HStack(spacing: 12) {
                    RTLTextField(placeholder: model.askReason ? "בשביל מה צריך את \(shield.appName) עכשיו? כותבים כאן, ולוחצים שוב" : "מה רצית לעשות שם? כותבים כאן, וזה נשמר",
                                 text: $model.shieldText, size: size, autofocus: true, wraps: true) { model.shieldTicket(model.shieldText) }
                        .frame(height: min(max(tall, one), one * 8))
                        .background(GeometryReader { g in
                            Color.clear.onAppear { fieldWidth = g.size.width }.onChange(of: g.size.width) { fieldWidth = $1 }
                        })
                    if k >= 0.8 { Text("מספר הפתק").font(Theme.body(13)).foregroundStyle(Theme.paperInk2).fixedSize() }
                    Stub(number: model.nextNumber)
                    Button("לשמור פתק ולחזור") { model.shieldTicket(model.shieldText) }.buttonStyle(TurButton(filled: true)).fixedSize()
                }
                .padding(.leading, 24).padding(.trailing, 12).padding(.vertical, many ? 14 : 0)
                .modifier(FieldBox(height: 72 * max(k, 0.8), radius: 14, ring: true))
                .padding(.top, 48 * k)
                if shield.notSaved { Text(AppModel.notSavedLine).font(Theme.body(15, bold: true)).padding(.top, 12) }
                exits(block, fg: fg, fg2: fg2).padding(.top, 20 * k)
            }
        }
    }

    /// One plain way back, outlined; the others quiet. An exit switched off in the settings is absent, and so is
    /// "זה חלק מהעבודה" in a locked block. An exit that costs something is held (`Stakes.hold`), and while it is held
    /// a line under the exits says what is at stake.
    private func exits(_ block: Block, fg: Color, fg2: Color) -> some View {
        let back = Button("סתם קפצתי. לחזור לעבודה") { model.closeShield(returned: true) }.buttonStyle(ExitButton(fg: fg, main: true))
        let allowWait = model.hold(.partOfWork), endWait = model.hold(.endEarly) ?? 0
        let reason = !model.shieldText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let held = holding ?? preview
        let open = "לפתוח את \(model.shield?.appName ?? "") לצורך העבודה", rest = "הפסקה של \(model.config.exits.breakMinutes) דק׳"
        // The quiet exits go on to a second row when they do not fit in one (a named urgent exit makes five): a name is never cut.
        let quiet = Flow(spacing: 4, lineSpacing: 0) {
            if model.config.exits.allowApp, let allowWait {
                // The reason comes first: with nothing typed the button asks for it, and only then does it wait.
                if allowWait > 0, reason {
                    HoldButton(title: open, seconds: allowWait, fg: fg, preview: preview == .partOfWork,
                               onPressing: { holding = $0 ? .partOfWork : nil }) { model.allowWaitingApp(reason: model.shieldText) }
                } else {
                    Button { model.allowWaitingApp(reason: model.shieldText) } label: { Label(open, systemImage: "lock.open") }
                }
            }
            if model.config.exits.pause {
                Button { model.togglePause() } label: {
                    Label(block.phase == .paused ? "להמשיך את הבלוק" : "לעצור את השעון", systemImage: block.phase == .paused ? "play" : "pause")
                }
            }
            if block.offersBreak { HoldButton(title: rest, seconds: model.config.exits.holdSeconds, fg: fg) { model.startBreak() } }
            if let urgent = model.config.exits.urgent?.name {
                Button { model.startUrgent() } label: { Label(urgent, systemImage: "exclamationmark.circle") }
            }
            if endWait > 0 {
                HoldButton(title: "לסיים את הבלוק", seconds: endWait, fg: fg, preview: preview == .endEarly,
                           onPressing: { holding = $0 ? .endEarly : nil }) { model.askToEnd() }
            } else {
                Button { model.askToEnd() } label: { Label("לסיים את הבלוק", systemImage: "flag") }
            }
        }
        .buttonStyle(ExitButton(fg: fg))
        return VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 4) { back; Spacer(minLength: 8); quiet }
                VStack(alignment: .leading, spacing: 8) { back; quiet.padding(.leading, -12) }
            }
            // Its place is kept while nothing is held, so the button does not move under the finger.
            if endWait > 0 || (allowWait ?? 0) > 0 {
                StakeLines(lines: model.stakes(held ?? .endEarly), fg: fg, fg2: fg2).opacity(held == nil ? 0 : 1)
            }
            if model.unseen(.hold), !model.trial { Explain(Seen.hold.line, on: fg).frame(maxWidth: 560) }
        }
    }

    @ViewBuilder
    private func art(_ shield: ShieldState, _ block: Block, _ lane: Lane, k: CGFloat, fg: Color, fg2: Color) -> some View {
        let board = Board(text: model.clock(block), size: 104 * k, radius: 16, pad: 22 * k, dim: block.phase == .paused)
        VStack(spacing: 0) {
            if let ticket = shield.printed {
                board.zIndex(1)
                // The ticket comes out from under the board, with the number that waited in the field.
                TicketCard(number: ticket.number, text: ticket.text,
                           footer: "מחכה ב" + Filing.listName(for: ticket.destination, config: model.config),
                           header: "טור · " + (model.trial ? "בלוק ניסיון" : lane.name), tuck: 24)
                    .scaleEffect(min(1, k / 0.8), anchor: .top)
                    .padding(.top, -28)
                    .transition(.move(edge: .top).combined(with: .opacity))
                if model.trial {
                    Text(model.reminders.granted ? "הפתק הזה אמיתי. הוא כבר ב-Reminders" : "הפתק הזה אמיתי. הוא שמור במק")
                        .font(Theme.body(13.5)).foregroundStyle(fg2).padding(.top, 24)
                }
            } else {
                if model.config.look.turi {
                    TuriView(name: block.jumps >= 3 ? "split" : "lift", height: 158 * k).padding(.bottom, -14 * k).zIndex(1)
                }
                board
                if let word = model.phaseWord(block) { Text(word).font(Theme.body(15, bold: true)).padding(.top, 16) }
                if !block.goal.isEmpty {
                    VStack(spacing: 4) {
                        Text("המטרה של הבלוק").font(Theme.body(13.5)).foregroundStyle(fg2)
                        Text(block.goal).font(Theme.body(18, bold: true)).multilineTextAlignment(.center)
                    }
                    .padding(.top, 24 * k)
                }
                // The day's bricks: the ones laid today, the one filling now, and what is left of the day's own target.
                let done = model.today.bricksToday + block.focusedSeconds / 600
                let empty = max(0, min(model.dailyBricks, 12) - done - 1)
                let count = CGFloat(min(done, 12) + 1 + empty)
                // Today's hollow bricks come first; this block's are hollow from its first leak.
                let hollow = model.today.hollowToday + (model.blockLeaked ? block.focusedSeconds / 600 : 0)
                Bricks(done: done, hollow: hollow, part: Double(block.focusedSeconds % 600) / 600, empty: empty, color: fg2,
                       width: min(48 * k, (400 * k - 6 * (count - 1)) / count), height: 16 * k)
                    .padding(.top, 32 * k)
                Text("עוד \((600 - block.focusedSeconds % 600 + 59) / 60) דקות ללבנה הבאה" + (done > 0 ? " · \(done) מתוך \(model.dailyBricks) לבנים היום" : ""))
                    .font(Theme.body(13.5)).foregroundStyle(fg2).padding(.top, 12)
            }
        }
    }
}
