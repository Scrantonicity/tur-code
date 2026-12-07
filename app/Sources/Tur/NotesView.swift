import AppKit
import SwiftUI
import TurCore

/// What the notes window holds: the notes as they are on disk, the one being written, and what Turi proposed for it.
/// A note is a Markdown file in the user's own folder; everything here goes through `NotesStore`, which never leaves that folder.
@MainActor
final class NotesDesk: ObservableObject {
    enum Shelf: Equatable { case all, folder(String), tag(String) }

    let store: NotesStore
    @Published var all: [Note] = []
    @Published var found: [Note] = []            // `all`, or what the search kept of it
    @Published var folders: [String] = []
    @Published var shelf = Shelf.all
    @Published var query = ""
    @Published var selected: String?             // the note in the editor
    @Published var drafting = false              // a new note in the editor, not on disk until something is written in it
    @Published var title = ""
    @Published var text = ""
    @Published var folder = ""
    @Published var notSaved = false              // the last save failed: the editor keeps the text and says so
    @Published var proposal: NoteProposal?       // a title, a folder and tags, until they are accepted or put away
    @Published var parts: [SplitProposal]?       // the note as separate tickets, until they are taken or put away
    @Published var busy: String?                 // the run that is out: "note" or "split"
    @Published var said: String?                 // Turi's one line: nothing to propose, why it could not, or what was taken
    var onSaved: (() -> Void)?                   // after the first save of a note that came from a ticket
    private var dirty = false
    private var base = ""                        // the note's text as it was last read from its file, or written to it
    private var pending: Task<Void, Never>?

    init(store: NotesStore) { self.store = store }

    /// The notes on the shelf that is chosen, newest first.
    var shown: [Note] {
        switch shelf {
        case .all: found
        case .folder(let name): found.filter { $0.folder == name || $0.folder.hasPrefix(name + "/") }
        case .tag(let tag): found.filter { $0.tags.contains(tag) }
        }
    }

    /// Every tag with the number of notes that carry it, the most used first.
    var tags: [(name: String, count: Int)] {
        var counts: [String: Int] = [:]
        for note in all { for tag in note.tags { counts[tag, default: 0] += 1 } }
        return counts.map { (name: $0.key, count: $0.value) }.sorted { ($1.count, $0.name) < ($0.count, $1.name) }
    }

    func count(in folder: String) -> Int { all.filter { $0.folder == folder || $0.folder.hasPrefix(folder + "/") }.count }

    /// The folder as it is now. A note that was changed elsewhere (another app, the iPhone) while nothing was typed here
    /// is shown as it is on disk.
    func reload() {
        all = store.all()
        folders = store.folders()
        search()
        if !dirty, let current = all.first(where: { $0.id == selected }), current.body != text {
            text = current.body
            base = current.body
        }
    }

    func search() {
        found = query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? all : store.search(query)
    }

