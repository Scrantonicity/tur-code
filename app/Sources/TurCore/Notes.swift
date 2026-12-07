import Foundation

/// One Markdown file under the notes' root. `id` is its path under the root, `folder` the path of its directory ("" at the root),
/// `title` the file's name without `.md`, `body` its text.
public struct Note: Equatable, Sendable, Identifiable {
    public var id: String
    public var folder: String
    public var title: String
    public var body: String
    public var modified: Date

    public init(id: String, folder: String, title: String, body: String, modified: Date) {
        self.id = id
        self.folder = folder
        self.title = title
        self.body = body
        self.modified = modified
    }

    public var tags: [String] { NoteText.tags(in: body) }
}

/// What a new note starts with.
public struct NoteDraft: Equatable, Sendable {
    public var title: String
    public var body: String

    public init(title: String, body: String) {
        self.title = title
        self.body = body
    }
}

public enum NoteText {
    /// A tag is `#` followed by letters, digits, `_` or `-`. Each tag once, in the order of first use.
    public static func tags(in text: String) -> [String] {
        var tags: [String] = []
        var rest = text[...]
        while let hash = rest.firstIndex(of: "#") {
            rest = rest[rest.index(after: hash)...]
            let tag = String(rest.prefix { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" })
            if !tag.isEmpty, !tags.contains(tag) { tags.append(tag) }
        }
        return tags
    }

    /// The file's name for a title, without `.md`: no `:`, `-` for `/`, single spaces, and `הערה` when nothing is left.
    /// Dots at the start are dropped too: a file whose name starts with a dot is never listed, so the note would vanish.
    /// Only the start of a long title: a name may be 255 units long, the temporary file a save writes first adds
    /// some 45 to it, and a longer name made every save of the note fail.
    public static func fileName(for title: String) -> String {
        var kept = "", room = 200                   // in the units a file's name is counted in: a flag takes four
        for letter in clean(title).prefix(100) {
            room -= letter.utf16.count
            if room < 0 { break }
            kept.append(letter)
        }
        let name = kept.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? "הערה" : name
    }

    /// The file's name holds all of the title: nothing of it was left out for length.
    public static func holds(_ title: String) -> Bool { fileName(for: title).count >= clean(title).count }

    private static func clean(_ title: String) -> Substring {
        title.replacingOccurrences(of: ":", with: "").replacingOccurrences(of: "/", with: "-")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .drop { $0 == "." || $0 == " " }
    }

    /// A ticket becomes a note. The title is the ticket's text; when a title cannot hold all of it (several lines, or
    /// longer than a file's name), the title is the start of its first line and the whole text opens the body.
    /// Under it, what the ticket had beside its text: its notes and its link.
    public static func fromTicket(_ text: String, why: String, url: String?) -> NoteDraft {
        let whole = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let first = whole.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let held = first == whole && holds(first)
        let rest = [why, url ?? ""].filter { !$0.isEmpty && $0 != whole }
        return NoteDraft(title: held ? whole : fileName(for: first), body: ((held ? [] : [whole]) + rest).joined(separator: "\n"))
    }
}

/// Notes as files the user can see and move: `<root>/<folder>/<title>.md`. Folders and files whose name starts with a dot are never listed.
public struct NotesStore: Sendable {
    private let root: URL

    public init(root: URL) { self.root = root }

    /// Newest first.
    // ponytail: every call reads every note from disk. Keep an index when a root holds thousands.
    public func all() -> [Note] {
        listing().files.compactMap(note(id:))
            .sorted { $0.modified != $1.modified ? $0.modified > $1.modified : $0.id < $1.id }
    }

    /// Every folder on disk, with or without notes in it.
    public func folders() -> [String] { listing().folders.sorted() }

    /// Writes `<folder>/<title>.md`. A name another note holds gets ` 2`, ` 3` and so on.
    /// With `replacing`, the note keeps its file when the path is the same; otherwise the old file is removed once the new one is written.
    public func save(title: String, body: String, folder: String, replacing: String?) throws -> Note {
        let folder = try clean(folder)
        let old = try replacing.map(noteID)
        let name = NoteText.fileName(for: title)
        var id = path(folder, name + ".md")
        if id != old { id = free(name, in: folder) }
        try AtomicFile.write(Data(body.utf8), to: root.appendingPathComponent(id))
        // The text is in the new file by now, so an old file that stays is a visible double, never a loss.
        if let old, old != id { try? FileManager.default.removeItem(at: root.appendingPathComponent(old)) }
        guard let note = note(id: id) else { throw CocoaError(.fileReadUnknown) }
        return note
    }

    /// Moves the file into `.trash` under the root. Nothing is erased.
    public func delete(id: String) throws {
        let id = try noteID(id)
        let fm = FileManager.default
        try fm.createDirectory(at: root.appendingPathComponent(".trash"), withIntermediateDirectories: true)
        let name = ((id as NSString).lastPathComponent as NSString).deletingPathExtension
        try fm.moveItem(at: root.appendingPathComponent(id), to: root.appendingPathComponent(free(name, in: ".trash")))
    }

    /// Makes an empty folder under the root, and returns its path there. A name with `/` in it is a folder inside a folder.
    public func makeFolder(_ path: String) throws -> String {
        let folder = try clean(path)
        guard !folder.isEmpty else { throw CocoaError(.fileWriteInvalidFileName) }
        try FileManager.default.createDirectory(at: root.appendingPathComponent(folder), withIntermediateDirectories: true)
        return folder
    }

    /// Ignores case. Tags are words of the body, so the title and the body cover them, with or without the `#`.
    public func search(_ query: String) -> [Note] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return all() }
        return all().filter { note in
            [note.title, note.body].contains { $0.range(of: query, options: .caseInsensitive) != nil }
        }
    }

