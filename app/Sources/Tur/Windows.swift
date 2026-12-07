import AppKit
import SwiftUI
import TurCore

/// The ordinary windows: first run, the app picker, the receipt, the queue, the week, the long notes ("הערות"), the settings. One of each at a time.
/// Each has one fixed size, as its mockup is drawn: a step or a part changes what is in it, never the window.
@MainActor
final class Windows: NSObject, NSWindowDelegate {
    private unowned let model: AppModel
    private var open: [String: NSWindow] = [:]

    init(model: AppModel) { self.model = model }

    func showFirstRun() { show("firstRun", FirstRunView()) }
    func showPicker() { show("picker", PickerWindowView()) }
    func showReceipt() { show("receipt", ReceiptView()) }
    func showSettings() { show("settings", SettingsView()) }
    func showQueue() { model.sync(); show("queue", QueueView()) }
    func showTour() { show("tour", FirstRunView(tour: true)) }
    func showWeek() { show("week", WeekView()) }
    func showQuitAsk() { show("quit", QuitAskView()) }

    private var desk: NotesDesk?                 // the notes window's notes, while it is open

    /// The long notes. `ticket`: a ticket that becomes a note. It is crossed off once the note is on disk, and not before.
    func showNotes(from ticket: Reminders.Item? = nil) {
        guard !model.dryRun else { return }      // the developer tools never open the user's notes
        let desk = self.desk ?? NotesDesk(store: NotesStore(root: model.notesRoot))
        desk.reload()
        if self.desk == nil, let first = desk.shown.first { desk.open(first) }
        self.desk = desk
        if let ticket {
            let model = model
            let draft = NoteText.fromTicket(ticket.title, why: ticket.why, url: ticket.url)
            // The note on the desk could not be saved, so it stays there, and the ticket stays a ticket.
            if desk.new(title: draft.title, text: draft.body) {
                desk.onSaved = { model.done(ticket) }
                desk.save()
            }
        }
        show("notes", NotesView(desk: desk))
    }

    /// What was typed in the notes window is written before the window closes, and before tur quits.
    func saveNotes() { desk?.save() }

    func close(_ key: String) { open[key]?.close() }

    private func show<V: View>(_ key: String, _ view: V) {
        if let w = open[key] {
            // Open already: back whole on its screen, if the screens changed or it was dragged past an edge.
            if let visible = (w.screen ?? NSScreen.main)?.visibleFrame {
                w.setFrame(WindowFit.fit(size: w.frame.size, at: w.frame.origin, in: visible), display: true)
            }
        } else if let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame {
            open[key] = build(key, view, in: visible)
        }
        model.comeForward()
        open[key]?.makeKeyAndOrderFront(nil)
    }

    /// A window with its content, sized and placed whole inside `visible`, and not yet on the screen.
    /// Every ordinary window is made here, so none can open past an edge.
    func build<V: View>(_ key: String, _ view: V, in visible: CGRect) -> NSWindow {
        func dressed(_ content: some View) -> AnyView {
            AnyView(content.modifier(Accented()).environmentObject(model)
                .background(Theme.paper)
                .foregroundStyle(Theme.ink)
                .font(Theme.body())
                .environment(\.layoutDirection, .rightToLeft)
                .environment(\.colorScheme, .light))
        }
        let host = NSHostingController(rootView: dressed(view))
        let w = NSWindow(contentViewController: host)
        w.styleMask = [.titled, .closable]
        w.title = "טור"
        w.titleVisibility = .hidden                 // the bar is paper, like the window: the headline is the title
        w.titlebarAppearsTransparent = true
        w.backgroundColor = NSColor(Theme.paper)
        w.identifier = NSUserInterfaceItemIdentifier(key)
        w.isReleasedWhenClosed = false
        w.appearance = NSAppearance(named: .aqua)
        w.delegate = self
        // SwiftUI gives the window its size only at the first layout. Until then it is one point wide: centred at
        // that moment, it grew to the right from the middle of the screen, and a wide window ended past the edge.
        // So the size is taken from the content first, and the place is worked out for the window as it will be.
        let content = host.view.fittingSize     // read before the next line turns SwiftUI's sizing off
        host.sizingOptions = []
        w.setContentSize(content)
        let frame = WindowFit.fit(size: w.frame.size, in: visible)
        let room = w.contentRect(forFrameRect: frame).size
        let taken = host.sizeThatFits(in: room)
        if taken.width > room.width + 0.5 || taken.height > room.height + 0.5 {
            // A screen smaller than the window, and content that cannot get smaller: the window is cut to the screen,
            // and what is in it scrolls, so nothing is out of reach.
            host.rootView = dressed(ScrollView([.horizontal, .vertical]) { view })
        }
        w.setFrame(frame, display: false)
        return w
    }

    func windowWillClose(_ notification: Notification) {
        guard let key = (notification.object as? NSWindow)?.identifier?.rawValue else { return }
        open[key] = nil
        if key == "receipt" { model.receiptDismissed() }
        if key == "notes" {
            saveNotes()
            // A note that could not be saved stays on the desk with what was typed: the window opens on it again,
            // with the line that says it is not saved. Dropping the desk here dropped the text.
            if desk?.notSaved != true { desk = nil }
        }
        if key == "firstRun" { model.endTrial(reopen: false) }      // closed in the middle of the trial block
    }
}

/// An installed or running app, for the picker.
struct AppInfo: Identifiable {
    let id: String          // the bundle identifier
    let name: String
    let path: String
    let category: String

    /// The groups the picker offers, in order. An app's group comes from the category its own bundle declares.
    static let categories = ["מסרים ורשתות", "בידור ומדיה", "משחקים", "פיתוח", "עבודה וכלים", "קריאה ולמידה", "אחר"]

    private static func category(of declared: String?) -> String {
        let c = declared ?? ""
        if c.contains("social-networking") { return categories[0] }
        if c.contains("games") { return categories[2] }
        if ["entertainment", "music", "video", "photography", "lifestyle", "sports"].contains(where: c.contains) { return categories[1] }
        if c.contains("developer-tools") { return categories[3] }
        if ["productivity", "business", "finance", "utilities", "graphics-design"].contains(where: c.contains) { return categories[4] }
        if ["news", "reference", "education", "books"].contains(where: c.contains) { return categories[5] }
        return categories[6]
    }

    /// Every app in the three Applications folders, plus the regular apps that are running, by name.
    static func all() -> [AppInfo] {
        let fm = FileManager.default
        var paths = ["/Applications", "/System/Applications", NSHomeDirectory() + "/Applications"].flatMap { folder in
            ((try? fm.contentsOfDirectory(atPath: folder)) ?? []).filter { $0.hasSuffix(".app") }.map { folder + "/" + $0 }
        }
        paths += NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.compactMap { $0.bundleURL?.path }
        var seen: Set<String> = [Bundle.main.bundleIdentifier ?? ""]
        return paths.compactMap { path -> AppInfo? in
            guard let bundle = Bundle(path: path), let id = bundle.bundleIdentifier, seen.insert(id).inserted else { return nil }
            return AppInfo(id: id, name: name(atPath: path), path: path,
                           category: category(of: bundle.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String))
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    static func name(of bundleID: String) -> String {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map { name(atPath: $0.path) } ?? bundleID
    }

    private static func name(atPath path: String) -> String {
        let shown = FileManager.default.displayName(atPath: path)
        return shown.hasSuffix(".app") ? String(shown.dropLast(4)) : shown
    }
}

/// Per lane, which apps get the shield. The groups that usually pull out are listed; the rest is found by searching.
struct AppPicker: View {
    @Binding var lanes: [Lane]
    @State private var laneID = ""
    @State private var apps: [AppInfo] = []
    @State private var query = ""

    /// The groups an app's own bundle declares, that are listed without a search.
    static let usual = Array(AppInfo.categories.prefix(3))

    var body: some View {
        let index = lanes.firstIndex { $0.id == laneID } ?? 0
        let blocked = lanes.indices.contains(index) ? Set(lanes[index].blockedApps) : []
        let q = query.trimmingCharacters(in: .whitespaces)
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 4) {
                ForEach(lanes) { lane in
                    Button { laneID = lane.id } label: {
                        HStack(spacing: 6) {
                            Circle().fill(Color(hex: lane.colorHex)).frame(width: 8, height: 8)
                            Text(lane.name)
                        }
                    }
                    .buttonStyle(FilterChip(on: lanes.indices.contains(index) && lane.id == lanes[index].id))
                }
                Spacer(minLength: 8)
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(Theme.paperInk2)
                    RTLTextField(placeholder: "לחפש אפליקציה", text: $query, size: 13.5)
                }
                .padding(.horizontal, 12).modifier(FieldBox(height: 36)).frame(width: 220)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if q.isEmpty {
                        ForEach(AppInfo.categories, id: \.self) { name in
                            let listed = apps.filter { $0.category == name && (Self.usual.contains(name) || blocked.contains($0.id)) }
                            if !listed.isEmpty { group(name, listed, blocked: blocked, index: index) }
                        }
                        if !apps.isEmpty { Text("אפליקציות אחרות מוצאים בחיפוש").font(Theme.body(13)).foregroundStyle(Theme.paperInk2) }
                    } else {
                        let found = apps.filter { $0.name.localizedCaseInsensitiveContains(q) }
                        if found.isEmpty {
                            Text("אין אפליקציה בשם הזה").font(Theme.body(13.5)).foregroundStyle(Theme.paperInk2)
                        } else {
                            group(nil, found, blocked: blocked, index: index)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .task { apps = AppInfo.all() }
    }

    private func group(_ name: String?, _ listed: [AppInfo], blocked: Set<String>, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let name { SectionLabel(name) }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 32), GridItem(.flexible(), spacing: 32)], spacing: 0) {
                ForEach(listed) { app in
                    let on = blocked.contains(app.id)
                    Button {
                        guard lanes.indices.contains(index) else { return }
                        lanes[index].blockedApps.removeAll { $0 == app.id }
                        if !on { lanes[index].blockedApps.append(app.id) }
                    } label: {
                        HStack(spacing: 12) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable().frame(width: 24, height: 24)
                            Text(app.name).font(.system(size: 14.5, weight: .medium)).lineLimit(1)
                            Spacer(minLength: 0)
                            Tick(on: on, square: true)
                        }
                        .frame(height: 40)
                        .contentShape(Rectangle())
                        .environment(\.layoutDirection, .leftToRight)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
    }
}

/// "לבחור אפליקציות", from the settings: every tick is saved as it is made.
struct PickerWindowView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("מה מושך החוצה באמצע העבודה?").font(Theme.headline(52))
            Text(FirstRunView.appsLine)
                .font(Theme.body(15.5)).foregroundStyle(Theme.ink2).padding(.top, 8).padding(.bottom, 20)
            AppPicker(lanes: Binding(get: { model.config.lanes }, set: { lanes in
                model.config.lanes = lanes
                model.saveConfig()
            }))
        }
        .padding(.horizontal, 56).padding(.top, 8).padding(.bottom, 32)
        .frame(width: 680, height: 560, alignment: .topLeading)
    }
}

