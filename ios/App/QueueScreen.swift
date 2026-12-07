import SwiftUI
import TurCore

/// מחכים: every open ticket of tur's lists. The inbox first, each ticket in it with the lanes to file it to in one
/// tap; then each lane; then the watch list. A swipe crosses a ticket off, a tap opens its link, pulling down reads
/// Reminders again. It keeps no copy: the rows are what Reminders holds, and what still waits on the phone.
struct QueueScreen: View {
    @EnvironmentObject private var model: Model
    var newTicket: () -> Void                              // the empty screen's one action
    @State private var waiting: [Reminders.Item] = []      // taken, and not in Reminders yet
    @Environment(\.openURL) private var openURL
    @Environment(\.accentHex) private var accent

    private static let swipe = "swipe"                     // the line that says a swipe crosses off, said once (D85)
    private static let downLine = "אין גישה ל-Reminders כרגע. פתקים חדשים נשמרים בטלפון, ויעברו לשם לבד"

    private struct Part: Identifiable {
        let id: String
        let name: String
        var hex: String?
        var icon: String?
        var inbox = false
        var tickets: [Reminders.Item] = []
    }

    /// The parts that hold something, each with its tickets, the newest first. A list is shown once.
    private var parts: [Part] {
        let all = model.items + waiting, capture = model.config.capture
        var shown: Set<String> = []
        return ([(Part(id: "inbox", name: capture.inboxList, icon: "tray", inbox: true), capture.inboxList)]
                + model.config.lanes.map { (Part(id: $0.id, name: $0.name, hex: $0.colorHex), $0.list) }
                + [(Part(id: "watch", name: capture.watchList, icon: "link"), capture.watchList)])
            .compactMap { part, list in
                guard shown.insert(list).inserted else { return nil }
                var part = part
                part.tickets = all.filter { $0.list == list }.sorted { ($0.created ?? .distantPast) > ($1.created ?? .distantPast) }
                return part.tickets.isEmpty ? nil : part
            }
    }

    var body: some View {
        let parts = parts
        Group {
            if parts.isEmpty { empty } else { list(parts) }
        }
        .onAppear { waiting = model.waiting() }
        .onReceive(model.objectWillChange) { _ in waiting = model.waiting() }
        .onDisappear { if !parts.isEmpty { model.markSeen(Self.swipe) } }
    }

    private func list(_ parts: [Part]) -> some View {
        let count = parts.reduce(0) { $0 + $1.tickets.count }
        return List {
            Group {
                HStack(alignment: .lastTextBaseline, spacing: 12) {
                    Text("מחכים").font(Theme.headline(56))
                    Text(count == 1 ? "פתק אחד" : "\(count) פתקים").font(Theme.body(16)).foregroundStyle(Theme.paperInk2)
                }
                .padding(.top, 8)
                if noAccess { down }
                ForEach(parts) { part in
                    HStack(spacing: 8) {
                        if let hex = part.hex { Dot(hex: hex) }
                        if let icon = part.icon { Image(systemName: icon).font(.system(size: 16)).accessibilityHidden(true) }
                        Text(part.name)
                    }
                    .font(Theme.body(16, bold: true)).foregroundStyle(Theme.paperInk2)
                    .frame(height: 28).padding(.top, 20)
                    .accessibilityAddTraits(.isHeader)
                    ForEach(part.tickets, id: \.id) { ticket in
                        let held = !ticket.id.hasPrefix(Model.waitingID)         // Reminders holds it, so it can be moved
                        row(ticket, filing: part.inbox && held)
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                if held {
                                    Button {
                                        model.done(ticket)
                                        model.markSeen(Self.swipe)
                                    } label: { Label("נעשה", systemImage: "checkmark") }
                                        .tint(Theme.onWall(accent) == Theme.wallFg ? Color(hex: accent) : Theme.ink)   // the system's label is light
                                }
                            }
                        if ticket.id == parts.first?.tickets.first?.id, model.unseen(Self.swipe) {
                            Text("החלקה מסמנת שנעשה").font(Theme.body(16)).foregroundStyle(Theme.paperInk2)
                                .padding(.leading, 56).padding(.bottom, 8)
                        }
                    }
                }
            }
            .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
            .listRowSeparator(.hidden)
            .listRowBackground(Theme.paper)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 1)
        .refreshable { await model.sync() }
    }

    /// One ticket: its number and its title, and under an inbox ticket the lanes, each one tap away.
    private func row(_ ticket: Reminders.Item, filing: Bool) -> some View {
        let link = LinkDetector.webLink(ticket.url) ?? LinkDetector.firstWebLink(in: ticket.title)   // a web link only: the field is not tur's alone to write
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Stub(number: ContextLine.number(in: ticket.notes)).frame(width: 44, alignment: .leading)
                if LinkDetector.isBareLink(ticket.title) {
                    Text(verbatim: Self.address(ticket.title)).font(.system(size: 16, weight: .medium, design: .monospaced))
                        .lineLimit(1).truncationMode(.tail)
                } else {
                    Text(ticket.title).font(Theme.medium(17)).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 48)
            .contentShape(Rectangle())
            .onTapGesture { if let link { openURL(link) } }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(link == nil ? [] : .isLink)
            if filing {
                Flow {
                    ForEach(model.config.lanes) { lane in
                        Button { model.file(ticket, to: lane) } label: { LaneLabel(name: lane.name, hex: lane.colorHex) }
                            .buttonStyle(ChipLook(small: true))
                            .accessibilityLabel("לתייק ב" + lane.name)
                    }
                }
                .padding(.leading, 56).padding(.top, 4).padding(.bottom, 12)
            }
        }
    }

    /// A link as a row shows it: the address without its scheme.
    private static func address(_ link: String) -> String {
        var shown = link.trimmingCharacters(in: .whitespacesAndNewlines)
        for start in ["https://", "http://", "www."] where shown.hasPrefix(start) { shown.removeFirst(start.count) }
        return shown
    }

    /// Reminders is not open to tur, or failed. Said also when nothing waits: the tickets from the Mac are there.
    private var noAccess: Bool { model.remindersDown || (!model.snapshot && !model.reminders.granted) }

    /// Reminders is refused, or failed: the tickets have their numbers and wait on the phone. One line and one action.
    private var down: some View {
        let ask = model.reminders.undecided                 // the system's window can still open
        return VStack(alignment: .leading, spacing: 12) {
            Text(Self.downLine).font(Theme.body(16)).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
            Button(ask ? "לפתוח את החלון של iOS" : "לפתוח את ההגדרות של iOS") {
                if ask {
                    Task { await model.allowReminders() }
                } else if let settings = URL(string: UIApplication.openSettingsURLString) {
                    openURL(settings)
                }
            }
            .buttonStyle(TurButton())
        }
        .padding(.top, 16)
    }

    /// Nothing waits: one line and one action.
    private var empty: some View {
        Page {
            Spacer(minLength: 24)
            if model.config.look.turi { TuriView(name: "calm", height: 96) }
            Text("שום דבר לא מחכה").font(Theme.headline(56)).padding(.top, 16)
            Text("כל פתק שנשמר, מהמק או מהטלפון, מחכה כאן עד שמטפלים בו.")
                .font(Theme.body(17)).lineSpacing(4).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
            if noAccess { down }
            Spacer(minLength: 24)
            Button("פתק חדש", action: newTicket).buttonStyle(TurButton(filled: true))
        }
    }
}
