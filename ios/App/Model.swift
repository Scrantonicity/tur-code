import EventKit
import Foundation
import SwiftUI
import TurCore

enum Captured: Equatable { case number(Int), empty, notSaved }

/// The phone's one model: the settings, what it remembers, and the open tickets as Reminders holds them.
@MainActor
final class Model: ObservableObject {
    @Published var config: Config
    @Published var state: PhoneState
    @Published var items: [Reminders.Item] = []
    @Published var remindersDown = false      // tickets wait on the phone because Reminders is refused or failed

    let store: Store
    let reminders = Reminders()
    let snapshot: Bool
    private(set) var configReadOnly = false   // config.json is a newer version's, or could not be moved aside
    var openNotes: [String?] = []             // the notes of every open ticket, as last read
    var chain: Task<Void, Never>?             // the work that touches Reminders, one piece after another

    init(store: Store = Store(), snapshot: Bool = Snapshot.on, now: Date = Date()) {
        self.store = store
        self.snapshot = snapshot
        guard !snapshot else {
            config = Snapshot.config
            state = PhoneState(lastNumber: 16)
            items = Snapshot.items
            openNotes = items.map(\.notes)
            return
        }
        let loaded = store.config.load(now: now)
        config = loaded.config
        configReadOnly = loaded.readOnly
        state = store.loadState(now: now)
        // A capture that reached pending.jsonl before the app stopped keeps its number, even if state.json was not
        // saved after it: the next number starts above everything that waits.
        state.lastNumber = max(state.lastNumber, store.pending.all().map(\.context.number).max() ?? 0)
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                Task { await self.sync() }
            }
        }
    }

    func lane(of block: Block) -> Lane? { config.lanes.first { $0.id == block.laneID } }

    func saveState() {
        guard !snapshot else { return }
        try? store.save(state)
    }

    func log(_ event: LogEvent) {
        guard !snapshot else { return }
        try? store.log.append(LogEntry(at: Date(), event: event))
    }
}
