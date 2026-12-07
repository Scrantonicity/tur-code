import SwiftUI
import TurCore

/// The tickets and the day as one request sees them. `items[i]` is the ticket whose index is `i`. A reply is checked
/// against `input` and applied to `items`: the lists themselves may have changed while the model was answering.
struct AssistantSnapshot {
    let input: AssistantInput
    let items: [Reminders.Item]
}

extension Reminders.Item {
    /// The notes without tur's own line, which names the app the ticket was written on the way to.
    var why: String {
        let turLine = ContextLine.line(in: notes)
        return (notes ?? "").components(separatedBy: "\n").filter { !$0.isEmpty && $0 != turLine }.joined(separator: " ")
    }
}

/// One row of "טורי מציע" over the inbox: a ticket, and what would change in it. Nothing changes until it is approved.
struct SortProposal: Identifiable {
    let item: Reminders.Item
    var lane: Lane?
    var due: String?                  // today, tomorrow or week
    var title: String?
    var on = true
    var id: String { item.id }
}

extension AppModel {
    /// "לסדר את התיבה": one run. What comes back is checked against what was sent, and only shown.
    func proposeSort() async throws -> [SortProposal] {
        let snapshot = assistantSnapshot()
        let data = try await ask(Prompts.sort(snapshot.input))
        return proposals(AssistantCheck.sort(data, input: snapshot.input), in: snapshot)
    }

    /// Checked changes as rows to tick, from the button's sort or from a request typed to Turi. A change that would
    /// leave the ticket as it is (its own lane, its own title) is no row.
    func proposals(_ changes: [SortItem], in snapshot: AssistantSnapshot) -> [SortProposal] {
        changes.compactMap { kept in
            guard snapshot.items.indices.contains(kept.index) else { return nil }
            let item = snapshot.items[kept.index]
            let lane = kept.lane.flatMap { name in config.lanes.first { $0.name == name && $0.list != item.list } }
            let title = kept.title == item.title ? nil : kept.title
            guard lane != nil || kept.due != nil || title != nil else { return nil }
            return SortProposal(item: item, lane: lane, due: kept.due, title: title)
        }
    }

    /// "לאשר את המסומנים": the ticked rows, on the tickets that are still there.
    func apply(_ proposals: [SortProposal]) {
        for proposal in proposals where proposal.on {
            guard let item = items.first(where: { $0.id == proposal.item.id }) else { continue }
            if let title = proposal.title { rename(item, to: title) }
            if let day = DueWord.date(proposal.due, from: Date(), calendar: .current) { setDue(item, day: day) }
            if let lane = proposal.lane { move(item, to: lane.list) }
        }
    }
}

// MARK: The plan of the day

extension AppModel {
    static let nothingLine = "לטורי אין מה להציע כאן"

    /// Today's plan. A plan of another day is not shown.
    var plan: DayPlan? { state.plan?.kept(on: Self.day(Date())) }
    var planDone: Set<Int> { Set(state.planDone ?? []) }

