import EventKit
import SwiftUI
import TurCore

/// One question about this phone, its answer, and what was seen.
struct ProbeLine: Identifiable, Sendable {
    let id: String      // the name on the screen
    var ok: Bool?       // nil: not asked yet
    var detail = ""

    var answer: String {
        switch ok {
        case nil: "\(id): עוד לא נבדק"
        case true?: "\(id): כן"
        case false?: "\(id): לא"
        }
    }
    var text: String { detail.isEmpty ? answer : "\(answer) (\(detail))" }
}

/// The lines' names, as the screen shows them.
private enum Name {
    static let fonts = "גופנים", group = "התיקייה של טור בטלפון", cloud = "התיקייה ב-iCloud", reminders = "Reminders"
}

/// What the first build is for: it asks this phone the questions no simulator answers (spec section 12, T1 to T4).
/// Later it is the "מצב המערכת" row of the settings.
@MainActor @Observable
final class Probe {
    private(set) var lines = [Name.fonts, Name.group, Name.cloud, Name.reminders].map { ProbeLine(id: $0) }
    private(set) var changes = 0
    private(set) var busy = false

    /// With TUR_SNAPSHOT set the screen shows made-up answers and touches no file, no Reminders and no permission.
    private let snapshot = Snapshot.on
    private let adapter = Reminders()
    private let inbox = Capture().inboxList

    init() {
        guard snapshot else { return }
        lines = [ProbeLine(id: Name.fonts, ok: true),
                 ProbeLine(id: Name.group, ok: true, detail: "בתוך \(Paths.group)"),
                 ProbeLine(id: Name.cloud, ok: true, detail: "probe-iphone.txt: 2026-01-01T09:00:00Z; probe-mac.txt: 09:02"),
                 ProbeLine(id: Name.reminders)]
    }

    var changesLine: String { "שינויים ב-Reminders מאז הפתיחה: \(changes)" }
    var text: String { (lines.map(\.text) + [changesLine]).joined(separator: "\n") }

    /// The three questions that show no prompt. Asked again each time tur comes to the front.
    func run() async {
        guard !snapshot else { return }
        set(probeFonts())
        set(probeGroup())
        set(await Task.detached { probeCloud() }.value)
    }

    /// Reminders shows the system's prompt the first time, so this runs only from its button.
    func checkReminders() async {
        guard !snapshot, !busy else { return }
        busy = true
        defer { busy = false }
        guard await adapter.requestAccess() else { return set(ProbeLine(id: Name.reminders, ok: false, detail: "אין הרשאה")) }
        let lists = EKEventStore().calendars(for: .reminder)
        let found = lists.contains { $0.title == inbox }
        let title = "בדיקת טור", notes = "שורת הערות של הבדיקה", link = "https://example.com/tur"
        do {
            try adapter.add(title: title, url: link, notes: notes, list: inbox)
            guard let back = await adapter.open(in: [inbox]).first(where: { $0.title == title }) else {
                return set(ProbeLine(id: Name.reminders, ok: false, detail: "התזכורת נכתבה ולא נקראה חזרה"))
            }
            try adapter.complete(id: back.id)
            let seen = ["\(lists.count) רשימות",
                        found ? "\(inbox) נמצאה" : "\(inbox) לא נמצאה ונוצרה",
                        back.notes == notes ? "ההערות חזרו" : "ההערות לא חזרו",
                        back.url == link ? "הקישור חזר" : "הקישור לא חזר",
                        "התזכורת סומנה"]
            set(ProbeLine(id: Name.reminders, ok: found && back.notes == notes && back.url == link, detail: seen.joined(separator: "; ")))
        } catch {
            set(ProbeLine(id: Name.reminders, ok: false, detail: error.localizedDescription))
        }
    }

    func changed() { changes += 1 }

    private func set(_ line: ProbeLine) {
        if let at = lines.firstIndex(where: { $0.id == line.id }) { lines[at] = line }
    }
}

private func probeFonts() -> ProbeLine {
    let missing = ["Karantina-Bold", "IBMPlexSansHebrew-Regular", "Doto-Black"].filter { UIFont(name: $0, size: 17) == nil }
    guard !missing.isEmpty else { return ProbeLine(id: Name.fonts, ok: true) }
    let present = ["Karantina", "IBM Plex Sans Hebrew", "Doto"].flatMap { UIFont.fontNames(forFamilyName: $0) }
    return ProbeLine(id: Name.fonts, ok: false,
                     detail: "חסרים: \(missing.joined(separator: ", ")); נמצאו: \(present.joined(separator: ", "))")
}

private func probeGroup() -> ProbeLine {
    let file = Paths.home.appendingPathComponent("probe.txt")
    do {
        try FileManager.default.createDirectory(at: Paths.home, withIntermediateDirectories: true)
        try "tur".write(to: file, atomically: true, encoding: .utf8)
        let back = try String(contentsOf: file, encoding: .utf8)
        let inGroup = Paths.groupFolder != nil
        return ProbeLine(id: Name.group, ok: inGroup && back == "tur",
                         detail: inGroup ? "בתוך \(Paths.group)" : "מחוץ לקבוצה, ב-Application Support")
    } catch {
        return ProbeLine(id: Name.group, ok: false, detail: error.localizedDescription)
    }
}

/// Writes this phone's file into the shared folder and lists what is there, each file with its first line,
/// so a file the Mac wrote shows. Off the main thread: the first look at iCloud can take seconds.
private func probeCloud() -> ProbeLine {
    guard let folder = Paths.shared() else {
        return ProbeLine(id: Name.cloud, ok: false, detail: "iCloud כבוי, או שהתיקייה לא נפתחה")
    }
    let files = FileManager.default
    do {
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        try Date().formatted(.iso8601).write(to: folder.appendingPathComponent("probe-iphone.txt"), atomically: true, encoding: .utf8)
        let seen = try files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).map { file -> String in
            let name = file.lastPathComponent
            if name.hasPrefix("."), name.hasSuffix(".icloud") {   // a file that has not come down yet
                let real = String(name.dropFirst().dropLast(".icloud".count))
                try? files.startDownloadingUbiquitousItem(at: folder.appendingPathComponent(real))
                return "\(real): בדרך"
            }
            let first = (try? String(contentsOf: file, encoding: .utf8))?.split(separator: "\n").first.map(String.init)
            return "\(name): \(first ?? "לא נקרא")"
        }
        return ProbeLine(id: Name.cloud, ok: true, detail: seen.sorted().joined(separator: "; "))
    } catch {
        return ProbeLine(id: Name.cloud, ok: false, detail: error.localizedDescription)
    }
}

struct ProbeView: View {
    @State private var probe = Probe()
    @State private var copied = false
    @Environment(\.scenePhase) private var phase

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(probe.lines) { line in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(line.answer)
                            if !line.detail.isEmpty {
                                Text(line.detail).font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }
                    Text(probe.changesLine)
                }
                Section {
                    Button("לבדוק את Reminders") { Task { await probe.checkReminders() } }
                        .disabled(probe.busy)
                    Button("לבדוק שוב") { Task { await probe.run() } }
                    Button(copied ? "הועתק" : "להעתיק") {
                        UIPasteboard.general.string = probe.text
                        copied = true
                    }
                }
            }
            .navigationTitle("מצב המערכת")
        }
        .onChange(of: phase, initial: true) { _, now in
            if now == .active { Task { await probe.run() } }
        }
        .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged)) { _ in probe.changed() }
    }
}
