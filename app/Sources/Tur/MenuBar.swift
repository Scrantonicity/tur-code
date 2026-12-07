import AppKit
import Combine
import SwiftUI
import TurCore

/// The status item and its popover.
@MainActor
final class MenuBar: NSObject {
    private let model: AppModel
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private var changes: AnyCancellable?
    private var drawn: MenuBarLabel?
    static weak var current: MenuBar?

    /// Opens the card, as a click on the icon does. Just after a launch the icon's button has no window yet, and a
    /// popover cannot come out of it (the trace said `launch: card shown=false`): it is tried again every quarter of
    /// a second, for about two seconds, and then left. The first run is a window of its own and waits for nothing.
    func open(tries: Int = 8) {
        guard !popover.isShown else { return }
        // The icon's window exists from the start, but sits at the screen's left edge until the menu bar has placed it;
        // a card shown from there does not appear (seen at a real launch: window at x=0, card not shown).
        let placed = (item.button?.window?.frame.minX ?? 0) > 0
        if placed || model.config.lanes.isEmpty {
            toggle()
            Trace.log("card: shown=\(popover.isShown) after \(8 - tries) waits for the icon's place in the menu bar")
            return
        }
        guard tries > 0 else { return Trace.log("card: not opened, the menu-bar icon was not placed in two seconds") }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in self?.open(tries: tries - 1) }
    }

    /// For the probe: closes the card as "להתחיל" does.
    func probeClose() { popover.performClose(nil) }
    var probePopoverShown: Bool { popover.isShown }

    init(model: AppModel) {
        self.model = model
        super.init()
        MenuBar.current = self
        // The snapshot tool runs beside the copy in use: its own item must not sit in the menu bar, where a click on it
        // would open a card of made-up tickets.
        // The icon is tur's only door. macOS remembers a hidden icon per app and per saved name, and a tool run
        // that hid its own icon hid the real one at its next launch. So the tool's icon has its own saved name,
        // and the copy in use always asks for its icon back.
        if ProcessInfo.processInfo.environment["TUR_SNAPSHOT"] != nil {
            item.autosaveName = "tur-tool"
            item.isVisible = false
        } else {
            item.autosaveName = "tur"
            item.isVisible = true
        }
        let host = NSHostingController(rootView: PopoverView { [weak self] in self?.popover.performClose(nil) }.modifier(Accented()).environmentObject(model))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        popover.behavior = .transient
        popover.appearance = NSAppearance(named: .aqua)
        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.imagePosition = .imageOnly
        changes = model.$state.sink { [weak self] state in self?.draw(state.block) }
    }

    /// The label is drawn as a picture, so the lane's colour can fill it. Only when it changes: the state is published every second.
    private func draw(_ block: Block?) {
        let label = MenuBarLabel(block, model)
        guard label != drawn else { return }
        drawn = label
        let renderer = ImageRenderer(content: label)
        renderer.scale = NSScreen.main?.backingScaleFactor ?? 2
        guard let image = renderer.nsImage else { return }
        image.isTemplate = label.template             // words alone follow the menu bar, light or dark
        item.button?.image = image
        item.button?.setAccessibilityLabel([label.text, label.clock].compactMap { $0 }.joined(separator: " "))
    }

    @objc private func toggle() {
        if popover.isShown { return popover.performClose(nil) }
        model.loadConfig()
        model.refreshToday()
        model.pickNextRow()                           // with a plan for today, the card opens on its next row
        model.briefOnOpening()                        // the day's first opening, when the user switched that on
        if model.config.lanes.isEmpty { return model.windows.showFirstRun() }
        guard let button = item.button, button.window != nil else { return }      // no window, nothing to open from: `open` waits for it
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        model.comeForward()
        popover.contentViewController?.view.window?.makeKey()
    }
}

/// tur's item in the menu bar, in its five states: the name between blocks; the lane and the clock on the lane's colour
/// in a block (and past the planned end); an outline on a break; grey when paused.
struct MenuBarLabel: View, Equatable {
    var text = "טור"
    var clock: String?
    var wall: String?                    // the lane's colour, in a block
    var outline = false
    var grey = false