    /// "לתכנן לי את היום" and "הבוקר ברח. לתכנן מחדש": one run. The plan is kept for the day and shown on the start card;
    /// it starts nothing and changes no ticket. Only after the user switched on `remindOnPhone`, a ticket a block points
    /// at is due at the block's start (`remindPlanned`). False when nothing that came back could be kept.
    func makePlan(replan: Bool, now: Date = Date()) async throws -> Bool {
        let snapshot = assistantSnapshot(now: now)
        let data = try await ask(Prompts.plan(snapshot.input, replan: replan))
        guard let plan = AssistantCheck.plan(data, input: snapshot.input) else { return false }
        state.plan = plan
        state.planDone = nil
        saveState()
        remindPlanned(plan.blocks.compactMap { block in
            guard let index = block.ticket, snapshot.items.indices.contains(index), let minutes = AssistantCheck.minutes(block.start),
                  let start = Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: now) else { return nil }
            return (id: snapshot.items[index].id, at: start, due: snapshot.items[index].due)
        }, now: now)
        goal = ""
        pickNextRow(now: now)
        return true
    }

    /// "לתת לפתקים של התוכנית שעה ב-Reminders": off until the user switches it on. Nothing a plan returns changes a
    /// ticket without a click (assistant-spec section 3, rule 1); switching this row on is that click, given once.
    var remindOnPhone: Bool { state.remindOnPhone == true }

    /// The plan reaches the iPhone through Reminders: each ticket a planned block points at is due at the block's
    /// start, with an alarm, and Reminders notifies on every device. A replan moves the time; a ticket whose block
    /// left the plan, and every ticket when the setting is off or the plan was of another day, gets back the day or the
    /// time it had. Only the alarm the plan itself made is ever taken off a reminder.
    func remindPlanned(_ wanted: [(id: String, at: Date, due: Date?)], now: Date = Date()) {
        let changes = PlanAlarms.changes(held: state.planAlarms ?? [], wanted: remindOnPhone ? wanted : [], now: now)
        state.planAlarms = changes.held.isEmpty ? nil : changes.held
        saveState()
        guard !changes.calls.isEmpty else { return }
        if dryRun { return alarmCalls += changes.calls }      // the developer tools never reach Reminders
        for case .set(let id, let at, _) in changes.calls { if let index = items.firstIndex(where: { $0.id == id }) { items[index].due = at } }
        enqueue { [self] in
            // The tickets as Reminders has them now. `items` is what the last sync left, and at launch, when a plan of
            // another day is dropped, there has been none yet.
            let open = changes.calls.contains { if case .clear = $0 { true } else { false } } ? await reminders.open(in: turLists) : []
            for call in changes.calls {
                switch call {
                case .set(let id, let at, let was): try? reminders.setAlarm(id: id, at: at, was: was)
                case .clear(let id, let before, let was):
                    // Only a ticket that is still open and still due when the plan said. One the user has moved or
                    // crossed off since is left as it is.
                    guard PlanAlarms.same(open.first(where: { $0.id == id })?.due, was) else { continue }
                    // A day alone (midnight) comes back as a day; a time, as it was made, with its alarm.
                    let dayOnly = before.map { Calendar.current.startOfDay(for: $0) == $0 } ?? true
                    try? reminders.setAlarm(id: id, at: dayOnly ? nil : before, was: was)
                    if dayOnly, let before { try? reminders.setDue(id: id, day: before) }
                }
            }
            sync()
        }
    }

    /// The plan's next row: not done, not over, and on a lane that still exists.
    func nextRow(now: Date = Date()) -> Int? {
        guard let plan else { return nil }
        let gone = plan.blocks.indices.filter { i in !config.lanes.contains { $0.name == plan.blocks[i].lane } }
        return plan.next(done: planDone.union(gone), clock: String(Self.stamp(now).suffix(5)))
    }

    /// A row of the plan becomes what the card will start: its lane, its length and its goal.
    func pick(row: Int) {
        guard let block = plan.flatMap({ $0.blocks.indices.contains(row) ? $0.blocks[row] : nil }),
              let lane = config.lanes.first(where: { $0.name == block.lane }) else { return }
        planRow = row
        laneID = lane.id
        minutes = block.minutes
        goal = block.goal
    }

    /// When the card opens: the next row is picked by itself. A goal the user chose elsewhere is left alone,
    /// and a plan of another day is thrown away, with the times it gave its tickets.
    func pickNextRow(now: Date = Date()) {
        if state.plan != nil, plan == nil {
            state.plan = nil
            state.planDone = nil
            remindPlanned([], now: now)                // each ticket gets back what it had; this saves the state
        }
        let own = planRow.flatMap { row in plan.map { $0.blocks.indices.contains(row) && $0.blocks[row].goal == goal } } ?? false
        guard assistantReady, state.block == nil, goal.isEmpty || own else { return planRow = nil }
        if let next = nextRow(now: now) { return pick(row: next) }
        if own { goal = "" }
        planRow = nil
    }

    /// "משהו אחר": the card goes back to its own question. The plan stays.
    func leavePlan() {
        planRow = nil
        goal = ""
        if let lane = config.lanes.first(where: { $0.id == laneID }) { pick(lane) }     // the lane's own length, not the row's
    }

    /// A block ended: its row in the plan, found by lane and goal, is done, and the card moves to the next one.
    func planEnded(_ summary: BlockSummary) {
        guard let plan, let lane = config.lanes.first(where: { $0.id == summary.laneID }),
              let row = plan.row(lane: lane.name, goal: summary.goal, done: planDone) else { return }
        state.planDone = (state.planDone ?? []) + [row]
        planRow = nil
    }
}