    private func listing() -> (folders: [String], files: [String]) {
        var folders: [String] = [], files: [String] = []
        guard let walk = FileManager.default.enumerator(atPath: root.path) else { return ([], []) }
        for case let path as String in walk {
            let isFolder = walk.fileAttributes?[.type] as? FileAttributeType == .typeDirectory
            if (path as NSString).lastPathComponent.hasPrefix(".") {
                if isFolder { walk.skipDescendants() }
            } else if isFolder {
                folders.append(path)
            } else if path.lowercased().hasSuffix(".md") {
                files.append(path)
            }
        }
        return (folders, files)
    }

    private func note(id: String) -> Note? {
        let url = root.appendingPathComponent(id)
        guard let data = try? Data(contentsOf: url),
              let modified = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date else { return nil }
        let name = (id as NSString).lastPathComponent as NSString
        return Note(id: id, folder: (id as NSString).deletingLastPathComponent, title: name.deletingPathExtension,
                    body: String(decoding: data, as: UTF8.self), modified: modified)
    }

    private func path(_ folder: String, _ file: String) -> String { folder.isEmpty ? file : folder + "/" + file }

    /// The first of `name.md`, `name 2.md`, `name 3.md` that no file holds.
    private func free(_ name: String, in folder: String) -> String {
        var n = 1
        while true {
            let id = path(folder, (n == 1 ? name : "\(name) \(n)") + ".md")
            if !FileManager.default.fileExists(atPath: root.appendingPathComponent(id).path) { return id }
            n += 1
        }
    }

    /// A path under the root without empty parts. A part that starts with a dot is refused: `..` would leave the root,
    /// and any other would hide the note from every list.
    private func clean(_ path: String) throws -> String {
        let parts = path.split(separator: "/")
        guard !parts.contains(where: { $0.hasPrefix(".") }) else { throw CocoaError(.fileWriteInvalidFileName) }
        return parts.joined(separator: "/")
    }

    /// A note's id is a clean path that ends in `.md`, so an empty id can never name the root itself.
    private func noteID(_ id: String) throws -> String {
        let id = try clean(id)
        guard id.lowercased().hasSuffix(".md") else { throw CocoaError(.fileWriteInvalidFileName) }
        return id
    }
}