/// The first run: five steps, each with one thing to do and one sentence that says why. tur's own things are named
/// here once, where they are first met. `tour`: the same steps opened again from the settings, to read; nothing changes.
struct FirstRunView: View {
    @EnvironmentObject var model: AppModel
    var tour = false
    @State var step = 1
    @State var picked: Set<String> = []
    @State var lanes: [Lane] = []              // made at the end of the first step
    @State private var other = ""
    @State private var asking = false          // the system's window is open

    private static let ideas = ["לימודים", "עבודה", "פרויקט", "אישי", "הבית", "כתיבה"]
    static let appsLine = "אפליקציה שמסמנים כאן נחסמת בזמן בלוק. כל השאר נשאר פתוח, גם הדפדפן."

    /// What is chosen on the first step, with the colour each will get.
    private var chosen: [(name: String, hex: String)] {
        if tour { return model.config.lanes.map { ($0.name, $0.colorHex) } }
        let typed = other.trimmingCharacters(in: .whitespacesAndNewlines)
        let names = Self.ideas.filter(picked.contains)
        return (names + (typed.isEmpty || names.contains(typed) ? [] : [typed])).prefix(Lane.swatches.count).enumerated()
            .map { ($1, Lane.swatches[$0]) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("צעד \(step) מתוך 5").font(Theme.body(13)).foregroundStyle(Theme.paperInk2).padding(.bottom, 12)
            switch step {
            case 1: lanesStep
            case 2: appsStep
            case 3: remindersStep
            case 4: trialStep
            default: phoneStep
            }
        }
        .padding(.horizontal, 56).padding(.top, 8).padding(.bottom, 36)
        .frame(width: 680, height: 560, alignment: .topLeading)
        .onChange(of: model.trial) { _, running in if !running, step == 4 { step = 5 } }
    }