    /// Something was typed: the note saves by itself a second after the typing stops.
    func touch() {
        dirty = true
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { self?.save() }
        }
    }

    /// Writes the note in the editor, now. Also before another note opens, when the window closes and when tur quits.
    /// A new note with nothing in it is not a file.
    func save() {
        pending?.cancel()
        pending = nil
        guard dirty, selected != nil || drafting else { return }
        let blank = (title + text).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        guard selected != nil || !blank else { return }
        do {
            // The file was changed elsewhere since it was read here: it is left as it is, and what was typed here
            // becomes a note of its own beside it. Neither text is lost.
            let changedElsewhere = store.all().first { $0.id == selected }.map { $0.body != base } ?? false
            // A title longer than a file's name can hold is cut for the name. All of it then opens the note's text,
            // so no word of it is lost when the name is cut.
            if !NoteText.holds(title), !text.hasPrefix(title) { text = title + "\n\n" + text }   // once, also when a save fails and is tried again
            let note = try store.save(title: title, body: text, folder: folder, replacing: changedElsewhere ? nil : selected)
            // A name another note holds got a number: the title shows it, or the file would be renamed at every save.
            // A title too long for a file's name was cut: the title shows what was kept, so nothing is left out unseen.
            if note.title != NoteText.fileName(for: title) || !NoteText.holds(title) { title = note.title }
            selected = note.id
            drafting = false
            dirty = false
            notSaved = false
            base = text
            reload()
            onSaved?()
            onSaved = nil
        } catch {
            notSaved = true
        }
    }

    /// Another note opens only once the one in the editor is on disk: a note that could not be saved stays, with
    /// what was typed in it and the line that says so.
    func open(_ note: Note) {
        save()
        guard !notSaved else { return }
        show(note)
    }

    private func show(_ note: Note?) {
        selected = note?.id
        drafting = false
        title = note?.title ?? ""
        text = note?.body ?? ""
        folder = note?.folder ?? ""
        base = text
        dirty = false
        notSaved = false
        onSaved = nil                            // it belongs to the note that was in the editor, never to the next one
        proposal = nil
        parts = nil
        said = nil
    }

    /// "הערה חדשה": an empty note in the folder that is chosen. `title` and `text`: what it starts with, when it comes from a ticket.
    /// False when the note in the editor could not be saved: it stays, and no new one opens.
    @discardableResult
    func new(title: String = "", text: String = "") -> Bool {
        save()
        guard !notSaved else { return false }
        show(nil)
        drafting = true
        self.title = title
        self.text = text
        if case .folder(let name) = shelf { folder = name }
        if !(title + text).isEmpty { dirty = true }
        return true
    }

    /// Into `.trash` under the notes' folder: nothing is erased.
    func delete() {
        save()                                   // the trash gets the note as it was typed
        if let id = selected {
            do { try store.delete(id: id) } catch { return notSaved = true }
        }
        reload()
        show(shown.first)
    }

    func move(to folder: String) {
        self.folder = folder
        dirty = true
        save()
    }

    func makeFolder(_ name: String) {
        guard let made = try? store.makeFolder(name.trimmingCharacters(in: .whitespacesAndNewlines)) else { return }
        reload()
        shelf = .folder(made)
    }

    /// "לבקש מטורי כותרת, תגיות ותיקייה": one run, on the note's own text and the folders and tags there are. Only shown.
    func propose(with model: AppModel) {
        save()
        busy = "note"
        said = nil
        Task {
            do {
                if let found = try await model.proposeNote(text, folders: folders, tags: tags.map(\.name)) { proposal = found } else { said = AppModel.nothingLine }
            } catch {
                said = model.line(for: error)
            }
            busy = nil
        }
    }

    /// "לקבל את ההצעה": the title and the folder as proposed, and the tags the text does not have yet on a line at its end.
    func accept() {
        guard let proposal else { return }
        if let title = proposal.title { self.title = title }
        if let folder = proposal.folder { self.folder = folder }
        let fresh = proposal.tags.filter { !NoteText.tags(in: text).contains($0) }
        if !fresh.isEmpty { text += (text.isEmpty ? "" : "\n\n") + fresh.map { "#" + $0 }.joined(separator: " ") }
        self.proposal = nil
        dirty = true
        save()
    }

    /// "לפרק לפתקים": one run. The note stays as it is; what comes back is rows to tick.
    func split(with model: AppModel) {
        save()
        busy = "split"
        said = nil
        Task {
            do {
                let found = try await model.proposeSplit(text)
                if found.isEmpty { said = AppModel.nothingLine } else { parts = found }
            } catch {
                said = model.line(for: error)
            }
            busy = nil
        }
    }

    func take(_ found: [SplitProposal], with model: AppModel) {
        let ticked = found.filter(\.on).count
        let numbers = model.capture(split: found)
        parts = nil
        said = numbers.count < ticked ? AppModel.notSavedLine : (numbers.count == 1 ? "פתק אחד נשמר" : "\(numbers.count) פתקים נשמרו")
    }
}

extension AppModel {
    /// Where the long notes live: the folder the user chose, or `tur` in iCloud Drive when the Mac has it, or in Documents.
    var notesRoot: URL {
        if let chosen = state.notesFolder { return URL(fileURLWithPath: chosen) }
        let home = FileManager.default.homeDirectoryForCurrentUser
        let cloud = home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")
        return (FileManager.default.fileExists(atPath: cloud.path) ? cloud : home.appendingPathComponent("Documents")).appendingPathComponent("tur")
    }

    /// The place in words, left to right.
    var notesPlace: String {
        let path = notesRoot.path
        if let cloud = path.range(of: "/Library/Mobile Documents/com~apple~CloudDocs/") { return "\u{200E}iCloud Drive/" + path[cloud.upperBound...] }
        return "\u{200E}" + (path as NSString).abbreviatingWithTildeInPath
    }

    /// "להציג בתיקייה". The folder is made first when it is not there yet, so there is something to show.
    func showNotesFolder() {
        guard !dryRun else { return }
        try? FileManager.default.createDirectory(at: notesRoot, withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([notesRoot])
    }

    /// Another folder for the notes. The files stay where they are: the user moves them, or not.
    func chooseNotesFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "לבחור תיקייה"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        windows.close("notes")                       // an open window holds the folder it was opened on
        state.notesFolder = url.path
        saveState()
    }
}

