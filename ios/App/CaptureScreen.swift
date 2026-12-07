import SwiftUI
import TurCore

/// Capture: one field with the keyboard up, and the number the ticket will get on the board. The ticket prints from
/// under the board and the field comes back empty (D85). `firstRun`: the first run's last step, the same field under
/// its own question; `close` is then called once the first ticket was printed.
struct CaptureScreen: View {
    @EnvironmentObject private var model: Model
    var firstRun = false
    var close: () -> Void
    @State var text = Snapshot.draft
    @State var printed: PrintedTicket?
    @State private var notSaved = false
    @FocusState private var typing: Bool
    @Environment(\.accessibilityReduceMotion) private var still

    static let notSavedLine = "הפתק לא נשמר. הוא עדיין כאן, ואפשר לנסות שוב"

    var body: some View {
        let number = printed?.number ?? model.nextNumber
        Page {
            if firstRun {
                StepLine(step: 3)
            } else {
                Button(action: close) {
                    Image(systemName: "xmark").font(.system(size: 20)).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("לסגור")
                .padding(.trailing, -10).frame(maxWidth: .infinity, alignment: .trailing)
            }
            // The board's number goes off and on when a ticket takes it (DESIGN.md, Motion: 300 ms).
            Board(number: number).id(number).transition(.opacity).zIndex(1)
            Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .top) {
                    if let printed {
                        TicketView(ticket: printed).padding(.top, -28)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
            ZStack(alignment: .bottomLeading) {
                question.opacity(printed == nil ? 1 : 0).allowsHitTesting(printed == nil).accessibilityHidden(printed != nil)
                if let printed {
                    Text(verbatim: "קיבל מספר " + String(format: "%03d", printed.number)).font(Theme.headline(56))
                }
            }
        }
        .animation(still ? nil : .easeInOut(duration: 0.3), value: number)
        .contentShape(Rectangle())
        .onTapGesture { if printed != nil { finish() } }       // any touch skips the ticket
        .defaultFocus($typing, true)
        .onAppear { typing = true }
        .onChange(of: text) { old, new in
            if printed != nil, !new.isEmpty { finish() }       // so does the next thought
            // The field grows with the text, so Return adds a line at the end. That is the key: it takes the number,
            // with the word as the keyboard corrected it.
            if new.last?.isNewline == true, old.last?.isNewline != true {
                let typed = String(new.dropLast())
                text = typed
                take(typed)
            }
        }
        .task(id: printed) {
            // 450 ms to print, then it stays: 0.9 s, and 6 s for the first ticket ever (DESIGN.md, Motion).
            guard let shown = printed, !model.snapshot else { return }
            try? await Task.sleep(for: .seconds(0.45 + (firstRun ? 6 : 0.9)))
            if !Task.isCancelled, printed == shown { finish() }
        }
    }

    @ViewBuilder
    private var question: some View {
        let title = firstRun ? "מה מחכה בראש עכשיו?" : "מה בוער?"
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(Theme.headline(firstRun ? 48 : 56)).fixedSize(horizontal: false, vertical: true)
            if firstRun {
                Text("דבר אחד אמיתי. הוא מקבל מספר ומחכה, ולא הולך לאיבוד.")
                    .font(Theme.body(17)).lineSpacing(4).foregroundStyle(Theme.ink2).padding(.top, 8)
                    .fixedSize(horizontal: false, vertical: true)
            }
            TextField("", text: $text, axis: .vertical)
                .lineLimit(1...4)
                .focused($typing)
                .submitLabel(.done)
                .accessibilityLabel(title)
                .modifier(FieldBox(ring: true))
                .padding(.top, firstRun ? 16 : 12)
            if notSaved { Text(Self.notSavedLine).font(Theme.body(16, bold: true)).padding(.top, 8) }
            Button("לקחת מספר") { take(text) }.buttonStyle(TurButton(filled: true))
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .padding(.top, 12)
        }
    }

    private func take(_ raw: String) {
        guard printed == nil else { return }
        let wanted = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        switch model.capture(wanted, source: .phone) {
        case .empty: break
        case .notSaved: notSaved = true              // the field keeps the text
        case .number(let number):
            notSaved = false
            text = ""
            let destination = Filing.destination(text: wanted, source: .phone, headingToBundleID: nil, config: model.config)
            let ticket = PrintedTicket(number: number, text: wanted, list: Filing.listName(for: destination, config: model.config))
            // The printed ticket can be switched off in the settings the Mac and the phone share.
            guard model.config.capture.ticketAnimation else { return finish() }
            withAnimation(still ? nil : Theme.curve(0.45)) { printed = ticket }
        }
    }

    private func finish() {
        withAnimation(still ? nil : Theme.curve(0.18)) { printed = nil }
        if firstRun { close() }
    }
}