    private func head(_ title: String, _ why: String, turi: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .bottom, spacing: 24) {
                Text(title).font(Theme.headline(56)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if turi, model.config.look.turi { TuriView(name: "calm", height: 86) }
            }
            Text(why).font(Theme.body(15.5)).lineSpacing(3).foregroundStyle(Theme.ink2)
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 520, alignment: .leading)
        }
    }

    private func foot(_ title: String, note: String = "", disabled: Bool = false, action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Button(action: action) { Text(title).frame(minWidth: 136) }
                .buttonStyle(TurButton(filled: true)).keyboardShortcut(.defaultAction)
                .disabled(disabled).opacity(disabled ? 0.4 : 1)
            Text(note).font(Theme.body(13)).foregroundStyle(Theme.paperInk2)
        }
    }

    private func tags(_ names: [String]) -> some View {
        Flow(spacing: 6, lineSpacing: 6) {
            ForEach(names, id: \.self) { name in
                Text(name).font(.system(size: 13, weight: .medium)).padding(.horizontal, 10).frame(height: 28)
                    .background(Theme.paper2, in: RoundedRectangle(cornerRadius: 6))
            }
        }
    }

    // 1: what the head jumps between. Each answer becomes a lane.
    @ViewBuilder
    private var lanesStep: some View {
        let chosen = chosen
        head("בין מה למה הראש קופץ?", Seen.lane + (tour ? "" : " בוחרים כאן את התחומים, או כותבים תחום אחר."), turi: true)
        Flow {
            ForEach(tour ? chosen.map(\.name) : Self.ideas, id: \.self) { idea in
                let hex = chosen.first { $0.name == idea }?.hex
                let shape = RoundedRectangle(cornerRadius: 10)
                Button { if !tour, picked.remove(idea) == nil { picked.insert(idea) } } label: {
                    HStack(spacing: 8) {
                        if let hex { Circle().fill(Color(hex: hex)).frame(width: 8, height: 8) }
                        Text(idea)
                    }
                    .font(hex == nil ? Theme.medium(15.5) : Theme.body(15.5, bold: true))
                    .foregroundStyle(hex == nil ? Theme.ink2 : Theme.ink)
                    .padding(.horizontal, 16).frame(height: 44)
                    .background(hex == nil ? .clear : Theme.paper2, in: shape)
                    .overlay(shape.strokeBorder(hex == nil ? Theme.paperLine : Theme.ink, lineWidth: hex == nil ? 1 : 1.6))
                    .contentShape(shape)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(hex == nil ? [] : .isSelected)
            }
            if !tour { TurField(placeholder: "תחום אחר", text: $other).frame(width: 168) }
        }
        .padding(.top, 32)
        if !chosen.isEmpty {
            HStack(spacing: 12) {
                Text("ככה זה ייראה בשורת התפריטים, בזמן בלוק").font(Theme.body(13.5)).foregroundStyle(Theme.paperInk2)
                ForEach(chosen.prefix(3), id: \.name) { MenuBarLabel(text: $0.name, clock: "25:00", wall: $0.hex) }
            }
            .padding(.top, 40)
        }
        Spacer(minLength: 0)
        let counted = ["בוחרים תחום אחד לפחות", "נבחר תחום אחד. אפשר עד שישה", "נבחרו שני תחומים. אפשר עד שישה"]
        foot("להמשיך לצעד 2", note: tour ? "" : (counted.indices.contains(chosen.count) ? counted[chosen.count] : "נבחרו \(chosen.count) תחומים. אפשר עד שישה"),
             disabled: chosen.isEmpty) {
            if !tour {
                // The apps whose own bundle says "social" or "games" start ticked: a default to edit, not a blank form.
                let usual = AppInfo.all().filter { $0.category == AppInfo.categories[0] || $0.category == AppInfo.categories[2] }.map(\.id)
                lanes = chosen.map { Lane(id: UUID().uuidString, name: $0.name, colorHex: $0.hex, blockedApps: usual) }
            }
            step = 2
        }
    }

    // 2: what pulls out in the middle.
    @ViewBuilder
    private var appsStep: some View {
        let ticked = Set((tour ? model.config.lanes : lanes).flatMap(\.blockedApps))
        head("מה מושך החוצה באמצע העבודה?", Self.appsLine)
        if tour {
            tags(ticked.map(AppInfo.name(of:)).sorted()).padding(.top, 24)
            Text("משנים את הרשימה בהגדרות, בחלק \"תחומים\".").font(Theme.body(13.5)).foregroundStyle(Theme.paperInk2).padding(.top, 16)
            Spacer(minLength: 0)
        } else {
            AppPicker(lanes: $lanes).padding(.top, 20).padding(.bottom, 16)
        }
        foot("להמשיך לצעד 3", note: (ticked.isEmpty ? "" : (ticked.count == 1 ? "סומנה אפליקציה אחת. " : "סומנו \(ticked.count) אפליקציות. ")) + "מה שלא מסומן לא נחסם אף פעם.") {
            if !tour { model.setLanes(lanes) }
            step = 3
        }
    }

    // 3: the one permission, just before the thing it serves.
    @ViewBuilder
    private var remindersStep: some View {
        let opens = !tour && model.reminders.undecided
        head("רשות אחת: Reminders", "פתק הוא מה שכותבים כשמשהו קופץ לראש באמצע בלוק. הפתקים נשמרים ב-Reminders של אפל, אז הם מופיעים גם באייפון, ונשארים גם אם מוחקים את טור.")
        HStack(alignment: .top, spacing: 24) {
            does("מה טור עושה ב-Reminders", "checkmark", ["יוצר רשימה לכל תחום, ועוד שתיים: \"\(model.config.capture.inboxList)\" לפתקים שעוד לא שויכו לתחום, ו\"\(model.config.capture.watchList)\" לקישורים",
                                                           "מוסיף פתקים לרשימות האלה", "מעביר פתק מרשימה לרשימה, ומסמן פתק שטופל"])
            does("מה טור לא עושה", "xmark", ["לא קורא רשימות אחרות", "לא קורא הודעות, קבצים או מסך", "לא מבקש חשבון או סיסמה"])
        }
        .padding(.top, 28)
        Spacer(minLength: 0)
        foot(opens ? "לפתוח את בקשת הרשות של macOS" : "להמשיך לצעד 4", note: "אפשר גם לסרב: טור עובד, והפתקים נשמרים במק עד שנותנים רשות", disabled: asking) {
            guard !tour else { return step = 4 }
            asking = true
            Task {
                await model.setUpReminders()
                asking = false
                // The trial runs on the first lane. With nothing ticked there the shield could never come up.
                guard model.config.lanes.first?.blockedApps.isEmpty == false else { return step = 5 }
                step = 4
                model.startTrial()
            }
        }
    }

    private func does(_ title: String, _ icon: String, _ lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(title)
            ForEach(lines, id: \.self) { line in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: icon).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.paperInk2)
                    Text(line).font(Theme.body(14.5)).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // 4: a trial block that starts by itself. The shield, the ticket and the rest are met by doing; read again, they are listed.
    @ViewBuilder
    private var trialStep: some View {
        if tour {
            head("מה קורה בתוך בלוק", Seen.shield)
            VStack(alignment: .leading, spacing: 16) {
                ForEach([("פתק", Seen.ticket.line), ("לבנה", Seen.wall.line), ("סוף הבלוק", Seen.receipt.line)], id: \.0) { name, line in
                    HStack(alignment: .firstTextBaseline, spacing: 16) {
                        Text(name).font(Theme.body(14.5, bold: true)).frame(width: 72, alignment: .leading)
                        Text(line).font(Theme.body(14.5)).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.top, 28)
            Spacer(minLength: 0)
            foot("להמשיך לצעד 5") { step = 5 }
        } else {
            let lane = model.config.lanes.first { $0.id == model.laneID }
            head("בלוק ניסיון של \(lane?.name ?? "") התחיל", Seen.shield)
            SectionLabel("לנסות עכשיו: פותחים אחת מהאפליקציות שסימנת").padding(.top, 28).padding(.bottom, 8)
            tags((lane?.blockedApps ?? []).map(AppInfo.name(of:)))
            Spacer(minLength: 0)
            Button("לדלג על הניסיון") { model.endTrial() }.buttonStyle(TurButton(quiet: true))
        }
    }

    // 5: the phone, when the queue already exists.
    @ViewBuilder
    private var phoneStep: some View {
        let inbox = model.config.capture.inboxList
        let arrived = model.items.last { ContextLine.line(in: $0.notes)?.contains(" · " + TicketSource.phone.rawValue) == true }
        head("הפתקים מגיעים גם מהטלפון", "מה שעולה בראש רחוק מהמק נכתב ב-Reminders באייפון. כשטור פתוח במק הוא נותן לזה מספר, וזה מחכה כפתק עם כל השאר.")
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(["פותחים את Reminders באייפון", "מוסיפים תזכורת לרשימה \"\(inbox)\"", "היא מופיעה כאן כפתק, עם מספר"].enumerated()), id: \.offset) { index, line in
                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    Text("\(index + 1)").font(Theme.headline(30)).frame(width: 16)
                    Text(line).font(Theme.body(15.5))
                }
                .padding(.vertical, 8)
            }
        }
        .padding(.top, 24)
        HStack(spacing: 12) {
            Stub(number: arrived.flatMap { ContextLine.number(in: $0.notes) } ?? model.nextNumber).frame(width: 36, alignment: .leading)
            Text(arrived?.title ?? "מחכה לפתק הראשון מהאייפון").font(Theme.medium(14.5)).lineLimit(1)
        }
        .opacity(arrived == nil ? 0.6 : 1)
        .padding(.top, 20)
        Spacer(minLength: 0)
        foot(tour ? "לסגור את ההסבר" : "לסיים ולפתוח את טור", note: "טור עובד גם בלי אייפון") {
            model.windows.close(tour ? "tour" : "firstRun")
            if !tour { MenuBar.current?.open() }       // the start card: the first real block is one click away
        }
    }
}

/// The end of a block: up to three short steps, one question in each. What happened; where it stopped; the tickets that waited.
struct ReceiptView: View {
    enum Step { case summary, stop, tickets }

    @EnvironmentObject var model: AppModel
    @State var step = Step.summary
    @State var details = false
    @State private var goalDone = false
    @State private var stop = ""
    @State private var stamped = false