    init(text: String, clock: String? = nil, wall: String? = nil) {
        self.text = text
        self.clock = clock
        self.wall = wall
    }

    @MainActor
    init(_ block: Block?, _ model: AppModel) {
        guard let block else { return }
        switch block.phase {
        case .running:
            text = model.lane(of: block)?.name ?? "טור"
            clock = model.clock(block)
            wall = model.lane(of: block)?.colorHex ?? Lane.swatches[0]
        case .onBreak:
            text = "הפסקה"
            clock = model.clock(block)
            outline = true
        case .paused, .urgent:
            text = model.phaseWord(block) ?? "טור"
            grey = true
        }
    }

    /// No block: the character alone, in its own colours (D71). A silhouette of it read as a blob.
    var idle: Bool { wall == nil && clock == nil && !outline && !grey }
    /// The character is drawn when idle and on a lane's colour. On a break or a pause the label is words only,
    /// drawn as a template so the words follow a light or a dark menu bar; a template would flatten the character.
    private var turi: NSImage? { idle || wall != nil ? TuriView.image("calm") : nil }
    var template: Bool { wall == nil && turi == nil }

    var body: some View {
        let fg = wall.map(Theme.onWall) ?? Theme.ink
        let shape = RoundedRectangle(cornerRadius: 6)
        HStack(spacing: 6) {
            if let turi {
                Image(nsImage: turi).resizable().interpolation(.high).aspectRatio(contentMode: .fit).frame(height: idle ? 19 : 16)
            }
            if !idle || turi == nil { Text(text).font(Theme.body(12.5, bold: true)) }
            if let clock {
                Text(clock).font(.system(size: 12.5, weight: .semibold)).monospacedDigit().environment(\.layoutDirection, .leftToRight)
            }
        }
        .foregroundStyle(fg.opacity(grey ? 0.75 : 1))
        .padding(.horizontal, idle ? 2 : 8)
        .frame(height: 21)
        .background(wall.map { Color(hex: $0) } ?? Theme.ink.opacity(grey ? 0.12 : 0), in: shape)
        .overlay(shape.strokeBorder(fg, lineWidth: outline ? 1.4 : 0))
        .environment(\.layoutDirection, .rightToLeft)
    }
}

