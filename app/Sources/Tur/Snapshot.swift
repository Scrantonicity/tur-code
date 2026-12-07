import AppKit
import SwiftUI
import TurCore

/// A developer tool, not part of the product: `TUR_SNAPSHOT=<folder> Tur` draws each screen into a PNG and quits.
/// Nothing is written to the user's data and no window is shown. It is how a screen is looked at before it is called done.
@MainActor
enum Snapshots {
    static func run(_ model: AppModel, to dir: URL) {
        model.dryRun = true
        Task {
            try? await Task.sleep(for: .milliseconds(800))
            let lane = model.config.lanes.first ?? Lane(id: "demo", name: "לימודים")
            if model.config.lanes.isEmpty { model.config.lanes = [lane, Lane(id: "demo2", name: "עבודה", colorHex: Lane.swatches[1])]; model.pick(lane) }
            model.state.block = nil
            model.state.stops = [lane.id: "שאלה 3, סעיף ב"]
            model.today = AppModel.Today(blocks: 2, focusedSeconds: 4200, daysThisWeek: 3, bricksByDay: [5, 7, 0, 4, 0, 0, 0], todayIndex: 3, streak: .days(3), closed: 4,
                                         last: [lane.id: BlockSummary(blockID: "last", laneID: lane.id, startedAt: Date(), endedAt: Date(), plannedMinutes: 25,
                                                                      focusedSeconds: 41 * 60, jumps: 0, fastReturns: 0, tickets: 0, breaks: 0, urgents: 0,
                                                                      allowedApps: [], goal: "", goalDone: false, endedBy: .user)])
            let ago = { (h: Double) in Date().addingTimeInterval(-h * 3600) }
            let screen = NSScreen.main?.frame.size ?? NSSize(width: 1470, height: 956)
            model.items = [
                Reminders.Item(id: "1", title: "לשאול את המתרגל על תרגיל 4", notes: "טור #012 · 6.12 10:47 · מגן · \(lane.name) · בדרך ל-Chat", created: ago(26), list: lane.list, url: nil, due: Date()),
                Reminders.Item(id: "2", title: "https://example.com/watch?v=1", notes: "רעיון לפתיחה של המצגת\nטור #013 · 7.12 09:02 · טלפון · לצפייה", created: ago(5), list: model.config.capture.watchList, url: "https://example.com/watch?v=1"),
                Reminders.Item(id: "3", title: "לבדוק את הכפתור במסך הפתיחה", notes: "טור #014 · 7.12 13:31 · מקש", created: ago(0.4), list: model.config.capture.inboxList, url: nil),
                Reminders.Item(id: "4", title: "לסכם את הרצאה 6", notes: "טור #015 · 7.12 13:40 · מגן · \(lane.name)", created: ago(0.2), list: lane.list, url: nil),
            ]
            model.state.lastNumber = 16
            model.state.seen = [Seen.ticket, .wall, .brick, .receipt, .hold].map(\.rawValue)      // a user who has met everything once

            // The menu bar's five states, as they are drawn into the status item.
            let labels = VStack(alignment: .trailing, spacing: 8) {
                MenuBarLabel(text: "טור")
                MenuBarLabel(text: lane.name, clock: "24:10", wall: lane.colorHex)
                MenuBarLabel(text: lane.name, clock: "+02:10", wall: lane.colorHex)
                MenuBarLabel(Block.start(id: "b", laneID: lane.id, plannedMinutes: 25, goal: "", now: Date()).onBreak(), model)
                MenuBarLabel(Block.start(id: "p", laneID: lane.id, plannedMinutes: 25, goal: "", now: Date()).paused(), model)
            }
            shot(labels.padding(12).background(Color(hex: "#E6E9E2")), "menubar", model, dir)

            shot(PopoverView(close: {}), "start", model, dir)
            model.state.seen = nil                     // the first time: the wall with the line that says what a brick is
            model.today.bricksByDay = [0, 0, 0, 0, 0, 0, 0]
            shot(PopoverView(close: {}), "start-first-time", model, dir)
            model.state.seen = [Seen.ticket, .wall, .brick, .receipt, .hold].map(\.rawValue)
            model.today.bricksByDay = [5, 7, 0, 4, 0, 0, 0]

            model.locked = true                        // the promise at the start
            shot(PopoverView(close: {}), "start-locked", model, dir)
            model.locked = false
            model.today.leaks = 2                      // a day with leaks: Turi is split, and their bricks are hollow on the wall
            model.today.split = true
            model.today.mood = .split
            model.today.hollowByDay = [0, 3, 0, 2, 0, 0, 0]
            shot(PopoverView(close: {}), "start-split", model, dir)
            shot(QuitAskView(), "quit-ask", model, dir)
            model.today.leaks = 0
            model.today.split = false
            model.today.mood = .calm
            model.today.hollowByDay = [0, 0, 0, 0, 0, 0, 0]

            shot(FirstRunView(picked: ["לימודים", "פרויקט"]), "first-1", model, dir)
            shot(FirstRunView(step: 2, lanes: model.config.lanes), "first-2", model, dir, wait: 1.5)
            shot(FirstRunView(step: 3), "first-3", model, dir)
            shot(FirstRunView(step: 4), "first-4-window", model, dir)
            shot(FirstRunView(step: 5), "first-5", model, dir)
            shot(FirstRunView(tour: true, step: 4), "tour-4", model, dir)
            shot(PickerWindowView(), "picker", model, dir, wait: 1.5)

            model.loginItemFailed = true               // the line for a refused login item
            model.fakeEngine = FakeEngine(result: .success(Data()))     // the assistant's part, switched on, whatever this Mac has
            model.state.assistantOn = true
            model.state.assistantRuns = [AppModel.day(Date()): 7]
            shot(SettingsView(part: .lanes), "settings-lanes", model, dir)
            shot(SettingsView(part: .exits), "settings-exits", model, dir)
            shot(SettingsView(part: .assistant), "settings-assistant", model, dir)
            shot(SettingsView(part: .general), "settings-rest", model, dir)
            shot(GeneralSettings().padding(40).frame(width: 604), "settings-rest-all", model, dir)      // the part whole: the window shows its top and scrolls
            model.loginItemFailed = false
            model.state.assistantOn = nil              // before the first use: the switch alone, and the sheet it opens
            model.state.assistantRuns = nil
            shot(SettingsView(part: .assistant), "settings-assistant-off", model, dir)
            shot(AssistantConsent { _ in }, "assistant-consent", model, dir)
            model.fakeEngine = nil                     // no Claude Code on the Mac: one line
            let claude = model.claudePath
            model.claudePath = nil
            shot(SettingsView(part: .assistant), "settings-assistant-missing", model, dir)
            model.claudePath = claude

            shot(QueueView(hovered: "3"), "queue", model, dir)
            let kept = model.items                     // nothing waits: one line and one action
            model.items = []
            shot(QueueView(), "queue-empty", model, dir)
            model.waitingCaptures = [PendingCapture(id: "p", text: "לבדוק את הכפתור במסך הפתיחה", url: nil,       // Reminders refused: what waits on this Mac is listed
                                                    context: TicketContext(number: 17, at: Date(), source: .hotkey, lane: nil, headingTo: nil), destination: .inbox)]
            shot(QueueView(), "queue-pending", model, dir)
            model.items = kept
            model.waitingCaptures = []

            // The assistant on the screens, on made-up tickets: every answer here is the fake engine's, checked like a real one.
            let lanes = model.config.lanes
            let inbox = model.config.capture.inboxList
            model.state.assistantOn = true
            model.items = [
                Reminders.Item(id: "a", title: "לבדוק אם אפשר להגיש את תרגיל 4 בזוגות", notes: "טור #014 · 7.12 13:31 · מגן · בדרך ל-Chat", created: ago(0.4), list: inbox, url: nil),
                Reminders.Item(id: "b", title: "כרטיסים חמישי", notes: "טור #015 · 7.12 11:40 · טלפון", created: ago(2), list: inbox, url: nil),
                Reminders.Item(id: "c", title: "לשאול את המתרגל על שאלה 3", notes: "טור #016 · 7.12 12:55 · מקש", created: ago(1), list: inbox, url: nil),
                Reminders.Item(id: "d", title: "לשלוח את הדוח השבועי לבודקים", notes: "טור #009 · 2.12 09:10 · מקש", created: ago(122), list: lanes.last?.list ?? lane.list, url: nil),
                Reminders.Item(id: "e", title: "לסכם את הרצאה 6", notes: "טור #010 · 6.12 10:47 · מקש", created: ago(26), list: lane.list, url: nil, due: Date()),
            ].sorted { ($0.created ?? .distantPast) < ($1.created ?? .distantPast) }
            @MainActor func fake(_ answer: [String: Any]) { model.fakeEngine = FakeEngine(result: .success((try? JSONSerialization.data(withJSONObject: answer)) ?? Data())) }
            // In a request the inbox comes first, oldest first: 0 is 015, 1 is 016, 2 is 014.
            fake(["items": [["index": 2, "lane": lane.name, "due": "tomorrow"],
                            ["index": 0, "lane": lanes.last?.name ?? lane.name, "due": "today", "title": "להזמין כרטיסים לסרט ביום חמישי"],
                            ["index": 1, "lane": lane.name, "due": "week"], ["index": 3, "lane": "אין תחום כזה"], ["index": 9, "due": "today"]]])
            shot(QueueView(list: inbox), "queue-inbox", model, dir)
            shot(QueueView(list: inbox, busy: "sort"), "queue-sort-running", model, dir)
            var proposals = (try? await model.proposeSort()) ?? []
            if proposals.count == 3 { proposals[2].on = false }
            shot(QueueView(list: inbox, proposals: proposals), "queue-sort", model, dir)
            shot(QueueView(list: inbox, said: AppModel.nothingLine), "queue-sort-none", model, dir)
            model.state.assistantRuns = [AppModel.day(Date()): model.assistantCap]      // at the day's cap the button says so
            shot(QueueView(list: inbox), "queue-inbox-cap", model, dir)
            model.state.assistantRuns = nil

            // The start card with the assistant on: the way to a plan, and then the plan. It is made at nine in the
            // morning and looked at at a quarter past twelve, so one row is done and the one at 13:50 was dropped by the check.
            let morning = Calendar.current.startOfDay(for: Date())
            let clock = { (h: Double) in morning.addingTimeInterval(h * 3600) }
            shot(PopoverView(close: {}), "start-assistant", model, dir)
            // A question about the tickets, and the brief. In a request: 3 is 010, due today; 4 is 009, five days old.
            shot(QueueView(), "queue-assistant", model, dir)
            shot(QueueView(busy: "ask", question: "מה מחכה הכי הרבה זמן?"), "queue-asking", model, dir)
            // An answer as a model writes it: a paragraph of five sentences, and a ticket that does not exist. The check
            // keeps the first two sentences; the tickets are rows, numbered in the order Turi means.
            fake(["text": "הוותיק ביותר מחכה כבר חמישה ימים. אחריו בא פתק מאתמול, שהוא גם להיום. את שאר הפתקים אפשר לדחות בלי בעיה. כדאי להתחיל מהראשון כבר הבוקר, לפני הפגישה. אם יישאר זמן, אפשר לעבור גם על התיבה.",
                  "tickets": [4, 3, 17], "ordered": true])
            shot(QueueView(question: "מה מחכה הכי הרבה זמן?", answer: try? await model.askTuri("מה מחכה הכי הרבה זמן?")), "queue-answer", model, dir)
            // A request in plain words, as a user typed one on 7.12: it comes back as the proposals the sort button gives.
            // Of the five changes, one names a lane the user does not have and one a ticket that does not exist.
            fake(["text": "שלושה פתקים מהתיבה מקבלים תחום ויום, ואחד מהם גם כותרת ברורה יותר.", "tickets": [2, 0, 1],
                  "changes": [["index": 2, "lane": lane.name, "due": "tomorrow"],
                              ["index": 0, "lane": lanes.last?.name ?? lane.name, "due": "today", "title": "להזמין כרטיסים לסרט ביום חמישי"],
                              ["index": 1, "lane": lane.name, "due": "week"], ["index": 3, "lane": "אין תחום כזה"], ["index": 9, "due": "today"]]])
            let arranged = try? await model.askTuri("אפשר לסדר אותם?")
            shot(QueueView(question: "אפשר לסדר אותם?", answer: arranged), "queue-answer-changes", model, dir)
            try? "the answer with changes: text of \(arranged?.text.count ?? -1) characters, proposals=\(arranged?.proposals.map { "\(ContextLine.number(in: $0.item.notes) ?? 0) lane=\($0.lane?.name ?? "-") due=\($0.due ?? "-") title=\($0.title == nil ? "-" : "new")" } ?? [])\n"
                .write(to: dir.appendingPathComponent("answer.txt"), atomically: true, encoding: .utf8)
            // A brief as a model writes it: of its six rows the check keeps three. One says what is not there, one counts
            // zero, one is about a ticket that does not exist; and the long one is cut at a word.
            fake(["rows": [["label": "דחוף", "text": "הסיכום של הרצאה 6 צריך להיגמר היום", "ticket": 3],
                           ["label": "ביומן", "text": "אין אירועים נוספים מתוכננים היום"],
                           ["label": "הכי ותיק", "text": "הדוח השבועי לבודקים מחכה חמישה ימים ואף אחד לא נגע בו", "ticket": 4],
                           ["label": "לבנים", "text": "0 מתוך 6 היום"], ["label": "פתק", "text": "פתק שאין", "ticket": 17],
                           ["label": "ביומן", "text": "פגישת צוות ב-14:00, חצי שעה"]],
                  "first": 3, "firstStep": "עשר דקות על שאלה 1 בתרגיל 4"])
            _ = try? await model.makeBrief()
            shot(PopoverView(close: {}), "start-brief", model, dir)
            model.events = [Reminders.Event(id: "team", title: "פגישת צוות", start: clock(14), end: clock(14.5))]
            fake(["blocks": [["start": "09:30", "minutes": 25, "lane": lane.name, "goal": "לסכם את הרצאה 6"],
                             ["start": "12:30", "minutes": 50, "lane": lane.name, "goal": "תרגיל 4, שאלות 1 עד 3"],
                             ["start": "13:50", "minutes": 25, "lane": lane.name, "goal": "נוגע בפגישה"],
                             ["start": "14:30", "minutes": 25, "lane": lanes.last?.name ?? lane.name, "goal": "לשלוח את הדוח לבודקים", "ticket": 3],
                             ["start": "16:00", "minutes": 10, "lane": lanes.last?.name ?? lane.name, "goal": "להחזיר את הספר לספרייה"]],
                  "firstStep": "עשר דקות על שאלה 1 בתרגיל 4", "note": "\"לתקן את דף ההרשמה\" עבר למחר"])
            model.alarmCalls = []
            _ = try? await model.makePlan(replan: false, now: clock(9))
            // A plan changes no ticket until the user switched the row on: no call. Then the same on a made-up reminder,
            // with the row on, off, and never touched.
            try? (["the plan made at 09:00, the row never switched on: \(model.alarmCalls.count) calls; held=\(model.state.planAlarms?.map(\.id) ?? [])"] + alarmLines(model)).joined(separator: "\n")
                .appending("\n").write(to: dir.appendingPathComponent("alarms.txt"), atomically: true, encoding: .utf8)
            model.state.planDone = [0]
            model.pickNextRow(now: clock(12.25))
            shot(PopoverView(close: {}), "start-plan", model, dir)
            model.today.leaks = 2                      // the day's leaks, in one line at the end of Turi's card
            model.today.split = true
            shot(PopoverView(close: {}), "start-plan-leaks", model, dir)
            model.today.leaks = 0
            model.today.split = false
            model.leavePlan()                          // "משהו אחר": the card's own question, and the way back to the plan
            model.state.plan?.blocks.append(PlannedBlock(start: "23:50", minutes: 10, lane: lane.name, goal: "עוד שורה", ticket: nil))   // a row still ahead, whenever this runs
            shot(PopoverView(close: {}), "start-plan-left", model, dir)
            // The capture line with a long text, and what Turi makes of it. Of the five that come back, one has no title,
            // and one names a lane the user does not have: it stays in the inbox.
            let dump = "אוקיי אז צריך לשלוח את הדוח השבועי לבודקים עוד היום, ולא לשכוח מתנה ליום ההולדת של אחותי בשבוע הבא, וגם לברר מתי מועד ב׳ בסטטיסטיקה כי אולי זה מתנגש, והמנוי לחדר הכושר נגמר"
            shot(CaptureView(done: {}, text: String(dump.prefix(100))), "capture-wrapped", model, dir)
            shot(CaptureView(done: {}, text: dump), "capture-long", model, dir)
            shot(CaptureView(done: {}, text: dump, busy: true), "capture-splitting", model, dir)
            fake(["tickets": [["title": "לשלוח את הדוח השבועי לבודקים", "lane": lanes.last?.name ?? lane.name, "due": "today"],
                              ["title": "לקנות מתנה ליום ההולדת של אחותי", "due": "week"], ["title": "  "],
                              ["title": "לברר מתי מועד ב׳ בסטטיסטיקה", "lane": lane.name, "due": "tomorrow"],
                              ["title": "לחדש את המנוי לחדר הכושר", "lane": "אין תחום כזה"]]])
            var parts = (try? await model.proposeSplit(dump)) ?? []
            if parts.count == 4 { parts[3].on = false }
            shot(CaptureView(done: {}, text: dump, proposals: parts), "capture-split", model, dir)
            shot(CaptureView(done: {}, saved: 3), "capture-split-saved", model, dir)
            model.state.plan = nil
            model.state.planDone = nil
            model.state.brief = nil
            model.events = []
            model.state.assistantOn = nil
            model.fakeEngine = nil
            model.items = kept

            // The week as its mockup has it: Wednesday 9.12.2026 at a quarter past twelve, on made-up events, blocks and tickets.
            let on = { (day: Int, h: Double) in (Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: day)) ?? Date()).addingTimeInterval(h * 3600) }
            func wk(_ kind: WeekItem.Kind, _ day: Int, _ h: Double, _ minutes: Double, _ title: String = "", lane: Int? = nil) -> WeekItem {
                WeekItem(kind: kind, title: title, laneID: lane.map { lanes[min($0, lanes.count - 1)].id }, start: on(day, h), end: on(day, h + minutes / 60))
            }
            let week = [wk(.event, 6, 10, 120, "הרצאה: סטטיסטיקה"), wk(.done, 6, 12.5, 50, "תרגיל 3", lane: 0), wk(.done, 6, 16, 50, "דף ההרשמה", lane: 1),
                        wk(.event, 7, 9, 60, "תרגול אלגברה"), wk(.done, 7, 10.5, 50, "סיכום הרצאה 5", lane: 0), wk(.done, 7, 14, 25, lane: 0), wk(.done, 7, 20, 50, "תיקוני בודקים", lane: 1),
                        wk(.done, 8, 9, 90, "גרסה לבודקים", lane: 1), wk(.event, 8, 12, 120, "הרצאה: אלגברה"), wk(.done, 8, 18, 25, lane: 2),
                        // Short blocks close together, as a day of starting and stopping leaves them: one piece. And one alone, two minutes long.
                        wk(.done, 8, 15, 3, "פרק 3", lane: 0), wk(.done, 8, 15.1, 12, "פרק 3", lane: 0), wk(.done, 8, 15.4, 19, "שאלות 1 עד 5", lane: 0), wk(.done, 8, 16.5, 2, lane: 1),
                        wk(.done, 9, 9.5, 25, lane: 0), wk(.planned, 9, 12.5, 50, "תרגיל 4", lane: 0), wk(.event, 9, 14, 30, "פגישת צוות"),
                        wk(.planned, 9, 14.5, 25, lane: 1), wk(.planned, 9, 16, 25, lane: 2),
                        wk(.event, 10, 10, 120, "הרצאה: סטטיסטיקה"), wk(.event, 11, 19, 120, "ארוחת שישי")]
            model.items = [("לסכם את הרצאה 6", 9), ("להחזיר את הספר", 9), ("להגיש את תרגיל 4", 10), ("להזמין כרטיסים", 10)].enumerated().map { index, ticket in
                Reminders.Item(id: "w\(index)", title: ticket.0, notes: nil, created: ago(30), list: lane.list, url: nil, due: on(ticket.1, 0))
            }
            // The day's numbers were set at the top and nothing here changes them. Once, in one run, they were zero by now:
            // what they hold at this moment is written down, so that a run where they changed shows it.
            try? "today at the week shot: closed=\(model.today.closed) bricksByDay=\(model.today.bricksByDay) popover shown=\(MenuBar.current?.probePopoverShown ?? false)\n"
                .write(to: dir.appendingPathComponent("week.txt"), atomically: true, encoding: .utf8)
            // The week window as it opens on a screen of 1470 by 956 and on one of 1280 by 800 (a menu bar, and a Dock of 70
            // at the bottom), on a smaller screen, and narrow: the size is the one `Windows.build` gives it there.
            for (name, visible) in [("week", NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1470, height: 923)),
                                    ("week-1470x956", CGRect(x: 0, y: 70, width: 1470, height: 849)), ("week-1280x800", CGRect(x: 0, y: 70, width: 1280, height: 705)),
                                    ("week-1024x640", CGRect(x: 0, y: 60, width: 1024, height: 555)), ("week-narrow", CGRect(x: 0, y: 60, width: 700, height: 555))] {
                let window = model.windows.build("week", WeekView(live: false), in: visible)
                shot(WeekView(items: week, bricks: 31, fixedNow: on(9, 12.25), live: false), name, model, dir, size: window.contentRect(forFrameRect: window.frame).size)
            }
            shot(WeekView(offset: 1, fixedNow: on(9, 12.25), live: false), "week-empty", model, dir, size: NSSize(width: 900, height: 660))      // nothing on it: one line
            // Where each window would open, on the screen here and on three made-up ones, without showing any:
            // every frame must be whole inside the visible part of its screen.
            let screens: [(name: String, visible: CGRect)] = [
                ("this screen", NSScreen.main?.visibleFrame ?? .zero), ("1470x956", CGRect(x: 0, y: 70, width: 1470, height: 849)),
                ("1280x800", CGRect(x: 0, y: 70, width: 1280, height: 705)), ("1280x800, Dock at the side", CGRect(x: 80, y: 0, width: 1200, height: 775)),
                ("1024x640", CGRect(x: 0, y: 60, width: 1024, height: 555))]
            var places: [String] = []
            for screen in screens {
                let made = [("week", model.windows.build("week", WeekView(live: false), in: screen.visible)),
                            ("notes", model.windows.build("notes", NotesView(desk: NotesDesk(store: NotesStore(root: FileManager.default.temporaryDirectory.appendingPathComponent("tur-none")))), in: screen.visible)),
                            ("queue", model.windows.build("queue", QueueView(), in: screen.visible)), ("settings", model.windows.build("settings", SettingsView(), in: screen.visible)),
                            ("firstRun", model.windows.build("firstRun", FirstRunView(), in: screen.visible)), ("receipt", model.windows.build("receipt", ReceiptView(), in: screen.visible))]
                places.append("\(screen.name), visible \(screen.visible): " + made.map { "\($0.0) \($0.1.frame) inside=\(screen.visible.contains($0.1.frame))" }.joined(separator: "; "))
            }
            try? (places.joined(separator: "\n") + "\n").write(to: dir.appendingPathComponent("windows.txt"), atomically: true, encoding: .utf8)
            model.items = kept

            // Long notes, in a folder made for this run and removed after it: three made-up notes, and what Turi proposes
            // for the newest. Nothing of the user's notes is read, and nothing is written outside this folder.
            let notesRoot = FileManager.default.temporaryDirectory.appendingPathComponent("tur-snapshot-notes-\(UUID().uuidString)")
            let store = NotesStore(root: notesRoot)
            let written: [(title: String, body: String, folder: String, hoursAgo: Double)] = [
                ("סיכום הרצאה 5: דגימה", "מדגם מקרי, הטיה, ולמה גודל המדגם משנה יותר מגודל האוכלוסייה.\n\n#לימודים", "קורסים", 120),
                ("מה לומר לבודקים", "שלוש שאלות, לא יותר. מה ניסית לעשות, איפה נתקעת, ומה היה חסר.\n\n#רעיון", "פרויקט", 26),
                ("הרצאה 6", "התפלגות נורמלית: הממוצע וסטיית התקן קובעים את כל הצורה. 68% מהערכים בטווח של סטיית תקן אחת, 95% בטווח של שתיים.\n\nציון תקן: כמה סטיות תקן מעל הממוצע או מתחתיו. ככה משווים שני מבחנים עם סולם אחר.\n\nלבדוק: למה מחלקים ב-n-1 ולא ב-n. #לימודים", "", 5.0 / 60)]
            for note in written {
                guard let saved = try? store.save(title: note.title, body: note.body, folder: note.folder, replacing: nil) else { continue }
                try? FileManager.default.setAttributes([.modificationDate: ago(note.hoursAgo)], ofItemAtPath: notesRoot.appendingPathComponent(saved.id).path)
            }
            let desk = NotesDesk(store: store)
            desk.reload()
            if let newest = desk.shown.first { desk.open(newest) }
            shot(NotesView(desk: desk), "notes-plain", model, dir)             // the assistant off: the note, and nothing under it
            model.state.assistantOn = true
            fake(["title": "סיכום הרצאה 6: התפלגות נורמלית", "folder": "קורסים", "tags": ["#לימודים", "סטטיסטיקה", "שתי מילים"]])
            shot(NotesView(desk: desk), "notes-ask", model, dir)               // the assistant on: the way to a proposal
            desk.proposal = try? await model.proposeNote(desk.text, folders: desk.folders, tags: desk.tags.map(\.name))
            shot(NotesView(desk: desk), "notes", model, dir)
            desk.accept()                                                      // "לקבל": the file is renamed, moved and tagged
            shot(NotesView(desk: desk), "notes-accepted", model, dir)
            fake(["tickets": [["title": "לבדוק למה מחלקים ב-n-1 ולא ב-n", "lane": lane.name, "due": "tomorrow"], ["title": "לתרגל ציוני תקן"]]])
            desk.parts = try? await model.proposeSplit(desk.text)
            shot(NotesView(desk: desk), "notes-split", model, dir)
            let after = "notes after accept: \(store.all().map(\.id).sorted()) tags of the accepted note=\(store.all().first { $0.id == desk.selected }?.tags ?? [])"
            model.state.assistantOn = nil
            model.fakeEngine = nil
            shot(NotesView(desk: NotesDesk(store: NotesStore(root: notesRoot.appendingPathComponent("none")))), "notes-empty", model, dir)
            try? FileManager.default.removeItem(at: notesRoot)
            try? (after + "\nthe run's notes folder removed=\(!FileManager.default.fileExists(atPath: notesRoot.path))\n")
                .write(to: dir.appendingPathComponent("notes.txt"), atomically: true, encoding: .utf8)

            shot(CaptureView(done: {}), "capture", model, dir, size: NSSize(width: 640, height: 68))
            shot(CaptureView(done: {}, taken: 17), "capture-taken", model, dir, size: NSSize(width: 640, height: 68))
            shot(CaptureView(done: {}, notSaved: true), "capture-not-saved", model, dir, size: NSSize(width: 640, height: 96))

            model.state.block = Block.start(id: "demo", laneID: lane.id, plannedMinutes: 50, goal: "פרק 3, שאלות 1 עד 5", now: Date().addingTimeInterval(-1550))
            _ = model.state.block?.tick(now: Date())
            model.state.tickets = [BlockTicket(number: 14, text: "לבדוק את הכפתור במסך הפתיחה", destination: .inbox, fromBundleID: nil),
                                   BlockTicket(number: 15, text: "להחזיר את הספר לספרייה", destination: .lane(id: lane.id), fromBundleID: nil)]
            shot(PopoverView(close: {}), "running", model, dir)
            shot(PillView().padding(24).background(Color(hex: "#1B2024")), "clock", model, dir)      // the floating clock, as over a full-screen app
            model.state.seen = [Seen.ticket, .wall, .brick, .receipt].map(\.rawValue)      // before the first hold: the line that says what the ring is
            shot(PopoverView(close: {}), "running-first-hold", model, dir)
            model.state.seen = [Seen.ticket, .wall, .brick, .receipt, .hold].map(\.rawValue)
            let running = model.state.block
            model.state.block?.startBreak(minutes: 10, now: Date())
            shot(PopoverView(close: {}), "running-break", model, dir)
            model.state.block = running
            model.state.block?.pause(now: Date().addingTimeInterval(-48))     // a pause says when it ends
            shot(PopoverView(close: {}), "running-paused", model, dir)
            model.state.block = running
            model.shield = ShieldState(bundleID: "com.example.chat", appName: "Chat", asWindow: false, since: Date())
            shot(ShieldView(), "shield", model, dir, size: screen)
            shot(ShieldView(), "shield-window", model, dir, size: NSSize(width: 1040, height: 640))      // an app that keeps returning
            model.allowWaitingApp(reason: "")          // "זה חלק מהעבודה" with nothing typed: the field asks what for, nothing opens
            shot(ShieldView(), "shield-reason", model, dir, size: screen)
            let asked = model.askReason && model.shield != nil && model.state.block?.allowedApps.isEmpty == true
            model.askReason = false
            model.shield?.printed = model.state.tickets[0]
            shot(ShieldView(), "shield-ticket", model, dir, size: screen)
            model.state.seen = nil                     // the first ticket ever: the line that says what a ticket is
            shot(ShieldView(), "shield-ticket-first-time", model, dir, size: screen)
            model.trial = true                         // the first run's trial block, the moment after its first ticket
            shot(ShieldView(), "first-4", model, dir, size: screen)
            model.trial = false
            model.state.seen = [Seen.ticket, .wall, .brick, .receipt, .hold].map(\.rawValue)
            model.shield?.printed = nil
            model.shield?.notSaved = true              // the ticket could not be saved: the field keeps it and says so
            shot(ShieldView(), "shield-not-saved", model, dir, size: screen)
            model.shield?.notSaved = false
            // A long thought: the field goes on to the next lines and grows; the button stays beside it.
            model.shieldText = "יש באג במסך הזה: נכנסים לאפליקציה שברשימה באמצע בלוק, לוחצים על הכפתור הראשי, והמגן יורד אבל האפליקציה נשארת מול העיניים. נגיעה במסך מחזירה את המגן. וגם: השדה הזה צריך לגדול כשכותבים הרבה, כי כרגע הכול בשורה אחת וקשה לראות מה כבר נכתב."
            shot(ShieldView(), "shield-long", model, dir, size: screen)
            // After a leak in the day, letting an app through is held for a few seconds (D81), and a line says what is at stake.
            model.shieldText = "לשאול את הקבוצה על שאלה 3"
            model.today.leaks = 2
            model.today.hollowByDay = [0, 0, 0, 2, 0, 0, 0]
            let holds = "two leaks: part of the work=\(model.hold(.partOfWork).map(String.init) ?? "not offered") end early=\(model.hold(.endEarly) ?? -1)"
            shot(ShieldView(preview: .partOfWork), "shield-hold", model, dir, size: screen)
            model.shieldText = ""
            model.state.block = Block.start(id: "locked", laneID: lane.id, plannedMinutes: 50, goal: "פרק 3, שאלות 1 עד 5", now: Date().addingTimeInterval(-1040), locked: true)
            _ = model.state.block?.tick(now: Date())
            let lockedHolds = "locked: part of the work=\(model.hold(.partOfWork).map(String.init) ?? "not offered") end early=\(model.hold(.endEarly) ?? -1)"
            shot(ShieldView(preview: .endEarly), "shield-locked", model, dir, size: screen)
            model.state.block = running
            model.today.leaks = 0
            model.today.hollowByDay = [0, 0, 0, 0, 0, 0, 0]
            let asks = (NSApp.delegate as? NSObject)?.responds(to: #selector(NSApplicationDelegate.applicationShouldTerminate(_:))) ?? false
            try? (holds + "\n" + lockedHolds + "\nthe delegate is asked before a quit=\(asks)\n").write(to: dir.appendingPathComponent("holds.txt"), atomically: true, encoding: .utf8)
            model.allowWaitingApp(reason: "הסיכום של הרצאה 6 נמצא שם")   // with a reason the app opens and the shield closes
            try? "no reason: asked=\(asked)\nwith a reason: shield on screen=\(model.shield != nil) allowed=\(model.state.allowed?.map { "\($0.bundleID) (\($0.reason))" } ?? [])\n"
                .write(to: dir.appendingPathComponent("allow.txt"), atomically: true, encoding: .utf8)
            model.shield = nil

            model.receipt = Receipt(ended: nil)        // the three steps of the receipt, and what is behind "פרטי הבלוק"
            shot(ReceiptView(), "receipt", model, dir)
            shot(ReceiptView(details: true), "receipt-details", model, dir)
            shot(ReceiptView(step: .stop), "receipt-stop", model, dir)
            shot(ReceiptView(step: .tickets), "receipt-tickets", model, dir)
            // A block with leaks: its bricks are hollow, and under them what went out. The first app was let through above.
            model.state.block?.allow(bundleID: "com.example.video")
            model.state.allowed = (model.state.allowed ?? []) + [AllowedApp(bundleID: "com.example.video", name: "Video", reason: "הרצאה על משפט הגבול המרכזי")]
            shot(ReceiptView(), "receipt-leaks", model, dir)
            model.state.seen = nil                     // the first receipt, with the first bricks
            shot(ReceiptView(), "receipt-first-time", model, dir)
            exit(0)
        }
    }

    /// `TUR_CHECK=1 Tur`: what the core's tests cannot reach, with no screen and none of the user's files.
    /// A state.json that lacks fields (an older one; at the least `{}`) must load, or launch would set it aside.
    static func check() -> Bool {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("tur-check-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("state.json")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? Data("{}".utf8).write(to: file)
        let fromEmpty = SafeFile.read(SavedState.self, from: file, now: Date()) == SavedState()
        let kept = FileManager.default.fileExists(atPath: file.path)
        var full = SavedState(block: Block.start(id: "check", laneID: "a", plannedMinutes: 25, goal: "", now: Date(timeIntervalSince1970: 1_800_000_000)))
        full.tickets = [BlockTicket(number: 7, text: "פתק", destination: .inbox, fromBundleID: "com.example.chat")]
        full.lastNumber = 7
        full.stops = ["a": "שאלה 3"]
        full.assistantOn = true
        full.assistantRuns = ["2026-12-07": 3]
        full.plan = DayPlan(date: "2026-12-07", blocks: [PlannedBlock(start: "12:30", minutes: 50, lane: "a", goal: "פרק 3", ticket: nil)], firstStep: "", note: "")
        full.planDone = [0]
        full.brief = SavedBrief(day: "2026-12-07", lines: ["דחוף: שורה"], rows: [BriefRow(label: "דחוף", text: "שורה", ticket: 3)], firstStep: "צעד", startTitle: "פתק", startList: "a")
        full.notesFolder = "/tmp/notes"
        full.pillOrigin = CGPoint(x: 24, y: 843)
        full.remindOnPhone = false
        full.planAlarms = [PlanAlarm(id: "r1", before: nil, at: Date(timeIntervalSince1970: 1_800_010_000)),
                           PlanAlarm(id: "r2", before: Date(timeIntervalSince1970: 1_800_000_000), at: Date(timeIntervalSince1970: 1_800_020_000))]
        full.briefRan = "2026-12-07"
        try? SafeFile.write(full, to: file)
        let back = SafeFile.read(SavedState.self, from: file, now: Date()) == full
        let keys = (try? JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])?.keys.sorted() ?? []
        // A brief saved as lines, before the brief had rows, must still load: one field it lacks must not set the whole file aside.
        try? Data(#"{"brief":{"day":"2026-12-07","lines":["שורה"],"firstStep":"צעד"}}"#.utf8).write(to: file)
        let older = SafeFile.read(SavedState.self, from: file, now: Date())?.brief?.lines == ["שורה"]
        print("SavedState from {}: loaded=\(fromEmpty) file left in place=\(kept); written and read back=\(back); a brief saved as lines loads=\(older) keys=\(keys)")
        return fromEmpty && kept && back && older
    }

    /// `TUR_PROBE=<folder> Tur`: replays "a block starts while a listed app is in front and there is nowhere to go back to",
    /// then writes what the app and the shield's window say about themselves. Nothing is saved.
    /// The shield here is put up by hand, with no listed app behind it, so each step waits for the app tur went back to.
    /// `TUR_PROBE_ASSISTANT=1` with it: only the assistant's lines, and no shield on the screen. `=real`: and one call to Claude.
    static func probe(_ model: AppModel, to dir: URL) {
        model.dryRun = true
        Task {
            try? await Task.sleep(for: .milliseconds(1500))
            if let part = ProcessInfo.processInfo.environment["TUR_PROBE_ASSISTANT"] {
                let lines = await assistant(model, real: part == "real")
                try? lines.joined(separator: "\n").write(to: dir.appendingPathComponent("probe.txt"), atomically: true, encoding: .utf8)
                exit(0)
            }
            let lane = model.config.lanes.first ?? Lane(id: "demo", name: "לימודים")
            if model.config.lanes.isEmpty { model.config.lanes = [lane] }
            if ProcessInfo.processInfo.environment["TUR_PROBE_ONLY"] == "pill" {
                let lines = await pill(model, lane)
                try? lines.joined(separator: "\n").write(to: dir.appendingPathComponent("probe.txt"), atomically: true, encoding: .utf8)
                exit(0)
            }
            if ProcessInfo.processInfo.environment["TUR_PROBE_ONLY"] == "listed" {
                let lines = await listedApp(model, lane)
                try? lines.joined(separator: "\n").write(to: dir.appendingPathComponent("probe.txt"), atomically: true, encoding: .utf8)
                exit(0)
            }
            model.state.block = Block.start(id: "probe", laneID: lane.id, plannedMinutes: 25, goal: "", now: Date())
            model.returnTo = nil
            model.goBack()                                   // as startBlock does: with nowhere to go back to, Finder comes forward
            try? await Task.sleep(for: .milliseconds(500))   // it comes forward a moment later; a shield put up before that is closed by its arrival
            var lines = ["after goBack: active=\(NSApp.isActive) hidden=\(NSApp.isHidden) front=\(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?")"]
            // A key, sent to the shield's window the way AppKit hands it over.
            @MainActor func key(_ code: UInt16, _ chars: String) {
                guard let w = NSApp.windows.first(where: { $0 is ShieldWindow && $0.isKeyWindow }),
                      let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: w.windowNumber, context: nil, characters: chars, charactersIgnoringModifiers: chars,
                                               isARepeat: false, keyCode: code) else { return lines.append("no key window for key \(code)") }
                w.sendEvent(e)
            }
            model.shield = ShieldState(bundleID: "com.example.probe", appName: "Probe", asWindow: false, since: Date())
            model.shieldUI.show()
            lines.append("after show:   active=\(NSApp.isActive) hidden=\(NSApp.isHidden)")
            for ms in [300, 1000, 2500] {
                try? await Task.sleep(for: .milliseconds(ms == 300 ? 300 : (ms == 1000 ? 700 : 1500)))
                let w = NSApp.windows.filter { $0 is ShieldWindow }
                lines.append("t+\(ms)ms: active=\(NSApp.isActive) hidden=\(NSApp.isHidden) front=\(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?") windows=\(w.map { "visible=\($0.isVisible) key=\($0.isKeyWindow) onScreen=\($0.occlusionState.contains(.visible)) responder=\(String(describing: $0.firstResponder.map { type(of: $0) }))" })")
            }
            // The screens change while the shield is up: its windows are made again, each with the keys, one of them key.
            let before = NSApp.windows.filter { $0 is ShieldWindow && $0.isVisible }.map(\.windowNumber)
            NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: NSApp)
            try? await Task.sleep(for: .milliseconds(400))
            let walls = NSApp.windows.compactMap { $0 as? ShieldWindow }.filter(\.isVisible)
            lines.append("screens changed: walls=\(walls.count) of \(NSScreen.screens.count) screens, rebuilt=\(!walls.isEmpty && walls.allSatisfy { !before.contains($0.windowNumber) }) with keys=\(walls.filter { $0.onKey != nil }.count) key=\(walls.contains(where: \.isKeyWindow))")
            // The reviewers' finding: Esc with nowhere to return. Hidden, tur left the choice of the next app to macOS,
            // and a listed one brought the shield straight back.
            model.returnTo = nil
            key(53, "\u{1b}")
            try? await Task.sleep(for: .milliseconds(600))
            let up = model.shield != nil || NSApp.windows.contains { $0 is ShieldWindow && $0.isVisible }
            lines.append("after Esc with nowhere to return: front=\(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?") shield on screen=\(up)")
            lines.append("after Esc with nowhere to return: tur hidden=\(NSApp.isHidden)")
            model.shield = ShieldState(bundleID: "com.example.probe", appName: "Probe", asWindow: false, since: Date())
            model.shieldUI.show()
            try? await Task.sleep(for: .milliseconds(500))
            // The reviewers' finding: with the shield up, an app that is not listed comes forward.
            NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first?.activate()
            try? await Task.sleep(for: .milliseconds(900))
            let wall = NSApp.windows.first { $0 is ShieldWindow }
            lines.append("Finder came forward: front=\(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?") turActive=\(NSApp.isActive) shieldOnScreen=\(wall?.isVisible ?? false) shieldKey=\(wall?.isKeyWindow ?? false) model.shield=\(model.shield != nil)")
            model.shield = ShieldState(bundleID: "com.example.probe", appName: "Probe", asWindow: false, since: Date())
            model.shieldUI.show()
            try? await Task.sleep(for: .milliseconds(500))
            // The same, but as it really happens: the popover is open, "להתחיל" closes it, and a listed app comes forward right after.
            model.closeShield()
            MenuBar.current?.open()
            try? await Task.sleep(for: .milliseconds(900))
            lines.append("popover open: shown=\(MenuBar.current?.probePopoverShown ?? false) key=\(String(describing: NSApp.keyWindow.map { type(of: $0) }))")
            model.goBack()
            MenuBar.current?.probeClose()
            try? await Task.sleep(for: .milliseconds(500))
            model.shield = ShieldState(bundleID: "com.example.probe", appName: "Probe", asWindow: false, since: Date())
            model.shieldUI.show()
            for ms in [100, 400, 1200] {
                try? await Task.sleep(for: .milliseconds(ms == 100 ? 100 : (ms == 400 ? 300 : 800)))
                let w = NSApp.windows.first { $0 is ShieldWindow }
                lines.append("popover closing, t+\(ms)ms: active=\(NSApp.isActive) hidden=\(NSApp.isHidden) shieldKey=\(w?.isKeyWindow ?? false) keyWindow=\(String(describing: NSApp.keyWindow.map { type(of: $0) })) front=\(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?")")
            }
            // Esc on a new shield, with somewhere to return.
            model.shield = ShieldState(bundleID: "com.example.probe", appName: "Probe", asWindow: false, since: Date())
            model.shieldUI.show()
            try? await Task.sleep(for: .milliseconds(600))
            key(53, "\u{1b}")
            try? await Task.sleep(for: .milliseconds(300))
            lines.append("after Esc: shield on screen=\(model.shield != nil) active=\(NSApp.isActive) hidden=\(NSApp.isHidden) front=\(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?")")
            model.closeShield()
            // The Mac slept with a block running. Two minutes: the block goes on, and the sleep is not focus.
            let start = Date().addingTimeInterval(-1200)
            @MainActor func asleepFor(_ seconds: Double) -> Int {
                model.state.block = Block.start(id: "probe", laneID: lane.id, plannedMinutes: 25, goal: "", now: start)
                _ = model.state.block?.tick(now: Date().addingTimeInterval(-seconds))
                model.asleep = true                          // as `sleeps` leaves it: the clock stands, a tick in the sleep counts nothing
                model.tick()
                return model.state.block?.focusedSeconds ?? -1
            }
            model.state.lastMorning = nil
            var focused = asleepFor(120)
            model.woke()
            lines.append("after a two-minute sleep: block \(model.state.block == nil ? "ended" : "still running"), focused \(model.state.block?.focusedSeconds == focused ? "unchanged" : "changed")")
            // Ten minutes: the block ended when the Mac slept, and its receipt opens.
            focused = asleepFor(600)
            model.woke()
            let ended = model.receipt?.ended
            lines.append("after wake: block \(ended.map { "ended by \($0.endedBy.rawValue)" } ?? "not ended"), focused \(ended?.focusedSeconds == focused ? "unchanged" : "changed")")
            lines.append("after wake: ended at the moment of sleep=\(ended.map { abs($0.endedAt.timeIntervalSinceNow + 600) < 2 } ?? false) receipt open=\(model.receipt != nil) start card=\(MenuBar.current?.probePopoverShown ?? false)")
            // The start card waits for the receipt, opens once, and not again the same day.
            model.windows.close("receipt")
            try? await Task.sleep(for: .milliseconds(600))
            lines.append("receipt closed: start card=\(MenuBar.current?.probePopoverShown ?? false) lastMorning=\(model.state.lastMorning ?? "nil")")
            MenuBar.current?.probeClose()
            try? await Task.sleep(for: .milliseconds(400))
            model.morning()
            try? await Task.sleep(for: .milliseconds(400))
            lines.append("the same day again: start card=\(MenuBar.current?.probePopoverShown ?? false)")
            lines += await assistant(model, real: false)
            lines += await pill(model, lane)
            lines += await listedApp(model, lane)
            try? lines.joined(separator: "\n").write(to: dir.appendingPathComponent("probe.txt"), atomically: true, encoding: .utf8)
            exit(0)
        }
    }

    private static func said(_ calls: [AlarmCall]) -> String {
        calls.map { call in
            switch call {
            case .set(let id, let at, let was): "set \(id) at \(AppModel.stamp(at))" + (was.map { " in place of \(AppModel.stamp($0).suffix(5))" } ?? "")
            case .clear(let id, let before, let was): "clear \(id) back to \(before.map(AppModel.stamp) ?? "no day") if still due at \(AppModel.stamp(was).suffix(5))"
            }
        }.joined(separator: "; ")
    }

    /// A made-up reminder that was for today gets the time of its block (14:30) when a plan is accepted at nine, and a
    /// replan without it takes the time back: the two calls Reminders would get. Nothing reaches Reminders from here.
    @MainActor
    private static func alarmLines(_ model: AppModel) -> [String] {
        let kept = (model.state.planAlarms, model.alarmCalls, model.state.remindOnPhone)
        defer { (model.state.planAlarms, model.alarmCalls, model.state.remindOnPhone) = kept }
        (model.state.planAlarms, model.alarmCalls, model.state.remindOnPhone) = (nil, [], true)       // as after the user switched the row on
        let day = Calendar.current.startOfDay(for: Date()), nine = day.addingTimeInterval(9 * 3600)
        model.remindPlanned([(id: "made-up", at: day.addingTimeInterval(14.5 * 3600), due: day)], now: nine)
        let held = model.state.planAlarms?.count ?? 0
        model.remindPlanned([], now: nine)
        var lines = ["alarms: \(model.alarmCalls.count) calls: \(said(model.alarmCalls)); held after the plan=\(held) after the replan=\(model.state.planAlarms?.count ?? 0)"]
        (model.alarmCalls, model.state.remindOnPhone) = ([], false)
        model.remindPlanned([(id: "made-up", at: day.addingTimeInterval(14.5 * 3600), due: day)], now: nine)
        lines.append("alarms, the setting switched off: \(model.alarmCalls.count) calls")
        (model.alarmCalls, model.state.remindOnPhone) = ([], nil)
        model.remindPlanned([(id: "made-up", at: day.addingTimeInterval(14.5 * 3600), due: day)], now: nine)
        lines.append("alarms, the setting never touched: \(model.alarmCalls.count) calls")
        return lines
    }

    /// The floating clock in its three states, with no wall and no other app moved: only the small clock comes up, for
    /// about a second. `TUR_PROBE_ONLY=pill` runs this alone.
    @MainActor
    private static func pill(_ model: AppModel, _ lane: Lane) async -> [String] {
        func word() -> String { model.pill.shown ? "visible" : "hidden" }
        model.closeShield()
        model.receipt = nil
        model.config.look.pill = true
        model.state.block = Block.start(id: "probe-pill", laneID: lane.id, plannedMinutes: 25, goal: "", now: Date().addingTimeInterval(-700))
        try? await Task.sleep(for: .milliseconds(500))
        let during = word(), facts = model.pill.probe, front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?"
        model.shield = ShieldState(bundleID: "com.example.probe", appName: "Probe", asWindow: false, since: Date())     // the state alone: no wall is put up
        let atOnce = word()
        try? await Task.sleep(for: .milliseconds(400))
        let walled = word()
        model.shield = nil
        try? await Task.sleep(for: .milliseconds(400))
        let back = word()
        model.config.look.pill = false
        try? await Task.sleep(for: .milliseconds(400))
        let off = word()
        model.config.look.pill = true
        model.state.block = nil
        try? await Task.sleep(for: .milliseconds(400))
        return ["pill: \(during) during a block, \(walled) with the shield, \(word()) with no block",
                "pill: hidden the moment a shield is set=\(atOnce == "hidden") back when the shield goes=\(back == "visible") hidden when switched off=\(off == "hidden") \(facts) front app unchanged=\(front == (NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?")) tur active=\(NSApp.isActive)"]
    }

    /// A real listed app (Calculator), as it happens in use: Finder is in front, and the listed app comes forward by itself.
    /// The earlier scenarios set the shield by hand and never met what macOS does when an app is hidden as it arrives.
    /// `TUR_PROBE_ONLY=listed` runs this alone.
    @MainActor
    private static func listedApp(_ model: AppModel, _ lane: Lane) async -> [String] {
        let id = "com.apple.calculator"
        func front() -> String { NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?" }
        func wall() -> NSWindow? { NSApp.windows.first { $0 is ShieldWindow && $0.isVisible } }
        var listed = lane
        listed.blockedApps = [id]
        model.closeShield()
        model.receipt = nil
        model.config.lanes = [listed] + model.config.lanes.filter { $0.id != lane.id }
        model.state.block = Block.start(id: "probe-listed", laneID: lane.id, plannedMinutes: 25, goal: "", now: Date())
        model.returnTo = nil
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first?.activate()
        try? await Task.sleep(for: .milliseconds(700))
        _ = try? await NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/System/Applications/Calculator.app"), configuration: .init())
        try? await Task.sleep(for: .milliseconds(1800))
        let calc = NSRunningApplication.runningApplications(withBundleIdentifier: id).first
        var lines = ["a listed app came forward after Finder: shield on screen=\(model.shield != nil && wall() != nil) key=\(wall()?.isKeyWindow ?? false) turActive=\(NSApp.isActive) front=\(front()) jumps=\(model.state.block?.jumps ?? -1)"]
        // "סתם קפצתי" with nowhere to go back to: the shield goes, and the listed app must not be left in view.
        if model.shield == nil {                             // the shield already left by itself: put it back to test the exit
            model.shield = ShieldState(bundleID: id, appName: "Calculator", asWindow: false, since: Date())
            model.shieldUI.show()
            try? await Task.sleep(for: .milliseconds(400))
        }
        model.closeShield(returned: true)
        try? await Task.sleep(for: .milliseconds(1200))
        lines.append("after \"just jumped\" with nowhere to return: shield on screen=\(model.shield != nil || wall() != nil) listed app hidden=\(calc?.isHidden ?? false) front=\(front())")
        calc?.terminate()
        model.state.block = nil
        return lines
    }

    /// The assistant with no screen, on made-up lanes and tickets only: nothing of the user's is read or sent.
    /// The switch, the cap and the count against a fake engine; the program's own failures against stand-in programs;
    /// what goes into a request; and, when `real`, one call to Claude that sorts two made-up tickets.
    private static func assistant(_ model: AppModel, real: Bool) async -> [String] {
        var lines: [String] = []
        let day = AppModel.day(Date())
        // The one input that reaches a model here. It is written out in full, so that nothing the app holds can get into it.
        let made = AssistantInput(now: AppModel.stamp(Date()), lanes: ["לימודים", "פרויקט"], inboxList: "תיבה",
                                  tickets: [AssistantTicket(index: 0, title: "לקנות חלב", why: "", list: "תיבה", due: nil, ageDays: 0),
                                            AssistantTicket(index: 1, title: "לשלוח דוח", why: "", list: "תיבה", due: nil, ageDays: 3)],
                                  events: [], bricksToday: 0, dailyBricks: 6, stops: [:])
        let sort = Prompts.sort(made)
        model.state = SavedState()
        @MainActor func attempt(_ engine: (any AssistantEngine)?, _ request: AssistantRequest) async -> String {
            if let engine { model.fakeEngine = engine }
            let before = model.assistantRunsToday
            do {
                let data = try await model.ask(request)
                return "answered \(String(decoding: data, as: UTF8.self)), count \(before) -> \(model.assistantRunsToday)"
            } catch {
                return "ask throws \(error), count \(before) -> \(model.assistantRunsToday), says: \(model.line(for: error))"
            }
        }

        // The switch, the cap and the count.
        model.fakeEngine = FakeEngine(result: .success(Data("{}".utf8)))
        lines.append("assistant off: ready=\(model.assistantReady); \(await attempt(nil, sort))")
        model.state.assistantOn = true
        lines.append("assistant on: ready=\(model.assistantReady)")
        // Counted: every run that got as far as the model. Not counted: no program, not signed in, no folder to run in.
        for failure in [EngineError.notInstalled, .notSignedIn, .noFolder, .timedOut, .failed("no reply")] {
            lines.append("fake engine throws \(failure): \(await attempt(FakeEngine(result: .failure(failure)), sort))")
        }
        lines.append("fake engine returns data: \(await attempt(FakeEngine(result: .success(Data("{}".utf8))), sort))")
        for cap in [10, 30] {
            model.state.assistantCap = cap == 30 ? nil : cap
            model.state.assistantRuns = [day: cap]
            lines.append("at the cap, \(cap) of \(model.assistantCap): \(await attempt(FakeEngine(result: .failure(.failed("the engine was called"))), sort))")
        }
        model.state.assistantRuns = ["2000-01-01": 30]
        lines.append("a count from another day: today=\(model.assistantRunsToday); \(await attempt(FakeEngine(result: .success(Data("{}".utf8))), sort)); kept=\(model.state.assistantRuns ?? [:])")

        // The program itself, with stand-ins for it: what it is started with, and each way it can fail.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tur-probe-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        func program(_ name: String, _ script: String) -> URL {
            let url = folder.appendingPathComponent(name)
            FileManager.default.createFile(atPath: url.path, contents: Data(("#!/bin/sh\n" + script + "\n").utf8), attributes: [.posixPermissions: 0o755])
            return url
        }
        let echo = program("echo", #"bytes=$(wc -c | tr -d ' '); sleep 1; printf '{"is_error":false,"structured_output":{"arguments":%d,"model":"%s","stdin":%d,"environment":"%s","files":%d}}' $# "$5" $bytes "$(env | cut -d= -f1 | sort | tr '\n' ' ')" $(ls -A | wc -l)"#)
        func run(_ url: URL, limit: TimeInterval = 60) async -> String {
            let started = Date()
            do {
                let data = try await ClaudeCLI(path: url, model: "haiku", limit: limit).run(sort)
                return "\(String(decoding: data, as: UTF8.self)) after \(String(format: "%.1f", Date().timeIntervalSince(started)))s"
            } catch {
                return "\(error) after \(String(format: "%.1f", Date().timeIntervalSince(started)))s"
            }
        }
        lines.append("program, as it is started (prompt is \(sort.prompt.utf8.count) bytes): \(await run(echo))")
        lines.append("program not there: \(await run(folder.appendingPathComponent("none")))")
        lines.append("program signed out: \(await run(program("out", #"echo '{"is_error":true,"result":"Not logged in · Please run /login"}'"#)))")
        lines.append("program signed out, in plain text: \(await run(program("plain", "echo 'Not logged in'; exit 1")))")
        lines.append("program says is_error: \(await run(program("error", #"echo '{"is_error":true,"result":"API Error: 529"}'"#)))")
        lines.append("program answers nothing: \(await run(program("empty", "exit 1")))")
        lines.append("program without structured_output: \(await run(program("bare", #"echo '{"is_error":false,"result":"hello"}'"#)))")
        lines.append("program never answers, limit 1s: \(await run(program("slow", "exec sleep 30"), limit: 1))")
        // tur quits while a run is out: the program is ended, and the folder it ran in is gone.
        func folders() -> Set<String> {
            Set(((try? FileManager.default.contentsOfDirectory(atPath: FileManager.default.temporaryDirectory.path)) ?? []).filter { $0.hasPrefix("tur-ask-") })
        }
        let before = folders()
        async let quitting = run(program("long", "exec sleep 30"))
        try? await Task.sleep(for: .milliseconds(500))
        let during = folders().subtracting(before).count
        ClaudeCLI.stopAll()
        lines.append("tur quits while a run is out: folders while it ran=\(during); the run: \(await quitting); folders left=\(folders().subtracting(before).count)")

        // Two clicks at once, one run left: the second is refused while the first is still out.
        model.state.assistantCap = 10
        model.state.assistantRuns = [day: 9]
        model.fakeEngine = ClaudeCLI(path: echo, model: "haiku")
        async let first = attempt(nil, sort), second = attempt(nil, sort)
        let both = await [first, second]
        lines.append("two at once with one run left: answered=\(both.filter { $0.hasPrefix("answered") }.count) refused=\(both.filter { $0.contains("overDailyLimit") }.count) count=\(model.assistantRunsToday)")

        // What goes in: the inbox first, then what is due, then the rest; tur's own line stays here; 30 events, 200 characters.
        // From here to the snapshot nothing waits, so the settings cannot be read again in between.
        model.config = Config()
        model.config.lanes = [Lane(id: "a", name: "לימודים"), Lane(id: "b", name: "פרויקט", colorHex: Lane.swatches[1])]
        model.today = AppModel.Today()
        let inbox = model.config.capture.inboxList
        func ticket(_ id: String, _ title: String, _ list: String, daysOld: Double, notes: String? = nil, due: Date? = nil) -> Reminders.Item {
            Reminders.Item(id: id, title: title, notes: notes, created: Date().addingTimeInterval(-daysOld * 86400), list: list, url: nil, due: due)
        }
        let midnight = Calendar.current.startOfDay(for: Date())
        model.items = [ticket("old", "לסכם את הרצאה 6", "לימודים", daysOld: 9, notes: "לפני המבחן\nטור #012 · 6.12 10:47 · מגן · לימודים · בדרך ל-Chat"),
                       ticket("due", "להגיש תרגיל 4", "לימודים", daysOld: 2, due: midnight),
                       ticket("in", "לקנות חלב", inbox, daysOld: 0)]
        model.events = [Reminders.Event(id: "y", title: "התחיל אתמול", start: midnight.addingTimeInterval(-3600), end: midnight.addingTimeInterval(1800)),
                        Reminders.Event(id: "m", title: String(repeating: "א", count: 300), start: midnight.addingTimeInterval(23 * 3600), end: midnight.addingTimeInterval(25 * 3600))]
            + (0..<40).map { Reminders.Event(id: "\($0)", title: "אירוע", start: midnight.addingTimeInterval(36000), end: midnight.addingTimeInterval(37800)) }
        model.state.stops = ["a": "שאלה 3"]
        let snapshot = model.assistantSnapshot()
        let sent = snapshot.input
        lines.append("input: now=\(sent.now) lanes=\(sent.lanes) inbox=\(sent.inboxList) bricks=\(sent.bricksToday) of \(sent.dailyBricks) tickets=\(sent.tickets.map { "\($0.index) \($0.title) [\($0.list)] due=\($0.due ?? "-") age=\($0.ageDays) why=\($0.why)" }) same order as items=\(snapshot.items.map(\.title) == sent.tickets.map(\.title))")
        lines.append("input: events=\(sent.events.count) first=\(sent.events[0].start)-\(sent.events[0].end) second=\(sent.events[1].start)-\(sent.events[1].end) title of \(sent.events[1].title.count) characters; stops=\(sent.stops)")

        lines += alarmLines(model)
        guard real else { return lines }
        // One real call, with the request made at the top: two made-up tickets and two made-up lanes.
        model.state = SavedState()
        model.state.assistantOn = true
        model.fakeEngine = nil
        model.claudePath = ClaudeCLI.find()
        lines.append("real call: program=\(model.claudePath?.path ?? "not found") model=\(model.assistantModel) sent=\(Prompts.dataBlock(in: sort.prompt).map { String(decoding: $0, as: UTF8.self) } ?? "?")")
        let started = Date()
        do {
            let data = try await model.ask(sort)
            let seconds = String(format: "%.1f", Date().timeIntervalSince(started))
            let kept = AssistantCheck.sort(data, input: made)
            lines.append("real call: \(seconds)s structured_output=\(String(decoding: data, as: UTF8.self))")
            lines.append("real call: AssistantCheck.sort kept \(kept.count): \(kept.map { "\($0.index) lane=\($0.lane ?? "-") due=\($0.due ?? "-") title=\($0.title ?? "-")" }); count=\(model.assistantRunsToday) of \(model.assistantCap)")
        } catch {
            lines.append("real call: \(error) after \(String(format: "%.1f", Date().timeIntervalSince(started)))s, says: \(model.line(for: error))")
        }
        return lines
    }

    private static func shot<V: View>(_ view: V, _ name: String, _ model: AppModel, _ dir: URL, size: NSSize? = nil, wait: Double = 0.4) {
        let host = NSHostingView(rootView: view.modifier(Accented()).environmentObject(model)
            .background(Theme.paper).foregroundStyle(Theme.ink).font(Theme.body())
            .environment(\.layoutDirection, .rightToLeft).environment(\.colorScheme, .light))
        let s = size ?? host.fittingSize        // read before the next line turns SwiftUI's sizing off
        host.sizingOptions = []
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: s), styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        window.setContentSize(s)
        RunLoop.main.run(until: Date().addingTimeInterval(wait))
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent(name + ".png"))
    }
}

private extension Block {
    func onBreak() -> Block {
        var block = self
        block.startBreak(minutes: 10, now: Date())
        return block
    }

    func paused() -> Block {
        var block = self
        block.pause(now: Date())
        return block
    }
}