    private var open: Bool { model.receipt?.ended == nil }      // the block is paused and still to be ended

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let summary = model.receiptSummary(goalDone: goalDone) {
                switch step {
                case .summary: summaryStep(summary)
                case .stop: stopStep(summary)
                case .tickets: ticketsStep
                }
            }
        }
        .padding(.horizontal, 40).padding(.top, 4).padding(.bottom, 24)
        .frame(width: 580, height: 420, alignment: .topLeading)
    }

    /// After the first or the second step: the tickets when there are some, otherwise the block closes.
    private func next() {
        if step != .tickets, !model.state.tickets.isEmpty { return step = .tickets }
        model.closeReceipt(goalDone: goalDone, stop: goalDone ? "" : stop)
    }

    @ViewBuilder
    private func summaryStep(_ summary: BlockSummary) -> some View {
        let lane = model.config.lanes.first { $0.id == summary.laneID }?.name ?? ""
        let minutes = summary.focusedSeconds / 60, bricks = summary.focusedSeconds / 600
        // An open receipt has not asked about the goal yet, so an early end is not a leak here.
        let leaks = open ? summary.allowedApps.count + summary.urgents : Stakes.leaks(in: summary)
        Text(minutes < 1 ? "הבלוק נסגר לפני שהתחיל" : (minutes == 1 ? "דקה אחת של \(lane)" : "\(minutes) דקות של \(lane)"))
            .font(Theme.headline(52)).lineLimit(1).minimumScaleFactor(0.7)
        if model.unseen(.receipt) { Explain(Seen.receipt.line).padding(.top, 8) }
        if bricks > 0 {
            HStack(spacing: 8) {
                Bricks(done: bricks, hollow: leaks > 0 ? bricks : 0, color: Theme.ink, width: 14, height: 10)
                Text(bricks == 1 ? "לבנה אחת נוספה לקיר" : "\(bricks) לבנים נוספו לקיר").font(Theme.body(14.5))
                if leaks > 0 { Text(bricks == 1 ? "מסומנת כחלולה, כי יצאת מהבלוק באמצע" : "מסומנות כחלולות, כי יצאת מהבלוק באמצע").font(Theme.body(13.5)).foregroundStyle(Theme.paperInk2) }
            }
            .padding(.top, 12)
            if model.unseen(.brick) { Explain(Seen.brick.line).padding(.top, 8) }
        }
        if leaks > 0 { leakRows(summary, leaks).padding(.top, 16) }
        if summary.isClean, minutes >= 1 {
            HStack(spacing: 8) {
                if model.config.look.turi { TuriView(name: "party", height: 40) }
                Text("בלוק שלם: בלי הפסקות ובלי לצאת").font(Theme.body(14.5, bold: true))
            }
            .padding(.top, 8)
        }
        if open, minutes >= 1 {
            Text("סיימת את מה שרצית?").font(Theme.body(18, bold: true)).padding(.top, 24)
            if !summary.goal.isEmpty { Text(summary.goal).font(Theme.body(14.5)).foregroundStyle(Theme.paperInk2).lineLimit(2).padding(.top, 2) }
            HStack(spacing: 8) {
                Button("כן, סיימתי") {
                    goalDone = true
                    next()
                }
                .buttonStyle(TurButton(filled: true)).keyboardShortcut(.defaultAction)
                Button("עוד לא") { step = .stop }.buttonStyle(TurButton(quiet: true))
            }
            .padding(.top, 16)
        } else {
            Button(action: next) { Text(model.state.tickets.isEmpty ? "לסגור את הסיכום" : "להמשיך לפתקים שנשמרו").frame(minWidth: 136) }
                .buttonStyle(TurButton(filled: true)).keyboardShortcut(.defaultAction).padding(.top, 24)
        }
        let lines = detailLines(summary)
        if details {
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(lines, id: \.self) { Text($0).font(Theme.body(13.5)).foregroundStyle(Theme.ink2) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.top, 12)
        }
        Spacer(minLength: 8)
        if !lines.isEmpty {
            Button { details.toggle() } label: {
                HStack(spacing: 6) {
                    Text("פרטי הבלוק")
                    Image(systemName: details ? "chevron.up" : "chevron.down").font(.system(size: 10, weight: .semibold))
                }
                .font(Theme.medium(13)).foregroundStyle(Theme.ink2).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    /// What went out of the block, said plainly and with nothing taken away: each app let through with its reason,
    /// the urgent exits, and how the block ended when that was a leak. Three rows at most.
    private func leakRows(_ summary: BlockSummary, _ leaks: Int) -> some View {
        var rest: [String] = []
        if summary.urgents > 0 {
            rest.append((model.config.exits.urgent?.name ?? "יציאה דחופה") + (summary.urgents > 1 ? ", \(summary.urgents) פעמים" : ""))
        }
        if !open, summary.endedBy == .quit { rest.append("טור נסגר באמצע הבלוק") }
        let apps = summary.allowedApps.prefix(max(0, 3 - rest.count))
        return VStack(alignment: .leading, spacing: 6) {
            Text(leaks == 1 ? "יצאת מהבלוק פעם אחת:" : "יצאת מהבלוק \(leaks) פעמים:").font(Theme.medium(12.5)).foregroundStyle(Theme.paperInk2)
            ForEach(Array(apps), id: \.self) { id in
                let app = model.state.allowed?.first { $0.bundleID == id }
                HStack(alignment: .center, spacing: 8) {                     // separate texts: a Latin name must not flip the line
                    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 20, height: 20)
                    }
                    Text(app?.name ?? AppInfo.name(of: id)).font(Theme.body(14.5))
                    if let reason = app?.reason { Text(reason).font(Theme.body(13.5)).foregroundStyle(Theme.paperInk2).lineLimit(1) }
                }
            }
            ForEach(rest, id: \.self) { Text($0).font(Theme.body(14.5)) }
        }
    }

    /// Behind "פרטי הבלוק", only the lines that apply: planned against actual, the jumps, an early end.
    private func detailLines(_ summary: BlockSummary) -> [String] {
        var lines: [String] = []
        if summary.plannedMinutes > 0, summary.focusedSeconds >= 60 { lines.append("תוכנן \(summary.plannedMinutes) דקות, לקח \(summary.focusedSeconds / 60)") }
        if summary.jumps > 0 { lines.append(summary.jumps == 1 ? "פעם אחת עברת לאפליקציה חסומה, וחזרת" : "\(summary.jumps) פעמים עברת לאפליקציה חסומה, וחזרת") }
        if !open, summary.plannedMinutes > 0, summary.focusedSeconds < summary.plannedMinutes * 60, !summary.goalDone {
            lines.append("הבלוק נסגר לפני הזמן, והמטרה נשארה פתוחה")
        }
        return lines
    }

    @ViewBuilder
    private func stopStep(_ summary: BlockSummary) -> some View {
        let lane = model.config.lanes.first { $0.id == summary.laneID }?.name ?? ""
        Text("איפה עצרת?").font(Theme.headline(52))
        Text("שורה אחת, לפעם הבאה. היא תחכה בכרטיס הפתיחה של \(lane).").font(Theme.body(15)).foregroundStyle(Theme.ink2).padding(.top, 8)
        TurField(placeholder: "", text: $stop, autofocus: true, size: 16, onSubmit: next).padding(.top, 24)
        HStack(spacing: 8) {
            Button("לשמור ולהמשיך", action: next).buttonStyle(TurButton(filled: true)).keyboardShortcut(.defaultAction)
            Button("לדלג") {
                stop = ""
                next()
            }
            .buttonStyle(TurButton(quiet: true))
        }
        .padding(.top, 16)
        Spacer(minLength: 0)
    }

    /// The block's tickets, each with its number and where it went. One still in the inbox gets a lane with one click;
    /// the keys 1 to n file the first of them.
    @ViewBuilder
    private var ticketsStep: some View {
        let tickets = model.state.tickets, lanes = model.config.lanes
        let firstInInbox = tickets.first { $0.destination == .inbox }?.number
        Text(tickets.count == 1 ? "פתק אחד נשמר בבלוק הזה" : "\(tickets.count) פתקים נשמרו בבלוק הזה").font(Theme.headline(52))
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(tickets) { ticket in
                    let choose = HStack(spacing: 4) {
                        ForEach(Array(lanes.enumerated()), id: \.element.id) { index, lane in
                            Button { model.settle(ticket, in: lane) } label: {
                                HStack(spacing: 4) {
                                    Circle().fill(Color(hex: lane.colorHex)).frame(width: 8, height: 8)
                                    Text(lane.name)
                                }
                            }
                            .keyboardShortcut(ticket.number == firstInInbox
                                ? KeyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: []) : nil)
                        }
                    }
                    .buttonStyle(ActButton())
                    HStack(alignment: .top, spacing: 12) {
                        Stub(number: ticket.number).frame(width: 36, alignment: .leading)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(ticket.text).font(Theme.medium(14.5)).lineLimit(2)
                            if ticket.destination == .inbox {
                                MetaChip(text: "עוד לא שויך. לאיזה תחום?", icon: "tray")
                                if lanes.count > 3 { choose.padding(.top, 2) }
                            } else {
                                HStack(spacing: 4) {
                                    Text("←")                              // from the text to its list, right to left
                                    if case .lane(let id) = ticket.destination, let lane = lanes.first(where: { $0.id == id }) {
                                        Circle().fill(Color(hex: lane.colorHex)).frame(width: 8, height: 8)
                                    }
                                    Text(Filing.listName(for: ticket.destination, config: model.config))
                                }
                                .font(Theme.medium(12.5))
                            }
                        }
                        Spacer(minLength: 8)
                        if ticket.destination == .inbox, lanes.count <= 3 { choose }
                        if stamped { Image(systemName: "checkmark.seal.fill").transition(.scale(scale: 2.4).combined(with: .opacity)) }
                    }
                    .padding(.vertical, 6)
                }
            }
        }
        .padding(.top, 16)
        Spacer(minLength: 8)
        Button {
            withAnimation(.spring(duration: 0.25, bounce: 0.5)) { stamped = true }
            Task {
                try? await Task.sleep(for: .milliseconds(450))
                next()
            }
        } label: { Text(open ? "לסגור את הבלוק" : "לסגור את הסיכום").frame(minWidth: 136) }
            .buttonStyle(TurButton(filled: true)).keyboardShortcut(.defaultAction)
    }
}

/// The settings: four parts at the side, and in each part rows. A row is a name, one line, one control.
/// Every change is saved as it is made.
struct SettingsView: View {
    enum Part: String, CaseIterable {
        case lanes = "תחומים", exits = "יציאה מהמגן", assistant = "טורי, העוזר", general = "כללי"
        var icon: String { ["list.bullet", "rectangle.portrait.and.arrow.right", "bubble.left", "slider.vertical.3"][Self.allCases.firstIndex(of: self) ?? 0] }
    }

    @EnvironmentObject var model: AppModel
    @State var part = Part.lanes

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text("הגדרות").font(Theme.headline(32)).padding(.horizontal, 8).padding(.top, 4).padding(.bottom, 16)
                ForEach(Part.allCases, id: \.self) { item in
                    Button { part = item } label: {
                        Label(item.rawValue, systemImage: item.icon).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(FilterChip(on: part == item, height: 36))
                    .accessibilityAddTraits(part == item ? .isSelected : [])
                }
            }
            .padding(.horizontal, 12)
            .frame(width: 176)
            Rectangle().fill(Theme.paperLine).frame(width: 1)
            ScrollView {
                Group {
                    switch part {
                    case .lanes: LaneSettings()
                    case .exits: ExitSettings()
                    case .assistant: AssistantSettings()
                    case .general: GeneralSettings()
                    }
                }
                .padding(.horizontal, 40).padding(.bottom, 28)
                .frame(maxWidth: .infinity, minHeight: 640, alignment: .topLeading)
            }
        }
        .frame(width: 780, height: 680)
        .onDisappear { model.saveConfig() }
    }
}

