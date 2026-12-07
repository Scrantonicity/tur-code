import SwiftUI
import TurCore

/// The sheet over another app, after "טור" was touched in its share menu. The number is already given. Untouched, the
/// sheet closes by itself and asks nothing; a touch keeps it open until "סיום" (H14, D85).
struct ShareSheet: View {
    @ObservedObject var ticket: ShareTicket
    let grow: () -> Void                // the keyboard is coming: the sheet needs its full height
    let close: () -> Void
    @State private var touched = false
    @FocusState private var typing: Bool
    @Environment(\.accessibilityVoiceOverEnabled) private var readAloud

    static let notSavedLine = "הפתק לא נשמר. אפשר לנסות שוב"

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let number = ticket.number {
                Text(verbatim: "קיבל מספר " + String(format: "%03d", number)).font(Theme.headline(56))
                Text(verbatim: ticket.shared)
                    .font(.system(size: 16, weight: .medium, design: .monospaced))
                    .foregroundStyle(Theme.paperInk2)
                    .lineLimit(1).truncationMode(.tail)
                    .padding(.top, 8).padding(.bottom, 20)
                TextField("למה? לא חובה", text: $ticket.why)
                    .modifier(FieldBox())
                    .focused($typing)
                    .submitLabel(.done)
                    .onSubmit(close)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(ticket.lanes) { lane in
                            Button {
                                ticket.laneID = ticket.laneID == lane.id ? nil : lane.id
                            } label: {
                                LaneLabel(name: lane.name, hex: lane.colorHex)
                            }
                            .buttonStyle(ChipLook(on: ticket.laneID == lane.id, small: true))
                        }
                    }
                }
                .padding(.top, 12).padding(.bottom, 20)
                Button("סיום", action: close).buttonStyle(TurButton(filled: true))
            } else {
                Text(Self.notSavedLine).font(Theme.body(17, bold: true)).padding(.bottom, 20)
                Button("לסגור", action: close).buttonStyle(TurButton())
            }
        }
        .padding(.horizontal, 20).padding(.top, 32).padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.paper)
        .foregroundStyle(Theme.ink)
        .environment(\.layoutDirection, .rightToLeft)
        .preferredColorScheme(.light)
        .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { _ in touched = true })     // a tap or a drag
        .onChange(of: typing) { _, now in
            if now {
                touched = true
                grow()
            }
        }
        .task {
            guard ticket.number != nil else { return }
            try? await Task.sleep(for: .seconds(2.5))
            if !touched, !readAloud { close() }      // read aloud, the sheet takes longer than that: it stays
        }
    }
}
