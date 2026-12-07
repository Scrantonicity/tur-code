import Testing
import Foundation
@testable import TurCore

@Test func tagsAndFileNames() {
    #expect(NoteText.tags(in: "רעיון #לימודים ועוד #work-2, # לא ו-#לימודים שוב") == ["לימודים", "work-2"])
    #expect(NoteText.fileName(for: " סיכום: הרצאה 6/7 ") == "סיכום הרצאה 6-7")
    #expect(NoteText.fileName(for: "  ") == "הערה")
}

@Test func savesReadsRenamesAndKeepsNamesApart() throws {
    let store = NotesStore(root: tempDir())
    let a = try store.save(title: "סיכום", body: "שורה #לימודים", folder: "קורסים", replacing: nil)
    #expect(a.id == "קורסים/סיכום.md")
    #expect(a.tags == ["לימודים"])
    let b = try store.save(title: "סיכום", body: "אחר", folder: "קורסים", replacing: nil)
    #expect(b.id == "קורסים/סיכום 2.md")
    let renamed = try store.save(title: "סיכום הרצאה 6", body: "שורה #לימודים", folder: "קורסים", replacing: a.id)
    #expect(renamed.id == "קורסים/סיכום הרצאה 6.md")
    #expect(Set(store.all().map(\.id)) == ["קורסים/סיכום 2.md", "קורסים/סיכום הרצאה 6.md"])
    #expect(store.folders() == ["קורסים"])
    let root = try store.save(title: "בלי תיקייה", body: "", folder: "", replacing: nil)
    #expect(root.id == "בלי תיקייה.md" && root.folder == "")
}

@Test func searchesAndDeletesToATrashFolder() throws {
    let dir = tempDir()
    let store = NotesStore(root: dir)
    let a = try store.save(title: "Proposal", body: "pricing table #work", folder: "", replacing: nil)
    _ = try store.save(title: "אחר", body: "כלום", folder: "", replacing: nil)
    #expect(store.search("PRICING").map(\.id) == [a.id])
    #expect(store.search("#work").map(\.id) == [a.id])
    #expect(store.search("propos").map(\.id) == [a.id])
    try store.delete(id: a.id)
    #expect(store.all().map(\.title) == ["אחר"])
    #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent(".trash/Proposal.md").path))
    #expect(store.folders().isEmpty)
}

// Not in the plan: the check for the guard `NotesStore` adds on a folder or an id that comes from outside.
@Test func refusesAPathThatLeavesTheRootOrHidesTheNote() throws {
    let dir = tempDir()
    let store = NotesStore(root: dir.appendingPathComponent("notes"))
    let outside = dir.appendingPathComponent("outside.md")
    try Data("keep".utf8).write(to: outside)
    #expect(throws: (any Error).self) { try store.save(title: "a", body: "", folder: "../x", replacing: nil) }
    #expect(throws: (any Error).self) { try store.save(title: "a", body: "", folder: ".trash", replacing: nil) }
    #expect(throws: (any Error).self) { try store.save(title: "a", body: "", folder: "", replacing: "") }
    #expect(throws: (any Error).self) { try store.save(title: "a", body: "", folder: "", replacing: "../outside.md") }
    #expect(throws: (any Error).self) { try store.delete(id: "../outside.md") }
    #expect(FileManager.default.fileExists(atPath: outside.path))
    #expect(store.all().isEmpty)
    #expect(try store.save(title: "..סוד", body: "", folder: "", replacing: nil).id == "סוד.md")
}

@Test func makesAFolderOnlyUnderTheRoot() throws {
    let dir = tempDir()
    let store = NotesStore(root: dir.appendingPathComponent("notes"))
    #expect(try store.makeFolder("קורסים//סמסטר א/") == "קורסים/סמסטר א")
    #expect(store.folders() == ["קורסים", "קורסים/סמסטר א"])
    #expect(throws: (any Error).self) { try store.makeFolder("../outside") }
    #expect(throws: (any Error).self) { try store.makeFolder(".hidden") }
    #expect(throws: (any Error).self) { try store.makeFolder("/") }
    #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("outside").path))
}

// Final review, I7: a title longer than about 210 letters made a file name the disk refuses (the temporary file's name
// passed 255), so the note was never saved. A ticket of 268 letters was written on the shield on 7.12.
@Test func aNoteWithAVeryLongTitleIsSavedUnderTheStartOfIt() throws {
    let store = NotesStore(root: tempDir())
    let long = String(repeating: "א", count: 268)
    let note = try store.save(title: long, body: "הכול כאן", folder: "", replacing: nil)
    #expect(note.title == String(repeating: "א", count: 100) && note.body == "הכול כאן")
    // Saved again under the same long title, it is the same file, not a second one.
    #expect(try store.save(title: long, body: "שוב", folder: "", replacing: note.id).id == note.id)
    #expect(store.all().count == 1)
    // Letters that take more room in a name (a flag is four units) are counted by the room they take.
    let flags = try store.save(title: String(repeating: "🇮🇱", count: 90), body: "", folder: "", replacing: nil)
    #expect(flags.title == String(repeating: "🇮🇱", count: 50))
    #expect(NoteText.fileName(for: String(repeating: "מילה ", count: 40)) == String(repeating: "מילה ", count: 20).dropLast())
    #expect(NoteText.fileName(for: " סיכום: הרצאה 6/7 ") == "סיכום הרצאה 6-7")       // a short title is as it was
    #expect(NoteText.holds(" סיכום: הרצאה 6/7 ") && !NoteText.holds(long))             // the editor shows a title that was cut as it was kept
}

// A ticket becomes a note: nothing of its text is lost when the title cannot hold all of it.
@Test func aTicketBecomesANoteWithItsFirstLineAsTheTitle() {
    // A short ticket: the title is the ticket, and the body is what it had beside it, as before.
    #expect(NoteText.fromTicket("לקנות חלב", why: "", url: nil) == NoteDraft(title: "לקנות חלב", body: ""))
    #expect(NoteText.fromTicket("לקרוא", why: "לפני השיעור", url: "https://example.com/a") == NoteDraft(title: "לקרוא", body: "לפני השיעור\nhttps://example.com/a"))
    #expect(NoteText.fromTicket("https://example.com/a", why: "", url: "https://example.com/a") == NoteDraft(title: "https://example.com/a", body: ""))
    // Longer than a file name holds: the start of it is the title, and the whole text opens the body.
    let long = String(repeating: "יש באג במסך הזה ", count: 17)                      // 271 letters
    let made = NoteText.fromTicket(long, why: "הערה", url: nil)
    #expect(made.title == NoteText.fileName(for: long) && made.title.count == 100)
    #expect(made.body == long.trimmingCharacters(in: .whitespaces) + "\nהערה")
    // Several lines: the first is the title, and all of them are in the body.
    #expect(NoteText.fromTicket("רעיון למצגת\nלפתוח בשאלה\nלסיים בדוגמה", why: "", url: nil) == NoteDraft(title: "רעיון למצגת", body: "רעיון למצגת\nלפתוח בשאלה\nלסיים בדוגמה"))
}
