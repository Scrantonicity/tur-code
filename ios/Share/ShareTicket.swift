import Foundation
import SwiftUI
import TurCore

/// The ticket the share sheet takes. It is on the phone, with its number, before the sheet shows anything.
/// The extension reads config.json and state.json and writes neither: its one output is a file in the share box,
/// which the app collects, and the reminder itself when Reminders lets it.
@MainActor
final class ShareTicket: ObservableObject {
    let number: Int?                    // nil: the ticket could be kept nowhere, and no number was given
    let shared: String                  // the link or the text that was shared
    let lanes: [Lane]
    @Published var why = ""             // the optional line: a thought to go with what was shared
    @Published var laneID: String?      // a lane's chip, when one was touched

    private let link: String?
    private let store: Store
    private let config: Config
    private let reminders = Reminders()
    private let at: Date
    private let id = UUID().uuidString
    private var name: String?           // the dropped file; nil when the drop failed and Reminders took the ticket
    private var finished = false

    init(text: String?, link: String?, store: Store = Store(), now: Date = Date()) {
        self.store = store
        self.link = link
        at = now
        shared = text ?? link ?? ""
        config = store.peekConfig()
        lanes = config.lanes
        // Above every number this phone knows: given by the app, waiting in pending.jsonl, or dropped here before.
        let known = max(store.loadState(now: now, keepAside: false).lastNumber, store.shareBox.highestNumber(),
                        store.pending.all().map(\.context.number).max() ?? 0)
        let next = ContextLine.nextNumber(existingNotes: [], lastLogged: known)
        let first = Self.capture(number: next, shared: shared, link: link, why: "", laneID: nil, id: id, at: now, config: config)
        if let dropped = try? store.shareBox.drop(first, at: now, id: id) {
            name = dropped
            number = next
        } else {
            number = reminders.write(first, config: config, now: now) ? next : nil
            finished = true             // nothing more can be corrected: there is no file to replace
        }
    }

    /// When the sheet closes, by itself or with its button. What was added replaces the first drop under the same
    /// name; then the reminder is written if Reminders allows it, and the drop is marked so the app does not write it again.
    func finish(now: Date = Date()) {
        guard !finished, let number, let name else { return }
        finished = true
        let final = Self.capture(number: number, shared: shared, link: link, why: why, laneID: laneID, id: id, at: at, config: config)
        _ = try? store.shareBox.drop(final, at: at, id: id)
        if reminders.write(final, config: config, now: now) { store.shareBox.markSaved(name: name) }
    }

    /// A thought leads and what was shared follows it. A bare link goes to the watch list, anything else to the
    /// inbox, a touched chip to its lane (D69). The link is in the link field and in the text (D50).
    private static func capture(number: Int, shared: String, link: String?, why: String, laneID: String?,
                                id: String, at: Date, config: Config) -> PendingCapture {
        let thought = why.trimmingCharacters(in: .whitespacesAndNewlines)
        let text = thought.isEmpty ? shared : "\(thought) · \(shared)"
        let destination = laneID.map { Destination.lane(id: $0) }
            ?? Filing.destination(text: text, source: .phone, headingToBundleID: nil, config: config)
        // Only a web link goes into the reminder's link field; anything else that was shared stays as text.
        let web = LinkDetector.webLink(link) ?? LinkDetector.webLink(shared)
        return PendingCapture(id: id, text: text, url: web?.absoluteString,
                              context: TicketContext(number: number, at: at, source: .phone, lane: nil, headingTo: nil),
                              destination: destination)
    }
}