/// Plain text that is written from the right, with its tags a shade quieter. SwiftUI's own editor keeps a left-to-right caret.
struct RTLTextEditor: NSViewRepresentable {
    @Binding var text: String
    var size: CGFloat = 15.5

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        scroll.autohidesScrollers = true
        guard let view = scroll.documentView as? NSTextView else { return scroll }
        view.delegate = context.coordinator
        view.isRichText = false
        view.drawsBackground = false
        view.allowsUndo = true
        view.isAutomaticQuoteSubstitutionEnabled = false         // a note is a Markdown file: what is typed is what is saved
        view.isAutomaticDashSubstitutionEnabled = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.typingAttributes = attributes
        view.string = text
        style(view)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let view = scroll.documentView as? NSTextView, view.string != text else { return }
        view.string = text
        style(view)
    }

    private var attributes: [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .right
        paragraph.baseWritingDirection = .rightToLeft
        paragraph.lineSpacing = size * 0.45
        return [.font: NSFont(name: "IBMPlexSansHebrew-Regular", size: size) ?? .systemFont(ofSize: size),
                .foregroundColor: NSColor(Theme.ink), .paragraphStyle: paragraph]
    }

    // ponytail: the whole text is styled again at every change. Style only the edited paragraph if a long note types slowly.
    fileprivate func style(_ view: NSTextView) {
        guard let storage = view.textStorage else { return }
        let whole = NSRange(location: 0, length: storage.length)
        storage.beginEditing()
        storage.setAttributes(attributes, range: whole)
        for tag in (try? NSRegularExpression(pattern: "#[\\p{L}\\p{N}_-]+"))?.matches(in: storage.string, range: whole) ?? [] {
            storage.addAttribute(.foregroundColor, value: NSColor(Theme.paperInk2), range: tag.range)
        }
        storage.endEditing()
        view.typingAttributes = attributes
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: RTLTextEditor
        init(_ parent: RTLTextEditor) { self.parent = parent }

        func textDidChange(_ note: Notification) {
            guard let view = note.object as? NSTextView else { return }
            parent.text = view.string
            if !view.hasMarkedText() { parent.style(view) }       // a letter still being composed keeps its own marks
        }
    }
}