// MARK: The brief, and a question

/// The day's brief as it is kept: Turi's rows, the first step, and the ticket to start from as it was when the brief was written.
struct SavedBrief: Codable, Equatable {
    var day: String                   // yyyy-MM-dd
    var lines: [String]               // the rows as plain lines: what a state.json held before the brief had rows, still written beside them
    var rows: [BriefRow]? = nil       // nil in a brief that was saved before the brief had rows: it is not shown
    var firstStep: String
    var startTitle: String?
    var startList: String?
}

/// What Turi answered: a sentence or two, the tickets it is about in the order it means, and, when what was typed
/// asked for something to be done to the tickets, the proposals to tick. Nothing changes until they are approved.
struct TuriAnswer {
    var text: String
    var ids: [String]
    var ordered = false               // the question was about what comes first: the rows are numbered
    var proposals: [SortProposal] = []
}

extension AppModel {
    /// Today's brief. A brief of another day is not shown, and neither is one saved as a paragraph, before the brief had rows.
    var brief: SavedBrief? { state.brief.flatMap { $0.day == Self.day(Date()) && $0.rows?.isEmpty == false ? $0 : nil } }

    /// "מה היום?": one run. The brief is kept for the day and shown on the start card. False when nothing could be kept.
    func makeBrief() async throws -> Bool {
        let snapshot = assistantSnapshot()
        let data = try await ask(Prompts.brief(snapshot.input))
        guard let brief = AssistantCheck.brief(data, input: snapshot.input) else { return false }
        let start = brief.first.flatMap { snapshot.items.indices.contains($0) ? snapshot.items[$0] : nil }
        state.brief = SavedBrief(day: Self.day(Date()), lines: brief.rows.map { $0.label + ": " + $0.text }, rows: brief.rows,
                                 firstStep: brief.firstStep, startTitle: start?.title, startList: start?.list)
        saveState()
        return true
    }

    /// The button's run and the morning's: one at a time, and what went wrong is said on the card.
    func writeBrief() {
        guard !briefing else { return }
        briefing = true
        briefSaid = nil
        Task {
            do {
                if try await !makeBrief() { briefSaid = Self.nothingLine }
            } catch {
                briefSaid = line(for: error)
            }
            briefing = false
        }
    }

    /// The start card opens. On the day's first opening, when the user switched it on, the brief is written:
    /// the one run nobody clicked for. Never from the developer tools, which hold the user's own tickets.
    func briefOnOpening() {
        let day = Self.day(Date())
        guard !dryRun, assistantReady, state.block == nil, brief == nil,
              Brief.runsOnOpening(switchedOn: state.briefOnOpen, lastRun: state.briefRan, day: day) else { return }
        state.briefRan = day
        saveState()
        writeBrief()
    }

    /// "להתחיל מזה": the brief's ticket becomes the goal, on its own lane when it is in one. Nothing starts.
    func startFromBrief() {
        guard let title = brief?.startTitle else { return }
        if let lane = config.lanes.first(where: { $0.list == brief?.startList }) { pick(lane) }
        planRow = nil
        goal = title
    }

    /// What was typed to Turi in plain words, in one run: a question is answered from the tickets and today's events
    /// only; a request to sort, file or give days comes back as the proposals the sort button gives.
    func askTuri(_ question: String) async throws -> TuriAnswer? {
        let snapshot = assistantSnapshot()
        let data = try await ask(Prompts.ask(snapshot.input, question))
        guard let answer = AssistantCheck.answer(data, input: snapshot.input) else { return nil }
        let rows = proposals(answer.changes, in: snapshot)
        guard !answer.text.isEmpty || !rows.isEmpty else { return nil }
        return TuriAnswer(text: answer.text, ids: answer.tickets.compactMap { snapshot.items.indices.contains($0) ? snapshot.items[$0].id : nil },
                          ordered: answer.ordered, proposals: rows)
    }
}

// MARK: A long note

extension AppModel {
    /// "לבקש מטורי כותרת, תגיות ותיקייה": one run on the note's own text, with the folders and the tags there already are.
    /// What comes back is checked and only shown.
    func proposeNote(_ text: String, folders: [String], tags: [String]) async throws -> NoteProposal? {
        AssistantCheck.note(try await ask(Prompts.note(text, folders: folders, tags: tags)))
    }
}

