import Foundation
import TurCore

extension Model {
    /// The Reminders lists tur writes to: the inbox, the watch list, one per lane.
    var turLists: [String] {
        var names: [String] = []
        for name in [config.capture.inboxList, config.capture.watchList] + config.lanes.map(\.list) where !names.contains(name) {
            names.append(name)
        }
        return names
    }

    /// The number the next ticket gets. Above every number seen in Reminders, given on this phone,
    /// or waiting in a file the share sheet dropped.
    var nextNumber: Int {
        // ponytail: reads the share folder each time the number is shown. It holds a few small files, and grows only
        // while Reminders is refused. Keep the highest number in memory if that folder ever gets large.
        let dropped = snapshot ? 0 : store.shareBox.highestNumber()      // snapshot mode reads no file
        return ContextLine.nextNumber(existingNotes: openNotes, lastLogged: max(state.lastNumber, dropped))
    }

    /// Takes a ticket, as the Mac does (`app/Sources/Tur/Tickets.swift`). The number is given at once. The capture is
    /// written to pending.jsonl before that, and to Reminders after it by `sync`. A ticket that could be kept nowhere
    /// gets no number: the field keeps its text.
    func capture(_ raw: String, source: TicketSource, lane: Lane? = nil) -> Captured {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return .empty }
        let number = nextNumber
        guard !snapshot else { return .number(number) }
        let destination = lane.map { Destination.lane(id: $0.id) }
            ?? Filing.destination(text: text, source: source, headingToBundleID: nil, config: config)
        let context = TicketContext(number: number, at: Date(), source: source,
                                    lane: state.block.flatMap(self.lane(of:))?.name, headingTo: nil)
        let item = PendingCapture(id: UUID().uuidString, text: text, url: LinkDetector.isBareLink(text) ? text : nil,
                                  context: context, destination: destination)
        let home = CaptureHome.decide(pendingWritten: (try? store.pending.add(item)) != nil,
                                      remindersGranted: reminders.granted) { save(item) }
        guard home != .nowhere else { return .notSaved }
        state.lastNumber = number
        saveState()
        // Written straight to Reminders: nothing waits, so it is logged here. Otherwise `sync` writes it, logs it and
        // takes it out of pending.jsonl. One place writes a waiting capture, so it is never written twice.
        if home == .reminders { log(.ticket(number: number, source: source, blockID: state.block?.id, destination: destination)) }
        Task { await sync() }
        return .number(number)
    }

    /// Writes one capture to Reminders. False when Reminders is refused or fails.
    private func save(_ capture: PendingCapture) -> Bool {
        reminders.write(capture, config: config)
    }

    /// Writes what waits (pending.jsonl, then what the share sheet dropped), then reads the open tickets of tur's
    /// lists. Runs after everything queued before it.
    func sync() async {
        guard !snapshot else { return }
        await enqueue { [self] in await drain() }.value
    }

    @discardableResult
    private func enqueue(_ work: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
        let before = chain
        let task = Task { @MainActor in
            await before?.value
            await work()
        }
        chain = task
        return task
    }

    /// Twice-safe: a capture that Reminders already holds (the app stopped between the write and the removal) is
    /// found by its line and only removed. A capture whose write fails stays where it is. The phone never gives a
    /// repeated number a new one: the Mac does that (spec section 7).
    private func drain() async {
        guard reminders.granted else {
            remindersDown = !store.pending.all().isEmpty || !store.shareBox.take().isEmpty
            return
        }
        var open = await openTickets()
        var notes = open.map(\.notes)
        var wrote = false, down = false

        /// True when the capture is in Reminders, now or already.
        func settle(_ capture: PendingCapture) -> Bool {
            if !ContextLine.isSaved(capture.context, in: notes, calendar: .current) {
                guard save(capture) else { return false }
                notes.append(ContextLine.format(capture.context, calendar: .current))
                wrote = true
            }
            // blockID is nil: a waiting capture does not carry its block. Phase 3 adds it when the phone has blocks.
            log(.ticket(number: capture.context.number, source: capture.context.source, blockID: nil, destination: capture.destination))
            return true
        }

        for capture in store.pending.all() {
            guard settle(capture) else { down = true; break }
            try? store.pending.remove(id: capture.id)
        }
        if !down {
            for drop in store.shareBox.take() {
                if store.shareBox.isSaved(name: drop.name) {
                    // The share sheet wrote this reminder itself and said so. It is not looked for among the open
                    // tickets: it may have been crossed off since, and must not come back.
                    notes.append(ContextLine.format(drop.item.context, calendar: .current))
                    log(.ticket(number: drop.item.context.number, source: drop.item.context.source, blockID: nil, destination: drop.item.destination))
                } else {
                    guard settle(drop.item) else { down = true; break }
                }
                store.shareBox.remove(name: drop.name)
            }
        }
        remindersDown = down
        // Before anything is awaited: a capture taken during the read below must already see every number that was
        // just written, or it would take the number of a drop this drain removed. The highest number seen stays the
        // floor after its ticket is crossed off, so it is not given again.
        openNotes = notes
        let highest = max(state.lastNumber, notes.compactMap(ContextLine.number(in:)).max() ?? 0)
        if highest != state.lastNumber {
            state.lastNumber = highest
            saveState()
        }
        if wrote {
            open = await openTickets()
            openNotes = open.map(\.notes)
        }
        items = open
    }

    private func openTickets() async -> [Reminders.Item] {
        await reminders.open(in: turLists).sorted { ($0.created ?? .distantPast) < ($1.created ?? .distantPast) }   // oldest first
    }

    /// The queue: one tap on a lane's chip moves a ticket to that lane's list.
    func file(_ item: Reminders.Item, to lane: Lane) {
        guard !snapshot else { return }
        if let number = ContextLine.number(in: item.notes) { log(.ticketSettled(number: number)) }
        enqueue { [self] in
            try? reminders.update(id: item.id, list: lane.list)
            await drain()
        }
    }

    /// The queue: a swipe crosses a ticket off.
    func done(_ item: Reminders.Item) {
        guard !snapshot else { return }
        items.removeAll { $0.id == item.id }
        if let number = ContextLine.number(in: item.notes) { log(.ticketSettled(number: number)) }
        enqueue { [self] in
            try? reminders.complete(id: item.id)
            await drain()
        }
    }
}
