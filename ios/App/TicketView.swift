import SwiftUI
import TurCore

/// A ticket that was just taken, for the moment it is on the screen.
struct PrintedTicket: Equatable {
    let number: Int
    let text: String
    let list: String            // the Reminders list it waits in
    var at = Date()
}

/// The paper edge of the ticket: a row of bites along the top and the bottom.
struct Perforated: Shape {
    var bite: CGFloat = 5

    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        let step = bite * 2.7
        var x = rect.minX + (rect.width.truncatingRemainder(dividingBy: step)) / 2 + step / 2
        while x < rect.maxX {
            for y in [rect.minY, rect.maxY] { path.addEllipse(in: CGRect(x: x - bite, y: y - bite, width: bite * 2, height: bite * 2)) }
            x += step
        }
        return path
    }
}

/// The ticket: the one object with a paper edge. Whose it is and when, the number, the text, where it waits.
/// On paper the number is ink; the lamp colour stays on the board.
struct TicketView: View {
    let ticket: PrintedTicket
    var tuck: CGFloat = 24                // how much of its top is under the board it comes out of
    private static let days = ["א׳", "ב׳", "ג׳", "ד׳", "ה׳", "ו׳", "ש׳"]

    var body: some View {
        let parts = Calendar.current.dateComponents([.weekday, .day, .month], from: ticket.at)
        VStack(spacing: 0) {
            HStack {
                Text("טור · " + ticket.list)
                Spacer()
                Text(ticket.at, format: .dateTime.hour().minute())
            }
            .padding(.bottom, 4)
            Text(String(format: "%03d", ticket.number)).font(Theme.number(54)).foregroundStyle(Theme.ink)
                .environment(\.layoutDirection, .leftToRight).padding(.top, 6).padding(.bottom, 2)
            Rectangle().fill(Theme.paperLine).frame(height: 1)
            Text(ticket.text).font(Theme.medium(17)).foregroundStyle(Theme.ink).lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 12)
            Rectangle().fill(Theme.paperLine).frame(height: 1)
            HStack {
                Text("מחכה ב" + ticket.list)
                Spacer()
                Text(verbatim: Self.days[((parts.weekday ?? 1) - 1) % 7] + " \(parts.day ?? 0).\(parts.month ?? 0)")
            }
            .padding(.top, 8)
        }
        .font(Theme.body(16, bold: true)).foregroundStyle(Theme.paperInk2).lineLimit(1)
        .padding(.horizontal, 16).padding(.top, 16 + tuck).padding(.bottom, 20)
        .frame(width: 244)
        .background(Theme.paper)
        .clipShape(Perforated(), style: FillStyle(eoFill: true))
        .shadow(color: Theme.shadow.opacity(0.32), radius: 18, y: 18)
        .rotationEffect(.degrees(3))             // in a right-to-left layout the turn is mirrored, as on the Mac
        .accessibilityElement(children: .combine)
    }
}