// MARK: A long dump becomes tickets

/// One row of "טורי מציע" under a long dump: a ticket that would be taken, with its lane and its day when they were clear.
struct SplitProposal: Identifiable {
    let id: Int
    var title: String
    var lane: Lane?
    var due: String?                  // today, tomorrow or week
    var on = true
}

extension AppModel {
    /// "לפרק לפתקים": one run. What comes back is checked and only shown.
    func proposeSplit(_ text: String) async throws -> [SplitProposal] {
        let lanes = config.lanes.map(\.name)
        let data = try await ask(Prompts.split(text, lanes: lanes))
        return AssistantCheck.split(data, lanes: lanes).enumerated().map { offset, ticket in
            SplitProposal(id: offset, title: ticket.title, lane: ticket.lane.flatMap { name in config.lanes.first { $0.name == name } }, due: ticket.due)
        }
    }

    /// "לשמור N פתקים": each ticked row is taken as a ticket of its own, in its lane's list, for its day.
    /// The numbers they got, in order; it stops at the first that could be kept nowhere.
    func capture(split proposals: [SplitProposal]) -> [Int] {
        var numbers: [Int] = []
        for proposal in proposals where proposal.on {
            guard case .number(let number) = capture(proposal.title, source: .hotkey, to: proposal.lane.map { .lane(id: $0.id) },
                                                     due: DueWord.date(proposal.due, from: Date(), calendar: .current)) else { break }
            numbers.append(number)
        }
        return numbers
    }
}

extension AppModel {
    /// Said before the first use, and kept in the settings afterwards (assistant-spec section 6).
    static let consentText = "טורי משתמש ב-Claude שמותקן במק, על המנוי שלך. כשמבקשים ממנו משהו, כותרות הפתקים וההערות שלהם, שמות התחומים וכותרות האירועים של היום נשלחים ל-Anthropic בחשבון שלך, וגם שאלה ששואלים אותו, טקסט שמבקשים ממנו לפרק, פתק ארוך שמבקשים לו הצעה, עם שמות התיקיות והתגיות, והשורה של 'איפה עצרת'. שום דבר לא נשלח אלינו. הוא לא רץ לבד, רק כשלוחצים."
    static let needsClaudeLine = "כדי שטורי יעבוד, Claude Code צריך להיות מותקן במק ומחובר לחשבון"
    static let maxEvents = 30, maxText = 200

    /// A model or a cap that state.json holds and tur does not offer is read as the usual one.
    var assistantModel: String { RunBudget.model(state.assistantModel) }
    var assistantCap: Int { RunBudget.cap(state.assistantCap) }
    var assistantRunsToday: Int { state.assistantRuns?[Self.day(Date())] ?? 0 }

    /// Only `ask` runs it: nothing reaches a model past the switch, the cap and the count.
    private var engine: (any AssistantEngine)? { fakeEngine ?? claudePath.map { ClaudeCLI(path: $0, model: assistantModel) } }

    /// The Claude Code program is on this Mac.
    var assistantInstalled: Bool { fakeEngine != nil || claudePath != nil }

    /// The assistant's buttons exist only when this is true: the program is on the Mac and the user switched the assistant on.
    var assistantReady: Bool { assistantInstalled && state.assistantOn == true }

    /// The day's runs are used up: a button says so and does nothing.
    var assistantAtCap: Bool { !RunBudget.allowed(runs: state.assistantRuns ?? [:], day: Self.day(Date()), cap: assistantCap - assistantOut) }
    var capLine: String { line(for: EngineError.overDailyLimit) }