/// A part's headline and the one line under it.
struct PartHead: View {
    let title: String
    var lede: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(Theme.headline(48)).padding(.top, 4)
            if let lede { Text(lede).font(Theme.body(14.5)).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true) }
        }
        .padding(.bottom, 16)
    }
}

struct LaneSettings: View {
    @EnvironmentObject var model: AppModel
    @State private var laneID = ""
    @State private var typed: (id: String, text: String)?      // a lane's name as it is being typed, until Enter
    @State private var follows: Set<String> = []                // lanes never named: the list takes the name typed here

    private func save() {
        model.saveConfig()
        guard typed == nil else { return }          // a name half typed is not a list yet
        follows = []
        Task { await model.setUpReminders() }       // a new lane needs its list
    }

    /// The name's field. What is typed stays in the field; the lane takes it only while it can be its name (not
    /// empty, not another lane's), and otherwise keeps the name it had. A lane that was never named, with nothing
    /// waiting in its list, gives the list its name too.
    private func name(of lane: Lane) -> Binding<String> {
        Binding(get: { typed?.id == lane.id ? typed?.text ?? "" : lane.name }, set: { name in
            guard name != (typed?.id == lane.id ? typed?.text : lane.name) else { return }
            if lane.unnamed, !model.items.contains(where: { $0.list == lane.list }) { follows.insert(lane.id) }
            typed = (lane.id, name)
            model.config.rename(lane: lane.id, to: name, listToo: follows.contains(lane.id))
        })
    }

    /// Enter in the name's field: the lane is called what it could take, without spaces around it, and its list is made.
    private func submit(_ id: String) {
        if let name = model.config.lanes.first(where: { $0.id == id })?.name {
            model.config.rename(lane: id, to: name.trimmingCharacters(in: .whitespacesAndNewlines), listToo: follows.contains(id))
        }
        typed = nil
        save()
    }

    var body: some View {
        let index = model.config.lanes.firstIndex { $0.id == laneID } ?? 0
        VStack(alignment: .leading, spacing: 0) {
            PartHead(title: "תחומים", lede: "תחום הוא דבר אחד שעובדים עליו, למשל לימודים או עבודה. אפשר עד שישה תחומים.")
            HStack(alignment: .top, spacing: 8) {
                LaneTabs(lanes: model.config.lanes, selected: model.config.lanes.indices.contains(index) ? model.config.lanes[index].id : "") {
                    laneID = $0.id
                    typed = nil
                }
                if model.config.lanes.count < Lane.swatches.count {
                    Button {
                        let used = Set(model.config.lanes.map(\.colorHex))
                        // Until it is named its Reminders list is not made (`setUpReminders`), and takes the name it gets.
                        let lane = Lane(id: UUID().uuidString, name: model.config.freeLaneName(from: model.config.lanes.count + 1),
                                        colorHex: Lane.swatches.first { !used.contains($0) } ?? Lane.swatches[0])
                        model.config.lanes.append(lane)
                        laneID = lane.id
                        typed = nil
                        save()
                    } label: { Label("להוסיף תחום", systemImage: "plus").labelStyle(IconFirst()).frame(minHeight: 40) }
                        .buttonStyle(Chip(fit: true))
                }
            }
            if model.config.lanes.indices.contains(index) { rows($model.config.lanes[index]).padding(.top, 16) }
        }
    }

    @ViewBuilder
    private func rows(_ lane: Binding<Lane>) -> some View {
        let apps = lane.wrappedValue.blockedApps
        SettingRow(title: "שם התחום") {
            RTLTextField(placeholder: "שם התחום", text: name(of: lane.wrappedValue), size: 14, onSubmit: { submit(lane.wrappedValue.id) })
                .padding(.horizontal, 12).modifier(FieldBox(height: 36)).frame(width: 200)
        }
        SettingRow(title: "צבע", note: "הצבע של המגן, של הכפתור הראשי ושל שם התחום בשורת התפריטים") {
            HStack(spacing: 8) {
                ForEach(Lane.swatches, id: \.self) { hex in
                    Button {
                        lane.wrappedValue.colorHex = hex
                        save()
                    } label: {
                        RoundedRectangle(cornerRadius: 8).fill(Color(hex: hex)).frame(width: 24, height: 24)
                            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(Theme.ink, lineWidth: lane.wrappedValue.colorHex == hex ? 1.6 : 0).padding(-3.6))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("צבע")
                    .accessibilityAddTraits(lane.wrappedValue.colorHex == hex ? .isSelected : [])
                }
            }
        }
        SettingRow(title: "האורך הרגיל של בלוק", note: "אפשר לבחור אורך אחר בכל פעם שמתחילים בלוק") {
            Choices(values: Lane.lengths + [Lane.stopwatch], current: lane.wrappedValue.blockMinutes,
                    label: { $0 == Lane.stopwatch ? "סטופר" : "\($0) דק׳" }, set: { lane.wrappedValue.blockMinutes = $0; save() })
        }
        SettingRow(title: "אפליקציות חסומות", note: apps.isEmpty ? "עוד לא סומנה אף אפליקציה, אז המגן לא עולה בתחום הזה."
                   : (apps.count == 1 ? "אפליקציה אחת נחסמת" : "\(apps.count) אפליקציות נחסמות") + " בזמן בלוק של התחום הזה. מה שלא מסומן לא נחסם אף פעם.") {
            Button("לבחור אפליקציות") { model.windows.showPicker() }.buttonStyle(TurButton(small: true, quiet: true))
        }
        if !apps.isEmpty {
            Flow(spacing: 6, lineSpacing: 6) {
                ForEach(apps, id: \.self) { id in
                    Text(AppInfo.name(of: id)).font(.system(size: 13, weight: .medium)).padding(.horizontal, 10).frame(height: 28)
                        .background(Theme.paper2, in: RoundedRectangle(cornerRadius: 6))
                }
            }
            .padding(.bottom, 6)
        }
        SettingRow(title: "הרשימה של התחום ב-Reminders", note: "לשם הולכים הפתקים של התחום") { Text(lane.wrappedValue.list).font(Theme.medium(14.5)) }
        if model.state.block == nil, model.config.lanes.count > 1 {
            Button {
                let id = lane.wrappedValue.id
                laneID = ""
                typed = nil
                model.config.lanes.removeAll { $0.id == id }
                model.loadAfterLaneChange()
                save()
            } label: { Label("להסיר את התחום. הרשימה ב-Reminders נשארת", systemImage: "trash").labelStyle(IconFirst(gap: 6)) }
                .buttonStyle(.plain).font(Theme.medium(13)).foregroundStyle(Theme.ink2).padding(.top, 20)
        }
    }
}

struct ExitSettings: View {
    @EnvironmentObject var model: AppModel

    private func always() -> some View { Text("תמיד מופיע").font(Theme.body(13)).foregroundStyle(Theme.paperInk2) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PartHead(title: "יציאה מהמגן", lede: "המגן הוא המסך שעולה כשעוברים לאפליקציה חסומה באמצע בלוק. כאן קובעים כמה קל לצאת ממנו. כל יציאה נרשמת בסיכום של הבלוק.")
            SettingRow(title: "סתם קפצתי. לחזור לעבודה", note: "המגן יורד, וחוזרים למה שהיה פתוח קודם") { always() }
            SwitchRow(title: "לעצור את השעון", note: "השעון עוצר לחמש דקות לכל היותר, ואז הבלוק ממשיך. שום אפליקציה חסומה לא נפתחת",
                      isOn: Binding(get: { model.config.exits.pause }, set: { model.config.exits.pause = $0; model.saveConfig() }))
            SwitchRow(title: "לפתוח אפליקציה חסומה לצורך העבודה", note: "היא נפתחת עד סוף הבלוק, אחרי שכותבים בשביל מה. הבלוק נרשם כבלוק שיצאת ממנו",
                      isOn: Binding(get: { model.config.exits.allowApp }, set: { model.config.exits.allowApp = $0; model.saveConfig() }))
            SettingRow(title: "החזקה לפני הפסקה", note: "כמה שניות מחזיקים את הכפתור \"הפסקה\" עד שהיא מתחילה. \"בלי\": לחיצה אחת מספיקה") {
                Choices(values: [0, 3, 10], current: model.config.exits.holdSeconds, label: { $0 == 0 ? "בלי" : "\($0) שנ׳" },
                        set: { model.config.exits.holdSeconds = $0; model.saveConfig() })
            }
            SettingRow(title: "אורך ההפסקה", note: "כשההפסקה נגמרת, האפליקציות שסימנת נחסמות שוב") {
                Choices(values: [5, 10, 15], current: model.config.exits.breakMinutes, label: { "\($0) דק׳" },
                        set: { model.config.exits.breakMinutes = $0; model.saveConfig() })
            }
            SettingRow(title: "יציאה דחופה", note: "כפתור על המגן שפותח את כל האפליקציות מיד ועוצר את השעון. מה שכותבים כאן הוא מה שכתוב עליו, למשל \"הילדים\". בלי שם, הכפתור לא מופיע") {
                RTLTextField(placeholder: "שם לכפתור", text: Binding(
                    get: { model.config.exits.urgent?.name ?? "" },
                    set: { name in
                        let trimmed = name.trimmingCharacters(in: .whitespaces)
                        model.config.exits.urgent = trimmed.isEmpty ? nil : UrgentExit(name: trimmed)
                        model.saveConfig()
                    }), size: 14)
                    .padding(.horizontal, 12).modifier(FieldBox(height: 36)).frame(width: 200)
            }
            SettingRow(title: "לסיים את הבלוק", note: "סוגר את הבלוק ופותח את הסיכום שלו") { always() }
            Spacer(minLength: 16)
            Text("טור אף פעם לא נועל את המק: תמיד אפשר לצאת מטור עצמו. בלוק שנסגר ככה נרשם כבלוק שיצאת ממנו.").font(Theme.body(13)).foregroundStyle(Theme.paperInk2)
        }
    }
}

