import Foundation
import TurCore

extension Model {
    /// The colour of a screen's primary action: the lane of the running block, else the lane used last, else the
    /// first lane (D72). With no lane yet, the first swatch.
    var accentHex: String {
        let lane = state.block.flatMap(lane(of:)) ?? config.lanes.first { $0.id == state.lastLaneID } ?? config.lanes.first
        return lane?.colorHex ?? Lane.swatches[0]
    }

    /// Saves the settings. The first save records when this phone's setup was born, and every later one when it
    /// last changed: phase 4 decides with them whose lanes win when the phone meets a Mac.
    func saveConfig(now: Date = Date()) {
        guard !snapshot, !configReadOnly, store.peekConfig() != config || state.configBornAt == nil,
              (try? store.config.save(config)) != nil else { return }
        if state.configBornAt == nil { state.configBornAt = now } else { state.configChangedAt = now }
        saveState()
    }

    /// Makes the lists that are missing, each looked for by name first, then reads them. It never asks for
    /// permission. A lane that was never named has no list yet: made now, the list would keep the placeholder.
    func setUpLists() async {
        guard !snapshot else { return }
        if reminders.granted, !configReadOnly {     // settings that cannot be saved make no lists
            reminders.ensure(lists: turLists.filter { list in !config.lanes.contains { $0.unnamed && $0.list == list } })
        }
        await sync()
    }

    /// The system's prompt for Reminders. Only a button that says so calls this.
    func allowReminders() async {
        guard !snapshot else { return }
        _ = await reminders.requestAccess()
        await setUpLists()
    }

    /// The tickets that wait on the phone because Reminders has not taken them yet, shaped like the ones it holds
    /// so the queue shows them at once. Their id starts with `waitingID`: they cannot be filed or crossed off yet.
    func waiting() -> [Reminders.Item] {
        guard !snapshot else { return [] }
        return (store.pending.all() + store.shareBox.take().map(\.item))
            .filter { !ContextLine.isSaved($0.context, in: openNotes, calendar: .current) }
            .map {
                Reminders.Item(id: Model.waitingID + $0.id, title: $0.text, notes: ContextLine.format($0.context, calendar: .current),
                               created: $0.context.at, list: Filing.listName(for: $0.destination, config: config), url: $0.url)
            }
    }
    static let waitingID = "waiting-"

    /// tur's own things are explained once (DESIGN.md, Voice). `thing` is its key in state.json.
    func unseen(_ thing: String) -> Bool { !(state.seen ?? []).contains(thing) }

    func markSeen(_ thing: String) {
        guard !snapshot, unseen(thing) else { return }
        state.seen = (state.seen ?? []) + [thing]
        saveState()
    }
}