struct PopoverView: View {
    @EnvironmentObject var model: AppModel
    let close: () -> Void
    @State private var hovered: String?
    @State var busy: String?             // the run that is out: "plan"
    @State var said: String?             // Turi's one line: nothing to propose, or why it could not
    @State var moreTime = false          // "לשנות זמן או לנעול" is open: the lengths and the lock
    @State var moreDay = false           // the rest is open: the brief's rows, the lane's other tickets, today's calendar
    @State private var ending = false    // "לסיים את הבלוק" is being held

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let block = model.state.block { running(block) } else if model.assistantReady, let plan = model.plan,
               let row = model.planRow, plan.blocks.indices.contains(row) { planned(plan, row) } else { idle }
            nav
        }
        .frame(width: 352)
        .background(Theme.paper)
        .foregroundStyle(Theme.ink)
        .font(Theme.body())
        .environment(\.layoutDirection, .rightToLeft)
        .environment(\.colorScheme, .light)
    }

    private var lane: Lane? { model.config.lanes.first { $0.id == model.laneID } }

    // MARK: Between blocks: one question, a lane, a goal and one button. The rest is one click away (D87)

    private var idle: some View {
        let offer = offer
        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                if model.config.look.turi, offer?.lead != .turi { TuriView(name: turi, height: 40) }      // else Turi is in the offer
                Text("על מה עובדים עכשיו?").font(Theme.headline(38)).lineLimit(1).minimumScaleFactor(0.8)
            }
            if model.today.split {
                Text(Self.splitLine(model.today.leaks)).font(Theme.body(13.5)).foregroundStyle(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, -8)
            }
            LaneTabs(lanes: model.config.lanes, selected: model.laneID) { lane in withAnimation(.snappy(duration: 0.2)) { model.pick(lane) } }
            VStack(alignment: .leading, spacing: 8) {
                TurField(placeholder: "מה רוצים לסיים בבלוק הזה? לא חובה", text: $model.goal, autofocus: true, ring: false) { start() }
                if let offer, model.goal != offer.goal { offerRow(offer) }       // once chosen it is in the field, and its row goes
                if moreDay { rest(offer) }
            }
            if moreTime {
                VStack(alignment: .leading, spacing: 12) {
                    Choices(values: Lane.lengths + [Lane.stopwatch], current: model.minutes, fit: false,
                            label: { $0 == Lane.stopwatch ? "סטופר" : "\($0) דק׳" }, set: { model.minutes = $0 })
                    if let last = model.today.last[model.laneID], last.plannedMinutes > 0, last.focusedSeconds >= 60 {
                        Text("בפעם הקודמת תכננת \(last.plannedMinutes) דקות, ולקח \(last.focusedSeconds / 60)")
                            .font(Theme.body(12.5)).foregroundStyle(Theme.paperInk2).padding(.top, -4)
                    }
                    LockRow(isOn: $model.locked)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Button(action: start) {
                    HStack(spacing: 8) {
                        if model.locked { Image(systemName: "lock").font(.system(size: 14, weight: .medium)) }
                        Text(startTitle)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(TurButton(filled: true))
                .keyboardShortcut(.defaultAction)
                quiet
            }
            if model.remindersDown { Text(Self.remindersLine).font(Theme.body(12.5)).foregroundStyle(Theme.paperInk2) }
        }
        .padding(20)
        .onDisappear {                               // the card opens short every time
            moreTime = false
            moreDay = false
        }
    }

    /// The one thing offered under the goal: Turi's first step when there is a brief, else where the lane stopped,
    /// else the lane's next waiting ticket.
    private struct Offer {
        enum Lead: Equatable { case turi, stop, ticket(Int?) }
        let lead: Lead
        let text: String
        let small: String
        let act: String
        let goal: String
    }

    private var offer: Offer? {
        if model.assistantReady, let brief = model.brief, !brief.firstStep.isEmpty {
            return Offer(lead: .turi, text: brief.firstStep, small: "טורי מציע להתחיל מכאן", act: "לבחור", goal: brief.startTitle ?? brief.firstStep)
        }
        if let stop = lane.flatMap({ model.state.stops?[$0.id] }) {
            return Offer(lead: .stop, text: stop, small: "כאן עצרת בפעם הקודמת", act: "להמשיך", goal: stop)
        }
        return laneTickets.first.map {
            Offer(lead: .ticket(ContextLine.number(in: $0.notes)), text: $0.title, small: "הבא בתור ב\(lane?.name ?? "")", act: "לבחור", goal: $0.title)
        }
    }

    /// The lane's waiting tickets, the ones for today first.
    private var laneTickets: [Reminders.Item] {
        let due = Set(model.dueToday.map(\.id))
        let mine = lane.map { l in model.items.filter { $0.list == l.list } } ?? []
        return mine.filter { due.contains($0.id) } + mine.filter { !due.contains($0.id) }
    }

    private func offerRow(_ offer: Offer) -> some View {
        Button {
            // Turi's step is about a ticket: the ticket becomes the goal, on its own lane.
            if offer.lead == .turi, model.brief?.startTitle != nil { model.startFromBrief() } else { model.goal = offer.goal }
        } label: {
            HStack(spacing: 12) {
                switch offer.lead {
                case .turi: if model.config.look.turi { TuriView(name: turi, height: 30) }
                case .stop: Image(systemName: "play").font(.system(size: 14)).foregroundStyle(Theme.paperInk2).frame(width: 24)
                case .ticket(let number): Stub(number: number)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(offer.text).font(Theme.body(14.5, bold: true)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                    Text(offer.small).font(Theme.body(12.5)).foregroundStyle(Theme.paperInk2)
                }
                Spacer(minLength: 0)
                Text(offer.act).modifier(ActLook())
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(Theme.paper2, in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(offer.act): \(offer.text)")
        .accessibilityHint("להפוך למטרה של הבלוק")
    }

    /// Under the button, in small: the ways to what is not on the card, and the assistant's two runs.
    /// A run that failed says why on a line of its own.
    private var quiet: some View {
        let planning = busy == "plan"
        let assistant = model.assistantReady
        let failed = planning || model.briefing ? nil : said ?? model.briefSaid
        let note = assistant ? failed ?? (model.assistantAtCap && model.nextRow() == nil ? model.capLine : nil) : nil
        return VStack(alignment: .leading, spacing: 0) {
            if let note { Text(note).fixedSize(horizontal: false, vertical: true).padding(.vertical, 4) }
            Flow(spacing: 16, lineSpacing: 0) {
                if !moreTime { link("לשנות זמן או לנעול") { moreTime = true } }
                if !moreDay, let more = moreTitle { link(more) { moreDay = true } }
                if moreTime || moreDay {
                    link("להראות פחות") {
                        moreTime = false
                        moreDay = false
                    }
                }
                if assistant {
                    if planning || model.briefing {
                        Text(planning ? "טורי מתכנן…" : "טורי כותב תקציר…").frame(minHeight: 24)
                    } else if model.nextRow() != nil {
                        link("לחזור לתוכנית של היום") { model.pickNextRow() }
                    } else if !model.assistantAtCap {
                        if model.brief == nil { link("לכתוב לי תקציר") { model.writeBrief() } }
                        link("לתכנן לי את היום") { makePlan(replan: false) }
                    }
                }
            }
        }
        .font(Theme.body(12.5)).foregroundStyle(Theme.paperInk2)
    }

    /// What "more" would open, named by what is there; nil when there is nothing.
    private var moreTitle: String? {
        if model.assistantReady, model.brief != nil { return "מה עוד היום" }
        let waiting = laneTickets.count + (lane.flatMap { model.state.stops?[$0.id] } == nil ? 0 : 1)
        if waiting > 1 { return "עוד מחכים ב\(lane?.name ?? "")" }
        return model.events.isEmpty ? nil : "היום ביומן"
    }

    /// Turi is the day's mirror: split after two leaks, and one clean block brings him back.
    private var turi: String {
        if model.today.split { return "split" }
        return model.today.mood == .party || model.today.bricksToday >= model.dailyBricks ? "party" : "calm"
    }

    private var startTitle: String {
        let name = lane?.name ?? ""
        if model.minutes == Lane.stopwatch { return model.locked ? "להתחיל \(name) עם סטופר, נעול" : "להתחיל \(name) עם סטופר" }
        return model.locked ? "להתחיל \(model.minutes) דקות נעולות של \(name)" : "להתחיל \(model.minutes) דקות של \(name)"
    }

    /// Under a split Turi: what happened today, and what brings him back.
    static func splitLine(_ leaks: Int) -> String {
        "היום יצאת מבלוקים \(leaks) פעמים. בלוק אחד שלם, בלי לצאת, מחזיר את טורי לעצמו"
    }

    private static let remindersLine = "אין גישה ל-Reminders כרגע. פתקים חדשים נשמרים במק, ויעברו לשם לבד"

    // MARK: The assistant on the card: a plan for the day, on a click

    private func link(_ title: String, icon: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let icon { Image(systemName: icon).font(.system(size: 11, weight: .medium)) }
                Text(title)
            }
            .font(Theme.medium(12.5)).foregroundStyle(Theme.ink).lineLimit(1).frame(minHeight: 24).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func makePlan(replan: Bool) {
        guard busy == nil else { return }
        busy = "plan"
        said = nil
        Task {
            do {
                if try await !model.makePlan(replan: replan) { said = AppModel.nothingLine }
            } catch {
                said = model.line(for: error)
            }
            busy = nil
        }
    }

    /// With a plan: the headline says who is next, the plan is rows with the next one marked, and one button starts it.
    /// A click on another row picks it, and the headline and the button follow.
    private func planned(_ plan: DayPlan, _ row: Int) -> some View {
        let done = model.planDone
        return VStack(alignment: .leading, spacing: 16) {
            Text("הבא בתוכנית: \(plan.blocks[row].lane)").font(Theme.headline(38)).lineLimit(1).minimumScaleFactor(0.7)
            turiSays(plan)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("התוכנית להיום").font(Theme.medium(12.5)).foregroundStyle(Theme.paperInk2)
                    Spacer(minLength: 0)
                    if busy == "plan" {
                        Text("טורי מתכנן…").font(Theme.medium(12.5)).foregroundStyle(Theme.paperInk2)
                    } else if model.assistantAtCap {
                        Text(model.capLine).font(Theme.body(12.5)).foregroundStyle(Theme.paperInk2).lineLimit(1).minimumScaleFactor(0.8)
                    } else {
                        link("לתכנן מחדש את שאר היום", icon: "arrow.counterclockwise") { makePlan(replan: true) }
                    }
                }
                .padding(.bottom, 6)
                ForEach(planLines(plan)) { line in planLine(line, picked: row, done: done) }
                if !plan.note.isEmpty {
                    Text(plan.note).font(Theme.body(13)).foregroundStyle(Theme.paperInk2).fixedSize(horizontal: false, vertical: true).padding(.top, 6)
                }
                if let said { Text(said).font(Theme.body(13)).fixedSize(horizontal: false, vertical: true).padding(.top, 6) }
            }
            VStack(spacing: 8) {
                Button(action: start) {
                    Text(startTitle).frame(maxWidth: .infinity)
                }
                .buttonStyle(TurButton(filled: true))
                .keyboardShortcut(.defaultAction)
                // The one way to a block that is not in the plan: the card's own question comes back.
                Button { model.leavePlan() } label: { Text("לעבוד על משהו אחר").frame(maxWidth: .infinity, minHeight: 28).contentShape(Rectangle()) }
                    .buttonStyle(.plain).font(Theme.medium(13)).foregroundStyle(Theme.ink2)
            }
            if model.remindersDown { Text(Self.remindersLine).font(Theme.body(12.5)).foregroundStyle(Theme.paperInk2) }
        }
        .padding(20)
    }

    /// Turi's card over the plan: the day's brief when there is one, as a few rows of a quiet label and one short fact;
    /// under them the first step, which is what the eye should land on; and one line about the day's leaks.
    @ViewBuilder
    private func turiSays(_ plan: DayPlan) -> some View {
        let brief = model.brief
        let step = [brief?.firstStep, plan.firstStep].compactMap { $0 }.first { !$0.isEmpty }
        let leaks = model.today.leaks
        if brief != nil || step != nil || leaks > 0 {
            TuriPanel(title: "טורי", small: brief == nil ? nil : "תקציר להיום", turi: model.config.look.turi) {
                if let rows = brief?.rows { briefRows(rows) }
                if let step {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("הצעד הראשון").font(Theme.body(12.5)).foregroundStyle(Theme.paperInk2)
                        Text(step).font(Theme.body(15, bold: true)).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.top, brief == nil ? 0 : 6)
                }
                if leaks > 0 {
                    Text(model.today.split ? Self.splitLine(leaks) : (leaks == 1 ? "היום יצאת מבלוק פעם אחת" : "היום יצאת מבלוקים \(leaks) פעמים"))
                        .font(Theme.body(13)).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func briefRows(_ rows: [BriefRow]) -> some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 6) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                GridRow {
                    Text(row.label).font(Theme.body(12.5)).foregroundStyle(Theme.paperInk2).lineLimit(1).fixedSize()
                    Text(row.text).font(Theme.body(14)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// A row of the plan card: a block of the plan, or one of today's events between them.
    private struct PlanLine: Identifiable {
        let id: String
        let time: String                 // HH:mm
        var row: Int?
        var block: PlannedBlock?
        var event: String?
    }

    private func planLines(_ plan: DayPlan) -> [PlanLine] {
        let dayStart = Calendar.current.startOfDay(for: Date())
        let blocks = plan.blocks.enumerated().map { PlanLine(id: "block \($0.offset)", time: $0.element.start, row: $0.offset, block: $0.element) }
        let events = model.events.map { PlanLine(id: "event " + $0.id, time: String(AppModel.stamp(max($0.start, dayStart)).suffix(5)), event: $0.title) }
        return (blocks + events).sorted { ($0.time, $0.id) < ($1.time, $1.id) }
    }

    @ViewBuilder
    private func planLine(_ line: PlanLine, picked: Int, done: Set<Int>) -> some View {
        let isDone = line.row.map(done.contains) ?? false, on = line.row == picked
        let dot = line.block.flatMap { block in model.config.lanes.first { $0.name == block.lane } }?.colorHex
        let shape = RoundedRectangle(cornerRadius: 8)
        let label = HStack(spacing: 8) {
            Text(line.time).font(.system(size: 12.5, weight: .medium)).monospacedDigit().foregroundStyle(Theme.paperInk2)
                .environment(\.layoutDirection, .leftToRight).frame(width: 40, alignment: .leading)
            if line.block == nil {
                Image(systemName: "calendar").font(.system(size: 13)).foregroundStyle(Theme.paperInk2).frame(width: 16, height: 16)
            } else {
                Tick(on: isDone).scaleEffect(0.8).frame(width: 16, height: 16)
            }
            if let dot { Circle().fill(Color(hex: dot)).frame(width: 8, height: 8) }
            Text(line.block?.goal ?? line.event ?? "").lineLimit(1).strikethrough(isDone)
                .foregroundStyle(isDone || line.block == nil ? Theme.paperInk2 : Theme.ink)
            Spacer(minLength: 4)
            Text(line.block.map { "\($0.minutes) דק׳" } ?? "ביומן").font(Theme.body(12)).foregroundStyle(Theme.paperInk2).fixedSize()
        }
        .font(on ? Theme.body(13.5, bold: true) : Theme.body(13.5))
        .padding(.horizontal, 8)
        .frame(minHeight: 36)
        .background(on ? Theme.paper2 : .clear, in: shape)
        .overlay(shape.strokeBorder(Theme.ink, lineWidth: on ? 1.6 : 0))
        .contentShape(Rectangle())
        if let row = line.row, !isDone {
            Button { model.pick(row: row) } label: { label }.buttonStyle(.plain).padding(.horizontal, -8)
                .accessibilityAddTraits(on ? .isSelected : [])
        } else {
            label.padding(.horizontal, -8)
        }
    }

    /// One click away ("מה עוד היום", "עוד מחכים"): the brief's rows, then what else can become this block's goal with
    /// one click (where the lane stopped and its next tickets, three rows at most, without the one already offered),
    /// and today's calendar, when the user switched it on in the settings.
    @ViewBuilder
    private func rest(_ offer: Offer?) -> some View {
        if model.assistantReady, let rows = model.brief?.rows { briefRows(rows).padding(.top, 8) }
        let stop = offer?.lead == .stop ? nil : lane.flatMap { model.state.stops?[$0.id] }
        let offered = if case .ticket = offer?.lead { 1 } else { 0 }
        let tickets = laneTickets.dropFirst(offered).prefix(stop == nil ? 3 : 2)
        if stop != nil || !tickets.isEmpty {
            SectionLabel("מחכים ב\(lane?.name ?? ""). לחיצה בוחרת מטרה לבלוק").padding(.top, 8)
            if let stop {
                pickRow("stop", "בפעם הקודמת עצרת ב: \(stop)", goal: stop) { Image(systemName: "play").font(.system(size: 13)).foregroundStyle(Theme.paperInk2) }
            }
            ForEach(Array(tickets), id: \.id) { item in
                pickRow(item.id, item.title, goal: item.title) { Stub(number: ContextLine.number(in: item.notes)) }
            }
        }
        if !model.events.isEmpty {
            SectionLabel("היום ביומן").padding(.top, 8)
            ForEach(model.events.prefix(3)) { event in
                pickRow(event.id, event.title, goal: event.title, also: {
                    let length = Int(event.end.timeIntervalSince(max(event.start, Date())) / 60)
                    model.minutes = Lane.lengths.min { abs($0 - length) < abs($1 - length) } ?? 25
                }) {
                    Text(event.start.formatted(date: .omitted, time: .shortened)).font(.system(size: 11.5, weight: .medium)).monospacedDigit()
                        .foregroundStyle(Theme.paperInk2).environment(\.layoutDirection, .leftToRight)
                }
            }
        }
    }

    private func pickRow<Lead: View>(_ id: String, _ text: String, goal: String, also: @escaping () -> Void = {},
                                     @ViewBuilder lead: () -> Lead) -> some View {
        Button {
            also()
            model.goal = goal
        } label: {
            HStack(spacing: 12) {
                lead().frame(width: 36, alignment: .leading)
                Text(text).font(Theme.medium(14.5)).lineLimit(1)
                Spacer(minLength: 0)
                if hovered == id { Text("להפוך למטרה").modifier(ActLook()) }
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 36)
            .background(hovered == id ? Theme.paper2 : .clear, in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, -12)
        .onHover { over in hovered = over ? id : (hovered == id ? nil : hovered) }
        .accessibilityHint("להפוך למטרה של הבלוק")
    }

    private func start() {
        if model.config.look.sounds { NSSound(named: "Tink")?.play() }
        model.startBlock()
        close()
    }

    // MARK: In a block: the counter on the lane's colour, and on paper what took a number and the ways out

    @ViewBuilder
    private func running(_ block: Block) -> some View {
        let lane = model.lane(of: block)
        let hex = lane?.colorHex ?? Lane.swatches[0]
        let fg = Theme.onWall(hex), fg2 = Theme.onWall2(hex)
        let done = block.focusedSeconds / 600
        // A pause is not a way through: it ends by itself, and the card says when. Under an open receipt it waits.
        let pauseEnds = model.receipt == nil ? block.pauseEndsIn(now: Date()) : nil
        let endWait = model.hold(.endEarly) ?? 0
        let onBreak = if case .onBreak = block.phase { true } else { false }
        let running = block.phase == .running
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(block.phase == .paused ? "הבלוק של \(lane?.name ?? "") מושהה" : onBreak ? "הפסקה מ\(lane?.name ?? "")" : "עכשיו התור של \(lane?.name ?? "")")
                        .font(Theme.headline(38)).fixedSize(horizontal: false, vertical: true)
                    if !running, !onBreak, block.phase != .paused, let word = model.phaseWord(block) { Text(word).font(Theme.body(14.5, bold: true)) }
                    if block.locked { Label("בלוק נעול", systemImage: "lock.fill").labelStyle(IconFirst(gap: 6)).font(Theme.medium(13)).foregroundStyle(fg2) }
                    if !block.goal.isEmpty {
                        (Text("המטרה: ").foregroundColor(fg2) + Text(block.goal).font(Theme.body(14.5, bold: true))).font(Theme.body(14.5)).lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
                if model.config.look.turi { TuriView(name: "lift", height: 58) }
            }
            Board(text: model.clock(block), size: 64, dim: block.phase == .paused)
            if onBreak {
                Text("השעון סופר את ההפסקה. כשהיא נגמרת, האפליקציות שסימנת נחסמות שוב.").font(Theme.body(13)).foregroundStyle(fg2)
                    .fixedSize(horizontal: false, vertical: true)
            } else { HStack {
                if let pauseEnds {
                    HStack(spacing: 4) {                                // the time on its own, so the line's direction does not turn it around
                        Text("ההשהיה נגמרת בעוד")
                        Text("\(pauseEnds / 60):\(String(format: "%02d", pauseEnds % 60))").monospacedDigit().environment(\.layoutDirection, .leftToRight)
                    }
                    .font(Theme.body(13, bold: true))
                } else {
                    Text("עוד \((600 - block.focusedSeconds % 600 + 59) / 60) דקות ללבנה הבאה").font(Theme.body(13)).foregroundStyle(fg2)
                }
                Spacer(minLength: 8)
                Bricks(done: done, hollow: model.blockLeaked ? done : 0, part: Double(block.focusedSeconds % 600) / 600,
                       empty: block.plannedMinutes / 10 - done - 1, color: fg2)
            } }
            if done > 0, model.unseen(.brick) { Explain(Seen.brick.line, on: fg) }
        }
        .foregroundStyle(fg)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(hex: hex))

        VStack(alignment: .leading, spacing: 16) {
            if !model.state.tickets.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    SectionLabel("פתקים שנשמרו בבלוק הזה").padding(.bottom, 4)
                    ForEach(model.state.tickets.suffix(3).reversed()) { ticket in
                        HStack(alignment: .top, spacing: 12) {
                            Stub(number: ticket.number).frame(width: 36, alignment: .leading)
                            Text(ticket.text).font(Theme.medium(14.5)).lineLimit(2)
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 6)
                    }
                }
            }
            VStack(spacing: 8) {
                // One button to a row: each says in full what it does.
                VStack(spacing: 8) {
                    Group {
                        if case .urgent = block.phase {
                            Button { model.endUrgent() } label: { Text("לחזור לבלוק").frame(maxWidth: .infinity) }
                        } else if onBreak {
                            Button { model.endBreak() } label: { Text("לסיים את ההפסקה ולחזור לבלוק").frame(maxWidth: .infinity) }
                        } else if model.config.exits.pause {
                            Button { model.togglePause() } label: {
                                Label(running ? "לעצור את השעון" : "להמשיך את הבלוק", systemImage: running ? "pause" : "play")
                                    .labelStyle(IconFirst()).frame(maxWidth: .infinity)
                            }
                        }
                    }
                    .buttonStyle(TurButton(filled: !running, quiet: running))
                    // A break is offered only while the block runs: not in the middle of a break, a pause or an urgent exit.
                    // And never in a locked block: a break opens the listed apps.
                    if running, block.offersBreak {
                        HoldButton(title: "הפסקה של \(model.config.exits.breakMinutes) דק׳", seconds: model.config.exits.holdSeconds, onPaper: true) { model.startBreak() }
                    }
                }
                if endWait > 0 {
                    HoldButton(title: "לסיים את הבלוק", seconds: endWait, onPaper: true, outlined: true,
                               onPressing: { ending = $0 }) {
                        close()
                        model.askToEnd()
                    }
                    if ending, let line = model.stakes(.endEarly).first {
                        Text(line).font(Theme.body(12.5, bold: true)).frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else {
                    Button {
                        close()
                        model.askToEnd()
                    } label: { Text("לסיים את הבלוק").frame(maxWidth: .infinity) }
                        .buttonStyle(TurButton())
                }
                if model.unseen(.hold), endWait > 0 || (running && model.config.exits.holdSeconds > 0) { Explain(Seen.hold.line) }
            }
        }
        .padding(20)
    }

    // MARK: The card's footer: only the places that exist

    private var nav: some View {
        HStack(spacing: 0) {
            navItem("מחכים", "list.bullet", count: model.items.count) {
                close()
                model.windows.showQueue()
            }
            navItem("השבוע", "rectangle.split.3x1") {
                close()
                model.windows.showWeek()
            }
            navItem("הערות", "doc.text") {
                close()
                model.windows.showNotes()
            }
            navItem("הגדרות", "slider.vertical.3") {
                close()
                model.windows.showSettings()
            }
            navItem("לצאת מטור", "rectangle.portrait.and.arrow.right") { NSApp.terminate(nil) }
        }
        .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 12)
        .overlay(alignment: .top) { Rectangle().fill(Theme.paperLine).frame(height: 1) }
    }

    private func navItem(_ title: String, _ icon: String, count: Int = 0, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 15))
                HStack(spacing: 4) {
                    Text(title)
                    if count > 0 { Text("\(count)").foregroundStyle(Theme.paperInk2) }
                }
                .font(Theme.medium(11.5))
            }
            .foregroundStyle(Theme.ink2)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