struct GeneralSettings: View {
    @EnvironmentObject var model: AppModel

    /// The name of one of the user's Shortcuts, as it is called in the Shortcuts app.
    private func shortcutField(_ name: WritableKeyPath<Quiet, String>) -> some View {
        RTLTextField(placeholder: "בלי שם, לא מופעל שום קיצור",
                     text: Binding(get: { model.config.quiet[keyPath: name] }, set: { model.config.quiet[keyPath: name] = $0 }), size: 14) { model.saveConfig() }
            .padding(.horizontal, 12).modifier(FieldBox(height: 36)).frame(width: 200)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PartHead(title: "כללי")
            SectionLabel("פתק מהיר")
            if let key = Hotkey.registered {
                SettingRow(title: "המקשים שפותחים שורה לפתק מהיר, מכל אפליקציה") { Text(key).font(Theme.medium(14.5)) }
            }
            SettingRow(title: "המשפט שלך על המגן", note: "כתוב על המגן, מעל השדה שבו כותבים פתק") {
                RTLTextField(placeholder: Capture().sentence,
                             text: Binding(get: { model.config.capture.sentence }, set: { model.config.capture.sentence = $0 }), size: 14) { model.saveConfig() }
                    .padding(.horizontal, 12).modifier(FieldBox(height: 36)).frame(width: 300)
            }

            SectionLabel("היום והמראה").padding(.top, 16)
            SettingRow(title: "היעד ליום, בלבנים", note: "לבנה היא עשר דקות של עבודה בתוך בלוק. שש לבנים הן שעה") {
                Choices(values: [3, 6, 9, 12, 18], current: model.dailyBricks, label: { "\($0)" }, set: { model.state.dailyBricks = $0; model.saveState() })
            }
            SwitchRow(title: "האירועים של היום בכרטיס הפתיחה", note: "כרטיס הפתיחה הוא מה שנפתח בלחיצה על טור בשורת התפריטים. לחיצה על אירוע הופכת אותו למטרה של הבלוק. טור רק קורא את היומן",
                      isOn: Binding(get: { model.state.showCalendar == true }, set: { on in
                          if on { return model.turnCalendarOn() }       // asks macOS for the calendar, once
                          model.state.showCalendar = false
                          model.saveState()
                          model.refreshEvents()
                      }))
            SwitchRow(title: "הציור של טורי על המסכים", note: "רק הציור. בלעדיו הכול עובד אותו דבר, גם העוזר",
                      isOn: Binding(get: { model.config.look.turi }, set: { model.config.look.turi = $0; model.saveConfig() }))
            SwitchRow(title: "צלילים", isOn: Binding(get: { model.config.look.sounds }, set: { model.config.look.sounds = $0; model.saveConfig() }))
            SwitchRow(title: "התראות של macOS", note: "כשבלוק מגיע לסוף הזמן שנקבע לו, דקה לפני שהפסקה נגמרת, וכשהיא נגמרת. macOS מבקש רשות פעם אחת, בסוף הבלוק הראשון",
                      isOn: Binding(get: { model.config.look.notifications }, set: { model.config.look.notifications = $0; model.saveConfig() }))
            SwitchRow(title: "שעון קטן שצף בזמן בלוק", note: "נראה מעל הכול, גם מעל אפליקציה במסך מלא. אפשר לגרור אותו, ולחיצה עליו פותחת את טור",
                      isOn: Binding(get: { model.config.look.pill }, set: { model.config.look.pill = $0; model.saveConfig() }))

            SectionLabel("שקט בזמן בלוק").padding(.top, 16)
            SettingRow(title: "הקיצור שמופעל כשבלוק מתחיל", note: "שם של קיצור באפליקציה \"קיצורים\" של אפל, למשל קיצור שמדליק \"נא לא להפריע\". כשהמצב הזה משותף בין המכשירים, גם הטלפון שותק") {
                shortcutField(\.start)
            }
            SettingRow(title: "הקיצור שמופעל כשבלוק נגמר", note: "\"\(Quiet.startName)\" ו\"\(Quiet.endName)\" הם שני קיצורים שמתקינים פעם אחת. אם אין במק קיצור בשם שכתוב כאן, שום דבר לא קורה") {
                shortcutField(\.end)
            }

            SectionLabel("טור והמק").padding(.top, 16)
            SwitchRow(title: "לפתוח את טור כשהמק נדלק", note: model.config.openAtLogin && model.loginItemFailed ? AppModel.loginItemLine : nil,
                      isOn: Binding(get: { model.config.openAtLogin }, set: {
                          model.config.openAtLogin = $0
                          model.saveConfig()
                          model.applyOpenAtLogin()
                      }))
            SettingRow(title: "איך טור עובד", note: "חמשת הצעדים מהפעם הראשונה, לקריאה בלבד. שום דבר לא משתנה") {
                Button("לפתוח את ההסבר") { model.windows.showTour() }.buttonStyle(TurButton(small: true, quiet: true))
            }
            SettingRow(title: "התיקייה של ההערות", note: model.notesPlace) {
                Button("להציג ב-Finder") { model.showNotesFolder() }.buttonStyle(TurButton(small: true, quiet: true))
            }
            Spacer(minLength: 16)
            HStack(spacing: 24) {
                Button {
                    model.saveConfig()
                    NSWorkspace.shared.activateFileViewerSelecting([model.dir.appendingPathComponent("config.json")])
                } label: { Label("להציג את קובץ ההגדרות ב-Finder", systemImage: "arrow.up.forward.square").labelStyle(IconFirst(gap: 6)) }
                Button { model.chooseNotesFolder() } label: { Label("לבחור תיקייה אחרת להערות", systemImage: "folder").labelStyle(IconFirst(gap: 6)) }
            }
            .buttonStyle(.plain).font(Theme.medium(13)).foregroundStyle(Theme.ink2)
        }
    }
}