    /// One run, on a click. Every run that got as far as the model is counted, answered or not; one that is still out
    /// counts against the cap as well, so two clicks cannot pass it together. Check the answer against the input the
    /// request was made from. The trace gets the action, the time it took and the outcome, and never any content.
    func ask(_ request: AssistantRequest) async throws -> Data {
        guard let engine else { throw EngineError.notInstalled }
        guard state.assistantOn == true else { throw EngineError.switchedOff }
        guard !assistantAtCap else { throw EngineError.overDailyLimit }
        assistantOut += 1
        defer { assistantOut -= 1 }
        let started = Date()
        func ended(_ outcome: String, counted: Bool) {
            if counted {
                state.assistantRuns = RunBudget.counting(state.assistantRuns ?? [:], day: Self.day(Date()))
                saveState()
            }
            Trace.log("assistant: \(request.action) \(String(format: "%.1f", Date().timeIntervalSince(started)))s \(outcome)")
        }
        do {
            let data = try await engine.run(request)
            ended("answered", counted: true)
            return data
        } catch {
            let failure = error as? EngineError
            ended(failure?.word ?? "failed", counted: failure?.reachedModel ?? true)
            throw error
        }
    }

    /// A failure in words, for the place where the button was pressed.
    func line(for error: Error) -> String {
        switch error as? EngineError {
        case .notInstalled: "טורי צריך את Claude Code, והוא לא מותקן במק"
        case .notSignedIn: "Claude Code לא מחובר לחשבון. פותחים את Terminal, כותבים claude ומתחברים"
        case .timedOut: "Claude לא ענה בזמן. אפשר לנסות שוב"
        case .overDailyLimit: "נגמרו \(assistantCap) הבקשות לטורי להיום. מחר אפשר שוב"
        case .switchedOff: "טורי כבוי. מפעילים אותו בהגדרות, בחלק \"טורי, העוזר\""
        case .noFolder: "טור לא הצליח ליצור תיקייה זמנית במק. אפשר לנסות שוב"
        case .failed, nil: "הבקשה ל-Claude נכשלה. אפשר לנסות שוב"
        }
    }

    /// What a request may hold: the open tickets in tur's lists, today's timed events, the lanes and the day's numbers.
    /// Only the first 80 tickets reach the model (`Prompts.cut`), so the inbox comes first, then what is due, then the rest,
    /// oldest first in each. All-day events never get here (`Reminders.eventsToday`).
    func assistantSnapshot(now: Date = Date()) -> AssistantSnapshot {
        let calendar = Calendar.current
        let dayStart = calendar.startOfDay(for: now)
        let due = Set(dueToday.map(\.id))
        let inbox = config.capture.inboxList
        func rank(_ item: Reminders.Item) -> Int { item.list == inbox ? 0 : (due.contains(item.id) ? 1 : 2) }
        let ordered = items.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
        let tickets = ordered.enumerated().map { index, item in
            AssistantTicket(index: index, title: item.title, why: item.why,
                            list: config.lanes.first { $0.list == item.list }?.name ?? item.list,     // a lane is called by its name
                            due: item.due.map { String(Self.stamp($0).prefix(10)) },
                            ageDays: max(0, calendar.dateComponents([.day], from: calendar.startOfDay(for: item.created ?? now), to: dayStart).day ?? 0))
        }
        // An event that began yesterday starts today at 00:00, and one that goes on after today ends at 24:00.
        let events = self.events.prefix(Self.maxEvents).map {
            AssistantEvent(title: String($0.title.prefix(Self.maxText)), start: $0.start, end: $0.end, day: now, calendar: calendar)
        }
        var stops: [String: String] = [:]
        for lane in config.lanes { stops[lane.name] = state.stops?[lane.id].map { String($0.prefix(Self.maxText)) } }    // cut like every other text
        return AssistantSnapshot(input: AssistantInput(now: Self.stamp(now), lanes: config.lanes.map(\.name), inboxList: inbox, tickets: tickets,
                                                       events: Array(events), bricksToday: today.bricksToday, dailyBricks: dailyBricks, stops: stops),
                                 items: ordered)
    }

    /// `yyyy-MM-dd HH:mm` on the Mac's clock, in the Gregorian calendar whatever the Mac's own calendar is.
    static func stamp(_ date: Date) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return String(format: "%04d-%02d-%02d %02d:%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0, c.hour ?? 0, c.minute ?? 0)
    }

    static func day(_ date: Date) -> String { String(stamp(date).prefix(10)) }
}

