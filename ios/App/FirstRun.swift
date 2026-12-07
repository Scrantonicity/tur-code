import SwiftUI
import TurCore

/// Where the first run stands: "2 מתוך 3".
struct StepLine: View {
    let step: Int
    var body: some View {
        Text("\(step) מתוך 3").font(Theme.body(16)).foregroundStyle(Theme.paperInk2).padding(.top, 4).padding(.bottom, 12)
    }
}

/// The first run: three steps, each with one thing to do. What the head jumps between (each answer is a lane), the
/// one permission just before it is used, and the first real ticket. `done` is called after that ticket was printed.
struct FirstRun: View {
    @EnvironmentObject private var model: Model
    @State var step = 1
    @State var picked: Set<String> = []
    var done: () -> Void
    @State private var other = ""
    @State private var asking = false          // the system's window is open

    private static let ideas = ["לימודים", "עבודה", "פרויקט", "אישי", "הבית", "כתיבה"]
    private static let counts = ["תחום אחד", "שני תחומים", "שלושה תחומים", "ארבעה תחומים", "חמישה תחומים", "שישה תחומים"]

    /// What is chosen on the first step, with the colour each will get.
    private var chosen: [(name: String, hex: String)] {
        let typed = other.trimmingCharacters(in: .whitespacesAndNewlines)
        let names = Self.ideas.filter(picked.contains)
        return (names + (typed.isEmpty || names.contains(typed) ? [] : [typed])).prefix(Lane.swatches.count).enumerated()
            .map { ($1, Lane.swatches[$0]) }
    }

    var body: some View {
        switch step {
        case 1: lanesStep
        case 2: remindersStep
        default: CaptureScreen(firstRun: true, close: done)
        }
    }

    private func head(_ title: String, _ why: String, turi: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .bottom, spacing: 12) {
                Text(title).font(Theme.headline(56)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if turi, model.config.look.turi { TuriView(name: "calm", height: 79) }
            }
            Text(why).font(Theme.body(17)).lineSpacing(4).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
        }
    }

    // 1: what the head jumps between. Each answer becomes a lane.
    private var lanesStep: some View {
        let chosen = chosen
        return Page {
            StepLine(step: 1)
            head("בין מה למה הראש קופץ?", "כל דבר שבוחרים הוא תחום: דבר אחד שעובדים עליו. אפשר לשנות אחר כך.", turi: true)
            Spacer(minLength: 24)
            Flow {
                ForEach(Self.ideas, id: \.self) { idea in
                    let hex = chosen.first { $0.name == idea }?.hex
                    Button { if picked.remove(idea) == nil { picked.insert(idea) } } label: { LaneLabel(name: idea, hex: hex) }
                        .buttonStyle(ChipLook(on: hex != nil))
                        .accessibilityAddTraits(hex == nil ? [] : .isSelected)
                }
                TextField("משהו אחר", text: $other).submitLabel(.done).modifier(FieldBox(height: 48)).frame(width: 108)
            }
            .padding(.bottom, 24)
            Button(chosen.isEmpty ? "בוחרים תחום אחד לפחות" : "הלאה, עם " + Self.counts[chosen.count - 1]) {
                model.config.lanes = chosen.map { Lane(id: UUID().uuidString, name: $0.name, colorHex: $0.hex) }
                model.saveConfig()
                // A step that would open nothing is not shown: Reminders was answered on this phone before.
                step = model.snapshot || model.reminders.undecided ? 2 : 3
                if step == 3 { Task { await model.setUpLists() } }
            }
            .buttonStyle(TurButton(filled: true)).disabled(chosen.isEmpty)
        }
    }

    // 2: the one permission, just before it is used. The system's own window opens only from this button.
    private var remindersStep: some View {
        Page {
            StepLine(step: 2)
            head("רשות אחת: Reminders", "הפתקים נשמרים ב-Reminders של אפל. ככה הם גם במק, ונשארים גם אם טור נמחק.")
            VStack(alignment: .leading, spacing: 12) {
                fact("checkmark", "טור מוסיף פתקים לרשימות משלו, ומעביר ביניהן")
                fact("xmark", "טור לא קורא רשימות אחרות, הודעות או קבצים")
            }
            .padding(.top, 24)
            Spacer(minLength: 24)
            Button("לפתוח את החלון של iOS") {
                asking = true
                Task {
                    await model.allowReminders()
                    asking = false
                    step = 3
                }
            }
            .buttonStyle(TurButton(filled: true)).disabled(asking)
            Text("מי שמסרב: טור עובד, והפתקים מחכים בטלפון")
                .font(Theme.body(16)).foregroundStyle(Theme.paperInk2).multilineTextAlignment(.center)
                .frame(maxWidth: .infinity).padding(.top, 12)
        }
    }

    private func fact(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: icon).font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.paperInk2).frame(width: 20)
                .accessibilityHidden(true)
            Text(text).font(Theme.body(17)).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
        }
    }
}