/// Everything that waits: every open ticket, in one place. It reads and writes Apple Reminders; there is no second copy.
struct QueueView: View {
    @EnvironmentObject var model: AppModel
    @State private var query = ""
    @State private var searching = false
    @State var list = ""                         // "" is every list
    @State var hovered: String?
    @State private var draft = ""                // the empty window's field
    @State private var notSaved = false
    @State var proposals: [SortProposal]?        // what Turi proposes for the inbox, until it is approved or put away
    @State var busy: String?                     // the run that is out: "sort" or "ask"
    @State var said: String?                     // Turi's one line over the inbox: nothing to propose, or why it could not
    @State var question = ""                     // what is asked of Turi
    @State var answer: TuriAnswer?               // Turi's answer, until it is cleared
    @State var told: String?                     // why a question got no answer
    private static let todayKey = "\u{1}today"

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if model.items.isEmpty, model.waitingCaptures.isEmpty { empty } else { full }
        }
        .padding(.horizontal, 40).padding(.top, 4).padding(.bottom, 24)
        .frame(width: 680, height: 740, alignment: .topLeading)
    }

    /// Nothing waits: one line and one action. No filters and no search where there is nothing to look in.
    @ViewBuilder
    private var empty: some View {
        let take = {
            let captured = model.capture(draft, source: .hotkey)       // typed on the Mac, outside a shield
            notSaved = captured == .notSaved
            if case .number = captured { draft = "" }
        }
        Spacer()
        VStack(alignment: .leading, spacing: 16) {
            if model.config.look.turi { TuriView(name: "calm", height: 133) }
            Text("שום דבר לא מחכה").font(Theme.headline(72))
            Text("כל פתק שנשמר, מהמק או מהטלפון, מחכה כאן עד שמטפלים בו.").font(Theme.body(17)).foregroundStyle(Theme.ink2)
            HStack(spacing: 8) {
                RTLTextField(placeholder: "מה לשמור? רעיון, משימה, קישור", text: $draft, size: 16, autofocus: true, onSubmit: take)
                Text("מספר הפתק").font(Theme.body(12.5)).foregroundStyle(Theme.paperInk2).fixedSize()
                Stub(number: model.nextNumber)
                Button("לשמור פתק", action: take).buttonStyle(TurButton(filled: true, small: true)).fixedSize()
            }
            .padding(.leading, 16).padding(.trailing, 8)
            .modifier(FieldBox(height: 56))
            if notSaved { Text(AppModel.notSavedLine).font(Theme.body(13.5, bold: true)) }
        }
        Spacer()
        Spacer().frame(height: 64)
    }

    @ViewBuilder
    private var full: some View {
        let q = query.trimmingCharacters(in: .whitespaces)
        let due = Set(model.dueToday.map(\.id))
        let inbox = model.config.capture.inboxList
        let sorting = list == inbox && model.assistantReady && model.items.contains { $0.list == inbox }
        let proposed = Set((sorting ? proposals : nil)?.map(\.id) ?? [])       // these are in Turi's panel, not in the list under it
        let shown = model.items.filter { item in
            (list.isEmpty || (list == Self.todayKey ? due.contains(item.id) : item.list == list)) && !proposed.contains(item.id)
                && (q.isEmpty || item.title.localizedCaseInsensitiveContains(q) || (item.notes ?? "").localizedCaseInsensitiveContains(q))
        }
        let today = shown.filter { due.contains($0.id) }, rest = shown.filter { !due.contains($0.id) }
        HStack(alignment: .lastTextBaseline, spacing: 16) {
            Text("מחכים").font(Theme.headline(52))
            if !model.items.isEmpty {
                Text((model.items.count == 1 ? "פתק אחד" : "\(model.items.count) פתקים") + (due.isEmpty ? "" : ", \(due.count) מהם להיום"))
                    .font(Theme.body(14.5)).foregroundStyle(Theme.paperInk2)
            }
            Spacer()
            Button { NSWorkspace.shared.open(URL(string: "x-apple-reminderkit://")!) } label: {
                HStack(spacing: 6) { Text("לפתוח ב-Reminders"); Image(systemName: "arrow.up.forward.square").font(.system(size: 12)) }
            }
            .buttonStyle(.plain).font(Theme.medium(13)).foregroundStyle(Theme.ink2)
        }
        .padding(.bottom, 12)
        if model.assistantReady { ask }
        if let answer {
            let used = answer.ids.compactMap { id in model.items.first { $0.id == id } }
            let away = {
                self.answer = nil
                question = ""
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if !answer.proposals.isEmpty {
                        // What was typed asked for something to be done: Turi's one sentence, and the proposals the
                        // sort button gives, with the same button. Nothing moves until it is pressed.
                        TuriPanel(title: "טורי מציע", small: answer.proposals.count == 1 ? "פתק אחד" : "\(answer.proposals.count) פתקים", turi: model.config.look.turi) {
                            if !answer.text.isEmpty { Text(answer.text).font(Theme.body(14.5)).lineSpacing(4).fixedSize(horizontal: false, vertical: true) }
                            proposalRows(answer.proposals, tick: { self.answer?.proposals[$0].on = $1 }, done: away)
                        }
                    } else {
                        // An answer: a sentence or two on darker paper, and under it the tickets it is about, as rows like
                        // any other, in the order Turi means; numbered when the question was about order. "לסגור את התשובה" brings the list back.
                        TuriPanel(title: "טורי", turi: model.config.look.turi, clear: away) {
                            Text(answer.text).font(Theme.body(14.5)).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                        }
                        if !used.isEmpty {
                            SectionLabel(answer.ordered ? "הסדר שטורי מציע" : "הפתקים שהתשובה מדברת עליהם").padding(.top, 20).padding(.bottom, 4)
                            ForEach(Array(used.enumerated()), id: \.element.id) { place, item in
                                if answer.ordered {
                                    HStack(alignment: .top, spacing: 16) {
                                        Text("\(place + 1)").font(Theme.headline(26)).frame(width: 16).padding(.top, 6)
                                        row(item)
                                    }
                                } else {
                                    row(item)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, -12)
        } else {
        filters(due: due.count)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if sorting { sort }
                if !model.waitingCaptures.isEmpty {         // not in Reminders yet: on this Mac, and they go there by themselves
                    SectionLabel("שמורים במק, עד שתהיה גישה ל-Reminders").padding(.top, 16).padding(.bottom, 4)
                    ForEach(model.waitingCaptures, id: \.id) { capture in
                        HStack(alignment: .top, spacing: 12) {
                            Stub(number: capture.context.number).frame(width: 36, alignment: .leading)
                            Text(capture.text).font(Theme.medium(14.5)).lineLimit(2)
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 8)
                    }
                }
                if !today.isEmpty {
                    SectionLabel("להיום").padding(.top, 16).padding(.bottom, 4)
                    ForEach(today, id: \.id) { row($0) }
                }
                if !rest.isEmpty {
                    if !today.isEmpty { SectionLabel("השאר").padding(.top, 16).padding(.bottom, 4) } else { Spacer().frame(height: 12) }
                    ForEach(rest, id: \.id) { row($0) }
                }
                if shown.isEmpty, model.waitingCaptures.isEmpty, proposed.isEmpty {
                    Text(q.isEmpty ? "אין פתקים ברשימה הזאת" : "אין פתק שמתאים לחיפוש").font(Theme.body(14.5)).foregroundStyle(Theme.paperInk2).padding(.top, 24)
                }
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, -12)
        }
    }

    /// One field for a question in plain words, about the tickets and the day. It runs on Enter, and only then.
    private var ask: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "bubble.left").font(.system(size: 14)).foregroundStyle(Theme.paperInk2)
                RTLTextField(placeholder: model.assistantAtCap ? model.capLine : "לשאול את טורי על הפתקים, או לבקש ממנו לסדר אותם", text: $question, size: 15) {
                    let asked = question.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !asked.isEmpty, busy == nil, !model.assistantAtCap else { return }
                    busy = "ask"
                    told = nil
                    Task {
                        do {
                            if let found = try await model.askTuri(asked) { answer = found } else { told = AppModel.nothingLine }
                        } catch {
                            told = model.line(for: error)
                        }
                        busy = nil
                    }
                }
            }
            .padding(.horizontal, 12).modifier(FieldBox(height: 44))
            if busy == "ask" {
                HStack(spacing: 8) {
                    if model.config.look.turi { TuriView(name: "calm", height: 24) }
                    Text("טורי חושב…").font(Theme.body(13)).foregroundStyle(Theme.ink2)
                }
            } else if let told {
                Text(told).font(Theme.body(13)).foregroundStyle(Theme.ink2)
            }
        }
        .padding(.bottom, 12)
    }

    /// Over the inbox: one button that asks Turi to sort it, and then what Turi proposes, a tick on each row.
    /// Nothing moves until "לאשר את המסומנים".
    @ViewBuilder
    private var sort: some View {
        if let found = proposals {
            TuriPanel(title: "טורי מציע", small: found.count == 1 ? "פתק אחד מהתיבה" : "\(found.count) פתקים מהתיבה", turi: model.config.look.turi) {
                proposalRows(found, tick: { proposals?[$0].on = $1 }, done: { proposals = nil })
            }
            .padding(.top, 16)
        } else {
            HStack(spacing: 12) {
                if busy == "sort", model.config.look.turi { TuriView(name: "calm", height: 28) }
                Button(busy == "sort" ? "טורי מסדר…" : (model.assistantAtCap ? model.capLine : "לבקש מטורי לסדר את התיבה")) {
                    busy = "sort"
                    said = nil
                    Task {
                        do {
                            let found = try await model.proposeSort()
                            if found.isEmpty { said = AppModel.nothingLine } else { proposals = found }
                        } catch {
                            said = model.line(for: error)
                        }
                        busy = nil
                    }
                }
                .buttonStyle(TurButton(small: true, quiet: true))
                .disabled(busy != nil || model.assistantAtCap)
                if let said, busy != "sort" { Text(said).font(Theme.body(13)).foregroundStyle(Theme.ink2) }
            }
            .padding(.top, 16)
        }
    }

    /// What Turi proposes, from the sort button or from a request typed to it: a row for each ticket with a tick, and
    /// the one button that applies the ticked rows. `done` puts the panel away, after applying or with "לא עכשיו".
    @ViewBuilder
    private func proposalRows(_ found: [SortProposal], tick: @escaping (Int, Bool) -> Void, done: @escaping () -> Void) -> some View {
        ForEach(found.indices, id: \.self) { i in
            ProposalRow(on: Binding(get: { found[i].on }, set: { tick(i, $0) }),
                        title: found[i].title ?? found[i].item.title, was: found[i].title == nil ? nil : found[i].item.title) {
                Stub(number: ContextLine.number(in: found[i].item.notes)).frame(width: 36, alignment: .leading)
            } facts: {
                if let lane = found[i].lane {
                    HStack(spacing: 4) {
                        Text("←").font(Theme.medium(12.5))
                        MetaChip(text: lane.name, dot: lane.colorHex, strong: true)
                    }
                }
                if let due = found[i].due { MetaChip(text: DueWord.label(due), icon: "calendar", strong: true) }
            }
        }
        HStack(spacing: 8) {
            Button("לאשר את המסומנים") {
                model.apply(found)
                done()
            }
            .buttonStyle(TurButton(filled: true, small: true))
            .disabled(!found.contains(where: \.on)).opacity(found.contains(where: \.on) ? 1 : 0.4)
            Button("לא עכשיו", action: done).buttonStyle(TurButton(small: true, quiet: true))
        }
        .padding(.top, 4)
    }

    /// The filters, each with its count; a count of zero is not written. "לחפש" puts the search field in their place.
    @ViewBuilder
    private func filters(due: Int) -> some View {
        if searching {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(Theme.paperInk2)
                RTLTextField(placeholder: "לחפש בפתקים", text: $query, size: 14, autofocus: true)
                Button {
                    query = ""
                    searching = false
                } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)) }
                    .buttonStyle(.plain).foregroundStyle(Theme.paperInk2).accessibilityLabel("לסגור את החיפוש")
            }
            .padding(.horizontal, 12).modifier(FieldBox(height: 36))
        } else {
            let lists = [model.config.capture.inboxList] + model.config.lanes.map(\.list) + [model.config.capture.watchList]
            HStack(spacing: 4) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        filter("הכול", model.items.count, key: "")
                        filter("להיום", due, key: Self.todayKey)
                        ForEach(lists.enumerated().filter { lists.firstIndex(of: $0.element) == $0.offset }.map(\.element), id: \.self) { name in
                            filter(name, model.items.filter { $0.list == name }.count, key: name)
                        }
                    }
                }
                Button { searching = true } label: { Label("לחפש", systemImage: "magnifyingglass") }.buttonStyle(FilterChip())
            }
            .frame(height: 36)
        }
    }

    private func filter(_ name: String, _ count: Int, key: String) -> some View {
        Button { list = key } label: {
            HStack(spacing: 6) {
                Text(name)
                if count > 0 { Text("\(count)").font(Theme.body(13)).foregroundStyle(Theme.paperInk2) }
            }
            .fixedSize()
        }
        .buttonStyle(FilterChip(on: list == key))
        .accessibilityAddTraits(list == key ? .isSelected : [])
    }

    /// Where a ticket was written, in words. The line tur keeps in the ticket's notes holds one word for it.
    private static func from(_ source: String) -> String {
        [TicketSource.shield.rawValue: "נכתב על המגן", TicketSource.hotkey.rawValue: "פתק מהיר", TicketSource.phone.rawValue: "מהטלפון"][source] ?? source
    }

    /// How long a ticket has waited, in a few words.
    private static func age(_ date: Date) -> String {
        let calendar = Calendar.current, now = Date()
        let minutes = Int(now.timeIntervalSince(date) / 60)
        if minutes < 1 { return "עכשיו" }
        if minutes < 60 { return "לפני \(minutes) דק׳" }
        if calendar.isDateInToday(date) || minutes < 180 { return minutes < 120 ? "לפני שעה" : (minutes < 180 ? "לפני שעתיים" : "לפני \(minutes / 60) שעות") }
        if calendar.isDateInYesterday(date) { return "אתמול" }
        return "מחכה \(max(2, calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 2)) ימים"
    }

    @ViewBuilder
    private func whenMenu(_ item: Reminders.Item) -> some View {
        Button("להיום") { model.setDue(item, day: Date()) }
        Button("למחר") { model.setDue(item, day: Calendar.current.date(byAdding: .day, value: 1, to: Date())) }
        Button("בעוד שבוע") { model.setDue(item, day: Calendar.current.date(byAdding: .day, value: 7, to: Date())) }
        if item.due != nil { Button("בלי יום") { model.setDue(item, day: nil) } }
    }

    @ViewBuilder
    private func moveMenu(_ item: Reminders.Item) -> some View {
        ForEach(model.turLists.filter { $0 != item.list }, id: \.self) { name in Button(name) { model.move(item, to: name) } }
    }

    private func startBlock(_ item: Reminders.Item, _ lane: Lane) {
        model.pick(lane)
        model.goal = item.title
        model.windows.close("queue")
        MenuBar.current?.open()
    }

    /// A ticket: a round tick, its number, the title, and under it small facts: its list, its day or its age, where it was written.
    /// The actions show where the pointer is, and are in the row's own menu as well.
    private func row(_ item: Reminders.Item) -> some View {
        let facts = (ContextLine.line(in: item.notes) ?? "").components(separatedBy: " · ")
        let source = facts.count > 2 ? facts[2] : nil
        let heading = facts.first { $0.hasPrefix("בדרך ל-") }
        let lane = model.config.lanes.first { $0.list == item.list }
        let link = LinkDetector.webLink(item.url) ?? LinkDetector.webLink(item.title)     // a web link only: the field is not tur's alone to write
        let calendar = Calendar.current
        let day = item.due.map { calendar.isDateInToday($0) ? "להיום" : (calendar.isDateInTomorrow($0) ? "למחר" : ($0 < Date() ? "מחכה מ-" + $0.formatted(.dateTime.day().month(.defaultDigits)) : "ל-" + $0.formatted(.dateTime.day().month(.defaultDigits)))) }
        let start = model.state.block == nil ? lane : nil
        return HStack(alignment: .top, spacing: 12) {
            Button { model.done(item) } label: { Tick() }.buttonStyle(.plain).help("לסמן שטופל").accessibilityLabel("לסמן שטופל")
            Stub(number: ContextLine.number(in: item.notes)).frame(width: 36, alignment: .leading)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title).font(link == nil ? Theme.medium(14.5) : .system(size: 13, weight: .medium, design: .monospaced)).lineLimit(link == nil ? 2 : 1)
                if !item.why.isEmpty { Text(item.why).font(Theme.body(13)).foregroundStyle(Theme.ink2).lineLimit(2) }
                Flow(spacing: 12, lineSpacing: 4) {
                    if let lane { MetaChip(text: lane.name, dot: lane.colorHex) } else {
                        MetaChip(text: item.list, icon: item.list == model.config.capture.watchList ? "link" : "tray")
                    }
                    if let day { MetaChip(text: day, icon: "calendar") } else if let created = item.created { MetaChip(text: Self.age(created), icon: "clock") }
                    if let source {
                        MetaChip(text: heading.map { Self.from(source) + ", " + $0 } ?? Self.from(source),
                                 icon: source == TicketSource.shield.rawValue ? "shield" : (source == TicketSource.phone.rawValue ? "iphone" : "keyboard"))
                    }
                }
            }
            Spacer(minLength: 8)
            if hovered == item.id {
                HStack(spacing: 4) {
                    if let link { Button { NSWorkspace.shared.open(link) } label: { Label("לפתוח", systemImage: "link") }.buttonStyle(ActButton()) }
                    Menu { whenMenu(item) } label: { Label("לקבוע יום", systemImage: "calendar").modifier(ActLook()) }
                    Menu { moveMenu(item) } label: { Label("להעביר", systemImage: "list.bullet").modifier(ActLook()) }.help("להעביר לתחום אחר")
                    if let start { Button { startBlock(item, start) } label: { Label("להתחיל בלוק", systemImage: "play") }.buttonStyle(ActButton()) }
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(hovered == item.id ? Theme.paper2 : .clear, in: RoundedRectangle(cornerRadius: 10))
        .contentShape(Rectangle())
        .onHover { over in hovered = over ? item.id : (hovered == item.id ? nil : hovered) }
        .contextMenu {
            Button("לסמן שטופל") { model.done(item) }
            Menu("לקבוע יום") { whenMenu(item) }
            Menu("להעביר לתחום אחר") { moveMenu(item) }
            if let start { Button("להתחיל בלוק על הפתק הזה") { startBlock(item, start) } }
            if let link { Button("לפתוח את הקישור") { NSWorkspace.shared.open(link) } }
            Button("להפוך להערה") { model.windows.showNotes(from: item) }
        }
        .padding(.horizontal, -12)
    }
}