/// The settings' part for the assistant: one switch, and under it only what has to be decided. What is sent, and to
/// whom, is always on the page. Without the program on the Mac the part is one line.
struct AssistantSettings: View {
    @EnvironmentObject var model: AppModel
    @State private var asking = false          // the consent sheet is up

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .bottom) {
                PartHead(title: "טורי, העוזר", lede: "טורי מציע, ולא עושה לבד: שום דבר לא משתנה לפני שמאשרים.")
                Spacer(minLength: 0)
                if model.config.look.turi { TuriView(name: "calm", height: 65).padding(.bottom, 16) }
            }
            if !model.assistantInstalled {
                Text(AppModel.needsClaudeLine).font(Theme.medium(15))
            } else {
                // The first time, the switch moves only after "להפעיל את טורי" in the sheet.
                SwitchRow(title: "להפעיל את טורי", note: "כשמבקשים ממנו, טורי מתכנן את היום, מסדר את התיבה, עונה על שאלות על הפתקים ומפרק טקסט ארוך לפתקים",
                          isOn: Binding(get: { model.state.assistantOn == true }, set: { on in
                              if on, model.state.assistantOn == nil { asking = true } else { model.state.assistantOn = on; model.saveState() }
                          }))
                if model.state.assistantOn == true {
                    SettingRow(title: "המודל של Claude", note: "Haiku עונה מהר יותר. Sonnet חזק יותר") {
                        Choices(values: RunBudget.models, current: model.assistantModel, label: \.capitalized,
                                set: { model.state.assistantModel = $0; model.saveState() })
                    }
                    SettingRow(title: "כמה בקשות לטורי ביום, לכל היותר", note: model.assistantRunsToday == 0 ? nil : "היום: \(model.assistantRunsToday) מתוך \(model.assistantCap)") {
                        Choices(values: RunBudget.caps, current: model.assistantCap, label: { "\($0)" },
                                set: { model.state.assistantCap = $0; model.saveState() })
                    }
                    SwitchRow(title: "לכתוב תקציר כשפותחים את טור בפעם הראשונה ביום", note: "זו הפעם היחידה שטורי פועל בלי שביקשו ממנו",
                              isOn: Binding(get: { model.state.briefOnOpen == true }, set: { model.state.briefOnOpen = $0; model.saveState() }))
                    // Off until it is switched on: it is the one way a plan changes a ticket with no click on that change.
                    SwitchRow(title: "לתת לפתקים של התוכנית שעה ב-Reminders",
                              note: "כשזה מופעל, כל תוכנית שטורי מכין משנה פתקים בלי לשאול שוב: פתק שנכנס לתוכנית מקבל ב-Reminders את היום והשעה של הבלוק שלו, עם התראה בכל המכשירים. כשהוא יוצא מהתוכנית, או כשמכבים, הוא חוזר ליום ולשעה שהיו לו",
                              isOn: Binding(get: { model.remindOnPhone }, set: { on in
                                  model.state.remindOnPhone = on
                                  if !on { model.remindPlanned([]) } else { model.saveState() }     // off: each ticket gets back what it had; on: from the next plan
                              }))
                }
                SectionLabel("מה נשלח, ולמי").padding(.top, 16).padding(.bottom, 8)
                Text(AppModel.consentText).font(Theme.body(13.5)).lineSpacing(3).foregroundStyle(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true).padding(16).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.paper2, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { if !model.dryRun { model.claudePath = ClaudeCLI.find() } }      // installed since tur started
        .sheet(isPresented: $asking) {
            AssistantConsent { yes in
                if yes { model.state.assistantOn = true; model.saveState() }
                asking = false
            }
            .modifier(Accented()).environmentObject(model)      // a sheet is a screen of its own: its filled button takes the lane's colour (D72)
            .background(Theme.paper).foregroundStyle(Theme.ink).font(Theme.body())
            .environment(\.layoutDirection, .rightToLeft).environment(\.colorScheme, .light)
        }
    }
}

/// Before the first use: what is sent, and to whom.
struct AssistantConsent: View {
    let answer: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("להפעיל את טורי?").font(Theme.headline(40))
            Text(AppModel.consentText).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button { answer(true) } label: { Text("להפעיל את טורי").frame(maxWidth: .infinity) }
                    .buttonStyle(TurButton(filled: true)).keyboardShortcut(.defaultAction)
                Button { answer(false) } label: { Text("לא עכשיו").frame(maxWidth: .infinity) }
                    .buttonStyle(TurButton(quiet: true)).keyboardShortcut(.cancelAction)
            }
        }
        .padding(24)
        .frame(width: 440)
    }
}
