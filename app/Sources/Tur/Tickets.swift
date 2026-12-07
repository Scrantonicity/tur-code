import EventKit
import Foundation
import TurCore

extension AppModel {
    /// The Reminders lists tur writes to: the inbox, the watch list, one per lane.
    var turLists: [String] {
        var names: [String] = []
        for name in [config.capture.inboxList, config.capture.watchList] + config.lanes.map(\.list) where !names.contains(name) {
            names.append(name)
        }
        return names
    }

    static func padded(_ number: Int) -> String { String(format: "%03d", number) }

    /// The number the next ticket gets: shown in the field before anything is typed.
    var nextNumber: Int { ContextLine.nextNumber(existingNotes: openNotes, lastLogged: state.lastNumber) }

    /// Runs after everything queued before it, so two pieces of work never save the same ticket twice.
    /// Never from the developer tools: a click in a tool's window must not read or write the user's reminders.
    func enqueue(_ work: @escaping @MainActor () async -> Void) {
        guard !dryRun else { return }
        let before = chain
        chain = Task {
            await before?.value
            await work()
        }
    }

    func watchReminders() {
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.sync() }
        }
    }

    /// Takes a ticket. The number is given at once; the reminder is saved after it, and the capture waits in
    /// pending.jsonl until then. A ticket that could be kept nowhere gets no number: its field keeps the text.
    /// `destination` and `due`: where it goes and the day it is for, when the user approved them (a split dump).
    func capture(_ raw: String, source: TicketSource, to chosen: Destination? = nil, due: Date? = nil) -> Captured {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return .empty }
        let waiting = source == .shield ? shield : nil
        let number = nextNumber
        let destination = chosen ?? Filing.destination(text: text, source: source, headingToBundleID: waiting?.bundleID, config: config)
        let context = TicketContext(number: number, at: Date(), source: source,
                                    lane: state.block.flatMap(lane(of:))?.name, headingTo: waiting?.appName)
        let item = PendingCapture(id: UUID().uuidString, text: text, url: LinkDetector.isBareLink(text) ? text : nil,
                                  context: context, destination: destination, due: due)
        let home = CaptureHome.decide(pendingWritten: dryRun || (try? pending.add(item)) != nil,
                                      remindersGranted: reminders.granted) { save(item) }
        guard home != .nowhere else {
            Trace.log("a ticket could be kept nowhere: pending.jsonl was not written; Reminders granted=\(reminders.granted)")
            return .notSaved
        }
        state.lastNumber = number
        let blockID = state.block?.id
        if blockID != nil {
            state.block?.recordTicket()
            state.tickets.append(BlockTicket(number: number, text: text, destination: destination, fromBundleID: waiting?.bundleID))
        }
        saveState()
        if dryRun { return .number(number) }        // the developer tools never write a ticket
        enqueue { [self] in
            guard home == .reminders || save(item) else {
                remindersDown = true
                waitingCaptures = pending.all()
                return
            }
            try? pending.remove(id: item.id)
            log(.ticket(number: number, source: source, blockID: blockID, destination: destination))
            sync()
        }
        return .number(number)
    }

    /// Writes one capture to Reminders. False when Reminders is refused or fails.
    private func save(_ capture: PendingCapture) -> Bool {
        guard reminders.granted else { return false }
        let line = ContextLine.format(capture.context, calendar: .current)
        let list = Filing.listName(for: capture.destination, config: config)
        return (try? reminders.add(title: capture.text, url: capture.url, notes: line, list: list, due: capture.due)) != nil
    }

    /// At launch and whenever Reminders changes: saves the captures that wait, gives a repeated number a new one,
    /// and numbers what came from the iPhone.
    func sync() {
        guard !syncQueued, !dryRun else { return }       // the developer tools read nothing and write nothing
        syncQueued = true
        enqueue { [self] in
            syncQueued = false
            guard reminders.granted else {
                waitingCaptures = pending.all()
                remindersDown = !waitingCaptures.isEmpty
                return
            }
            let items = await reminders.open(in: turLists).sorted { ($0.created ?? .distantPast) < ($1.created ?? .distantPast) }   // oldest first
            var notes = items.map(\.notes)

            var down = false
            for capture in pending.all() {
                if !ContextLine.isSaved(capture.context, in: notes, calendar: .current) {
                    guard save(capture) else {
                        down = true
                        break
                    }
                    notes.append(ContextLine.format(capture.context, calendar: .current))
                }
                try? pending.remove(id: capture.id)
                log(.ticket(number: capture.context.number, source: capture.context.source, blockID: nil, destination: capture.destination))
            }
            remindersDown = down
            waitingCaptures = down ? pending.all() : []

            // Two open tickets with one number: the iPhone and the Mac each gave it, or the count began again.
            // The older keeps it and the later one gets the next free number. After the waiting captures, which are
            // recognised by their line as it was saved. Once each in a run, even if the note does not stick.
            for i in ContextLine.repeats(in: notes) where i < items.count && !renumbered.contains(items[i].id) {
                guard let old = notes[i] else { continue }
                let number = ContextLine.nextNumber(existingNotes: notes, lastLogged: state.lastNumber)
                let fresh = ContextLine.renumbered(old, to: number)
                guard (try? reminders.update(id: items[i].id, notes: fresh)) != nil else { continue }
                Trace.log("sync: number \(ContextLine.number(in: old) ?? 0) was on two tickets; the later one is now \(number)")
                renumbered.insert(items[i].id)
                notes[i] = fresh
            }

            let inbox = config.capture.inboxList
            let fromPhone = items.filter { $0.list == inbox && ContextLine.line(in: $0.notes) == nil }
            for item in fromPhone where numberedFromPhone.insert(item.id).inserted {   // once each, even if the note does not stick
                let number = ContextLine.nextNumber(existingNotes: notes, lastLogged: state.lastNumber)
                let destination = Filing.destination(text: item.title, source: .phone, headingToBundleID: nil, config: config)
                let context = TicketContext(number: number, at: item.created ?? Date(), source: .phone, lane: nil, headingTo: nil)
                let line = ContextLine.format(context, calendar: .current)
                do {
                    try reminders.update(id: item.id, notes: ContextLine.appending(line, to: item.notes),
                                         list: destination == .watch ? config.capture.watchList : nil)
                } catch {
                    continue
                }
                notes.append(line)
                state.lastNumber = number
                log(.ticket(number: number, source: .phone, blockID: nil, destination: destination))
            }

            openNotes = notes
            // The highest number seen stays the floor after its ticket is crossed off, so it is not given again.
            state.lastNumber = max(state.lastNumber, notes.compactMap(ContextLine.number(in:)).max() ?? 0)
            self.items = items
            saveState()
        }
    }

    /// The queue window: move a ticket to another list, or cross it off.
    func move(_ item: Reminders.Item, to list: String) {
        items.removeAll { $0.id == item.id }
        if let number = ContextLine.number(in: item.notes) { log(.ticketSettled(number: number)) }
        enqueue { [self] in
            try? reminders.update(id: item.id, list: list)
            sync()
        }
    }

    /// The queue window: the day a ticket is for. nil clears it. A ticket the day's plan gave a time to loses the
    /// plan's alarm with it: from here on its day is the user's, and the plan leaves it alone (`PlanAlarms`).
    func setDue(_ item: Reminders.Item, day: Date?) {
        if let index = items.firstIndex(where: { $0.id == item.id }) { items[index].due = day }
        let planAlarm = state.planAlarms?.first { $0.id == item.id }?.at
        enqueue { [self] in
            try? reminders.setDue(id: item.id, day: day, planAlarm: planAlarm)
            sync()
        }
    }

    /// A clearer title for a ticket; its number stays.
    func rename(_ item: Reminders.Item, to title: String) {
        if let index = items.firstIndex(where: { $0.id == item.id }) { items[index].title = title }
        enqueue { [self] in
            try? reminders.rename(id: item.id, title: title)
            sync()
        }
    }

    func done(_ item: Reminders.Item) {
        items.removeAll { $0.id == item.id }
        if let number = ContextLine.number(in: item.notes) { log(.ticketSettled(number: number)) }
        enqueue { [self] in
            try? reminders.complete(id: item.id)
            sync()
        }
    }

    /// The receipt: an inbox ticket goes to a lane's list, and tur learns where that app's tickets belong.
    /// The ticket is found by its number and its text together, then by its text: after a renumbering, another ticket
    /// carries the number. One whose title a sort changed in the middle of the block is found by its number, when no
    /// other ticket has it (`TicketMatch`).
    func settle(_ ticket: BlockTicket, in lane: Lane) {
        guard let index = state.tickets.firstIndex(where: { $0.number == ticket.number }) else { return }
        state.tickets[index].destination = .lane(id: lane.id)
        if let app = ticket.fromBundleID { Filing.learn(bundleID: app, laneID: lane.id, in: &config) }
        saveConfig()
        log(.ticketSettled(number: ticket.number))
        saveState()
        enqueue { [self] in
            let kept = pending.all()
            if let found = TicketMatch.index(number: ticket.number, title: ticket.text, in: kept.map { (number: $0.context.number, title: $0.text) }) {
                let waiting = kept[found]
                var moved = waiting                        // not in Reminders yet: change where it will go
                moved.id = UUID().uuidString
                moved.destination = .lane(id: lane.id)
                if (try? pending.add(moved)) != nil { try? pending.remove(id: waiting.id) }
            } else {
                let open = await reminders.open(in: turLists)
                if let found = TicketMatch.index(number: ticket.number, title: ticket.text, in: open.map { (number: ContextLine.number(in: $0.notes), title: $0.title) }) {
                    try? reminders.update(id: open[found].id, list: lane.list)
                }
            }
        }
    }
}