/// Long notes, called "הערות" on the screens (a "פתק" is a ticket): three columns on one paper. The folders and the tags, the list, and the writing.
/// What Turi proposes shows under the text only after it was asked for, and goes in with one click.
struct NotesView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var desk: NotesDesk
    @State private var naming: String?           // the new folder's name, while it is typed

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            side.frame(width: 184)
            Rectangle().fill(Theme.paperLine).frame(width: 1)
            if desk.all.isEmpty, !desk.drafting {
                empty
            } else {
                list.frame(width: 256)
                Rectangle().fill(Theme.paperLine).frame(width: 1)
                editor
            }
        }
        .frame(width: 900, height: 640, alignment: .topLeading)
        // Back in tur: the folder may have changed in Finder or on the iPhone meanwhile.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in desk.reload() }
    }

    // MARK: The side: everything, the folders, the tags

    private var side: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("הערות").font(Theme.headline(32)).padding(.horizontal, 8).padding(.top, 4).padding(.bottom, 16)
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    shelf("הכול", "doc.text", desk.all.count, .all)
                    if !desk.folders.isEmpty {
                        SectionLabel("תיקיות").padding(.horizontal, 8).padding(.top, 16).padding(.bottom, 4)
                        ForEach(desk.folders, id: \.self) { shelf($0, "folder", desk.count(in: $0), .folder($0)) }
                    }
                    if !desk.tags.isEmpty {
                        SectionLabel("תגיות").padding(.horizontal, 8).padding(.top, 16).padding(.bottom, 4)
                        ForEach(desk.tags, id: \.name) { shelf($0.name, "number", $0.count, .tag($0.name)) }
                    }
                }
            }
            if naming != nil {
                RTLTextField(placeholder: "שם התיקייה", text: Binding(get: { naming ?? "" }, set: { naming = $0 }), size: 13.5, autofocus: true) {
                    desk.makeFolder(naming ?? "")
                    naming = nil
                }
                .padding(.horizontal, 8).modifier(FieldBox(height: 32, radius: 8))
            } else {
                Button { naming = "" } label: { Label("תיקייה חדשה", systemImage: "plus").frame(maxWidth: .infinity, alignment: .leading) }
                    .buttonStyle(FilterChip(height: 32))
            }
        }
        .padding(.horizontal, 12).padding(.bottom, 16)
    }

    private func shelf(_ name: String, _ icon: String, _ count: Int, _ shelf: NotesDesk.Shelf) -> some View {
        Button { desk.shelf = shelf } label: {
            HStack(spacing: 6) {
                Image(systemName: icon).frame(width: 16)
                Text(name)
                Spacer(minLength: 4)
                if count > 0 { Text("\(count)").font(Theme.body(12)).foregroundStyle(Theme.paperInk2) }
            }
        }
        .buttonStyle(FilterChip(on: desk.shelf == shelf, height: 32))
        .accessibilityAddTraits(desk.shelf == shelf ? .isSelected : [])
    }

    // MARK: The list: a search over it, and the way to a new note under it

    private var list: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(Theme.paperInk2)
                RTLTextField(placeholder: "לחפש בהערות", text: Binding(get: { desk.query }, set: { desk.query = $0; desk.search() }), size: 13.5)
            }
            .padding(.horizontal, 12).modifier(FieldBox(height: 36)).padding(.bottom, 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(desk.shown) { note in row(note) }
                    if desk.shown.isEmpty, !desk.all.isEmpty { Text(desk.query.trimmingCharacters(in: .whitespaces).isEmpty ? "אין הערות כאן" : "אין הערה שמתאימה לחיפוש").font(Theme.body(13.5)).foregroundStyle(Theme.paperInk2).padding(12) }
                }
            }
            Button { desk.new() } label: { Label("הערה חדשה", systemImage: "plus").labelStyle(IconFirst()).frame(maxWidth: .infinity) }
                .buttonStyle(TurButton(small: true, quiet: true))
        }
        .padding(.horizontal, 16).padding(.bottom, 16)
    }

    private func row(_ note: Note) -> some View {
        let first = note.body.split(whereSeparator: \.isNewline).first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        let on = note.id == desk.selected
        return Button { desk.open(note) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(note.title).font(Theme.body(14.5, bold: true)).lineLimit(1)
                if let first { Text(first).font(Theme.body(13)).foregroundStyle(Theme.ink2).lineLimit(1) }
                HStack(spacing: 12) {
                    if !note.folder.isEmpty { MetaChip(text: note.folder, icon: "folder") }
                    MetaChip(text: Self.when(note.modified), icon: "clock")
                }
                .padding(.top, 2)
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(on ? Theme.paper2 : .clear, in: RoundedRectangle(cornerRadius: 10))
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// When a note was last written, in a few words.
    static func when(_ date: Date, now: Date = Date()) -> String {
        let calendar = Calendar.current
        let minutes = Int(now.timeIntervalSince(date) / 60)
        if minutes < 1 { return "עכשיו" }
        if minutes < 60 { return "לפני \(minutes) דק׳" }
        if calendar.isDate(date, inSameDayAs: now) { return "היום" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) { return "אתמול" }
        return "ב-\(calendar.component(.day, from: date)).\(calendar.component(.month, from: date))"
    }

    // MARK: The writing: what can be done with the note, its title, its text, and Turi under it

    private var editor: some View {
        VStack(alignment: .leading, spacing: 0) {
            if desk.selected != nil || desk.drafting {
                tools.padding(.bottom, 8)
                RTLTextField(placeholder: "כותרת", text: Binding(get: { desk.title }, set: { desk.title = $0; desk.touch() }), size: 24, bold: true, autofocus: desk.drafting)
                    .frame(height: 34)
                RTLTextEditor(text: Binding(get: { desk.text }, set: { desk.text = $0; desk.touch() }))
                    .padding(.top, 12)
                if desk.notSaved { Text(AppModel.noteNotSavedLine).font(Theme.body(13, bold: true)).padding(.top, 8) }
                turi.padding(.top, 12)
            }
        }
        .padding(.horizontal, 40).padding(.bottom, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var tools: some View {
        HStack(spacing: 4) {
            Menu {
                ForEach(desk.folders.filter { $0 != desk.folder }, id: \.self) { name in Button(name) { desk.move(to: name) } }
                if !desk.folder.isEmpty { Button("בלי תיקייה") { desk.move(to: "") } }
            } label: { Label("להעביר לתיקייה", systemImage: "folder").modifier(ToolLook()) }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                .disabled(desk.folders.isEmpty)
            if model.assistantReady {
                Button { desk.split(with: model) } label: { Label(desk.busy == "split" ? "טורי מפרק…" : "לפרק לפתקים", systemImage: "list.bullet").modifier(ToolLook()) }
                    .buttonStyle(.plain).disabled(desk.busy != nil || model.assistantAtCap || desk.text.isEmpty)
            }
            Spacer(minLength: 0)
            Button { desk.delete() } label: { Label("להעביר לפח", systemImage: "trash").modifier(ToolLook()) }.buttonStyle(.plain)
        }
        .frame(height: 36)
        .padding(.horizontal, -8)
    }

    /// Under the text: the way to a proposal, then the proposal itself. Nothing changes until its own button.
    @ViewBuilder
    private var turi: some View {
        if let found = desk.proposal {
            TuriPanel(title: "טורי מציע", turi: model.config.look.turi) {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                    if let title = found.title { fact("כותרת") { Text(title).lineLimit(2) } }
                    if let folder = found.folder { fact("תיקייה") { Label(folder, systemImage: "folder").labelStyle(IconFirst()) } }
                    if !found.tags.isEmpty { fact("תגיות") { Text(found.tags.map { "#" + $0 }.joined(separator: " ")).lineLimit(2) } }
                }
                .font(Theme.medium(13.5))
                HStack(spacing: 8) {
                    Button("לקבל את ההצעה") { desk.accept() }.buttonStyle(TurButton(filled: true, small: true))
                    Button("לא עכשיו") { desk.proposal = nil }.buttonStyle(TurButton(small: true, quiet: true))
                }
                .padding(.top, 4)
            }
        } else if let found = desk.parts {
            let ticked = found.filter(\.on).count
            TuriPanel(title: "טורי מציע", small: found.count == 1 ? "פתק אחד" : "\(found.count) פתקים", turi: model.config.look.turi) {
                let rows = VStack(alignment: .leading, spacing: 0) {
                    ForEach(found.indices, id: \.self) { i in
                        ProposalRow(on: Binding(get: { desk.parts?[i].on ?? false }, set: { desk.parts?[i].on = $0 }), title: found[i].title) {
                            EmptyView()
                        } facts: {
                            if let lane = found[i].lane { MetaChip(text: lane.name, dot: lane.colorHex) } else {
                                MetaChip(text: model.config.capture.inboxList, icon: "tray")
                            }
                            if let due = found[i].due { MetaChip(text: DueWord.label(due), icon: "calendar") }
                        }
                    }
                }
                if found.count <= 3 { rows } else { ScrollView { rows }.frame(height: 200) }      // a few rows take their own height; many scroll
                HStack(spacing: 8) {
                    Button(ticked == 0 ? "לשמור פתקים" : (ticked == 1 ? "לשמור פתק אחד" : "לשמור \(ticked) פתקים")) { desk.take(found, with: model) }
                        .buttonStyle(TurButton(filled: true, small: true)).disabled(ticked == 0).opacity(ticked == 0 ? 0.4 : 1)
                    Button("לא עכשיו") { desk.parts = nil }.buttonStyle(TurButton(small: true, quiet: true))
                }
                .padding(.top, 4)
            }
        } else if model.assistantReady {
            VStack(alignment: .leading, spacing: 8) {
                // Turi's one line has a row of its own: beside the button a full sentence was cut.
                if let said = desk.said, desk.busy == nil {
                    Text(said).font(Theme.body(13)).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 12) {
                    if desk.busy == "note", model.config.look.turi { TuriView(name: "calm", height: 28) }
                    Button(desk.busy == "note" ? "טורי חושב…" : (model.assistantAtCap ? model.capLine : "לבקש מטורי כותרת, תגיות ותיקייה")) { desk.propose(with: model) }
                        .buttonStyle(TurButton(small: true, quiet: true))
                        .disabled(desk.busy != nil || model.assistantAtCap || desk.text.isEmpty)
                }
            }
        }
    }

    private func fact<Value: View>(_ name: String, @ViewBuilder value: () -> Value) -> some View {
        GridRow {
            Text(name).font(Theme.body(12.5)).foregroundStyle(Theme.paperInk2)
            value()
        }
    }

    /// No note yet: one line and one action.
    private var empty: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("מה שארוך מפתק נכתב כאן, כהערה: סיכום, רעיון, טיוטה. כל הערה היא קובץ בתיקייה שלך.")
                .font(Theme.body(17)).lineSpacing(4).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 420, alignment: .leading)
            Button { desk.new() } label: { Label("הערה חדשה", systemImage: "plus").labelStyle(IconFirst()).frame(minWidth: 136) }
                .buttonStyle(TurButton(filled: true))
        }
        .padding(.horizontal, 56).padding(.bottom, 64)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

/// A thing to do with the note in the editor: an icon and a word, with no box.
private struct ToolLook: ViewModifier {
    func body(content: Content) -> some View {
        content.labelStyle(IconFirst(gap: 4)).font(Theme.medium(12.5)).lineLimit(1).foregroundStyle(Theme.ink)
            .padding(.horizontal, 8).frame(minHeight: 28).contentShape(Rectangle())
    }
}
